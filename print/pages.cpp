#include "pages.h"

#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QMutex>
#include <QRunnable>
#include <QBuffer>
#include <QImageReader>
#include <QUuid>
#include <algorithm>
#include <cerrno>
#include <cstring>
#include <vector>
extern "C" {
#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
}

// one context per document, one thread in it at a time: a preview doesn't need more
struct Pages::Doc
{
    QMutex lock;
    fz_context *ctx = nullptr;
    fz_document *doc = nullptr;
    ~Doc()
    {
        if (doc)
            fz_drop_document(ctx, doc);
        fz_drop_context(ctx);
    }
};

static QMutex s_lock;
static QHash<QString, std::shared_ptr<Pages::Doc>> s_docs;

std::shared_ptr<Pages::Doc> Pages::byKey(const QString &key)
{
    QMutexLocker g(&s_lock);
    return s_docs.value(key);
}

Pages::~Pages()
{
    QMutexLocker g(&s_lock);
    s_docs.remove(m_key);
}

// what CUPS spools has no name to go by: by content. A picture MuPDF doesn't know (HEIC, AVIF, WebP …)
// goes through Qt
static fz_document *open(fz_context *ctx, const QString &path)
{
    const QByteArray file = QFile::encodeName(path), name = QFile::encodeName(QFileInfo(path).fileName());
    QByteArray png;
    if (QImageReader r(path); r.canRead() && !QList<QByteArray>{"jpeg", "png", "gif", "bmp", "tiff", "pdf", "svg"}.contains(r.format())) {
        r.setAutoTransform(true);
        QBuffer b(&png);
        b.open(QIODevice::WriteOnly);
        r.read().save(&b, "PNG");
    }
    fz_document *doc = nullptr;
    fz_stream *in = nullptr;
    fz_buffer *bytes = nullptr;                        // (the document reads on after this)
    fz_var(in);
    fz_var(bytes);
    fz_try(ctx)
    {
        if (!png.isEmpty())
            bytes = fz_new_buffer_from_copied_data(ctx, reinterpret_cast<const unsigned char *>(png.constData()), size_t(png.size()));
        in = bytes ? fz_open_buffer(ctx, bytes) : fz_open_file(ctx, file.constData());
        doc = fz_open_document_with_stream(ctx, png.isEmpty() ? name.constData() : "picture.png", in);
    }
    fz_always(ctx)
    {
        fz_drop_stream(ctx, in);
        fz_drop_buffer(ctx, bytes);
    }
    fz_catch(ctx)
        fz_rethrow(ctx);
    return doc;
}

static QVariantList sizesOf(fz_context *ctx, fz_document *doc)
{
    QVariantList l;
    const int n = fz_count_pages(ctx, doc);
    for (int i = 0; i < n; ++i) {
        fz_page *page = fz_load_page(ctx, doc, i);
        const fz_rect r = fz_bound_page(ctx, page);
        fz_drop_page(ctx, page);
        l << QVariantMap{{QStringLiteral("w"), (r.x1 - r.x0) * 25.4 / 72}, {QStringLiteral("h"), (r.y1 - r.y0) * 25.4 / 72}};
    }
    return l;
}

void Pages::setSource(const QString &path)
{
    if (path == m_source)
        return;
    {
        QMutexLocker g(&s_lock);
        s_docs.remove(m_key);
    }
    m_source = path;
    m_key.clear();
    m_sizes.clear();
    m_locked = m_pdf = false;
    auto d = std::make_shared<Doc>();
    d->ctx = path.isEmpty() ? nullptr : fz_new_context(nullptr, nullptr, 64 << 20);
    if (fz_context *ctx = d->ctx) {
        fz_try(ctx)
        {
            fz_register_document_handlers(ctx);
            d->doc = open(ctx, path);
            m_pdf = pdf_specifics(ctx, d->doc) != nullptr;
            m_locked = fz_needs_password(ctx, d->doc);
            if (!m_locked)
                m_sizes = sizesOf(ctx, d->doc);
        }
        fz_catch(ctx)
        {
            qWarning("preview: %s", fz_caught_message(ctx));
            m_sizes.clear();
        }
        if (!m_sizes.isEmpty()) {
            m_key = QUuid::createUuid().toString(QUuid::Id128);
            QMutexLocker g(&s_lock);
            s_docs.insert(m_key, d);
        }
    }
    emit changed();
}

// a document that isn't a PDF, drawn into one
static fz_document *asPdf(fz_context *ctx, fz_document *doc)
{
    fz_buffer *bytes = nullptr;
    fz_document_writer *out = nullptr;
    fz_document *pdf = nullptr;
    fz_stream *in = nullptr;
    fz_var(bytes);
    fz_var(out);
    fz_var(in);
    fz_try(ctx)
    {
        bytes = fz_new_buffer(ctx, 1 << 16);
        out = fz_new_document_writer_with_buffer(ctx, bytes, "pdf", nullptr);
        for (int i = 0, n = fz_count_pages(ctx, doc); i < n; ++i) {
            fz_page *page = fz_load_page(ctx, doc, i);
            fz_try(ctx)
            {
                fz_run_page(ctx, page, fz_begin_page(ctx, out, fz_bound_page(ctx, page)), fz_identity, nullptr);
                fz_end_page(ctx, out);
            }
            fz_always(ctx)
                fz_drop_page(ctx, page);
            fz_catch(ctx)
                fz_rethrow(ctx);
        }
        fz_close_document_writer(ctx, out);
        in = fz_open_buffer(ctx, bytes);
        pdf = fz_open_document_with_stream(ctx, "a.pdf", in);
    }
    fz_always(ctx)
    {
        fz_drop_document_writer(ctx, out);
        fz_drop_stream(ctx, in);
        fz_drop_buffer(ctx, bytes);
    }
    fz_catch(ctx)
        fz_rethrow(ctx);
    return pdf;
}

// a page as one object that can be drawn anywhere
static pdf_obj *stamp(fz_context *ctx, pdf_document *pdf, pdf_obj *page, fz_rect box)
{
    fz_stream *in = nullptr;
    fz_buffer *bytes = nullptr;
    pdf_obj *form = nullptr;
    fz_var(in);
    fz_var(bytes);
    fz_try(ctx)
    {
        if (pdf_obj *contents = pdf_dict_get(ctx, page, PDF_NAME(Contents))) {
            in = pdf_open_contents_stream(ctx, pdf, contents);
            bytes = fz_read_all(ctx, in, 1 << 14);
        } else {
            bytes = fz_new_buffer(ctx, 1);
        }
        form = pdf_new_xobject(ctx, pdf, box, fz_identity, pdf_dict_get_inheritable(ctx, page, PDF_NAME(Resources)), bytes);
        if (pdf_obj *group = pdf_dict_get(ctx, page, PDF_NAME(Group)))
            pdf_dict_put(ctx, form, PDF_NAME(Group), group);
    }
    fz_always(ctx)
    {
        fz_drop_stream(ctx, in);
        fz_drop_buffer(ctx, bytes);
    }
    fz_catch(ctx)
        fz_rethrow(ctx);
    return form;
}

// one side of paper, put at the end of `pdf`
static void drawSide(fz_context *ctx, pdf_document *pdf, const QVariantMap &side, bool upright, std::vector<pdf_obj *> &forms)
{
    const float mm = 72 / 25.4f, w = side.value(QStringLiteral("w")).toFloat() * mm, h = side.value(QStringLiteral("h")).toFloat() * mm;
    const bool turn = upright && w > h;
    const fz_rect sheet = turn ? fz_make_rect(0, 0, h, w) : fz_make_rect(0, 0, w, h);
    pdf_obj *res = nullptr, *made = nullptr;
    fz_buffer *b = nullptr;
    fz_var(res);
    fz_var(made);
    fz_var(b);
    const QVariantList items = side.value(QStringLiteral("items")).toList();
    const bool border = side.value(QStringLiteral("border")).toBool();
    fz_try(ctx)
    {
        res = pdf_new_dict(ctx, pdf, 1);
        pdf_obj *x = pdf_dict_put_dict(ctx, res, PDF_NAME(XObject), int(items.size()));
        b = fz_new_buffer(ctx, 256);
        // from here on measures go down from the top left, as in the plan
        const fz_matrix down = turn ? fz_make_matrix(0, -1, -1, 0, h, w) : fz_make_matrix(1, 0, 0, -1, 0, h);
        fz_append_printf(ctx, b, "%g %g %g %g %g %g cm\n", down.a, down.b, down.c, down.d, down.e, down.f);
        for (int i = 0; i < items.size(); ++i) {
            const QVariantMap it = items[i].toMap();
            const auto at = [&](const char *k) { return it.value(QLatin1String(k)).toFloat() * mm; };
            const int page = it.value(QStringLiteral("page")).toInt();
            pdf_obj *obj = pdf_lookup_page_obj(ctx, pdf, page);
            fz_rect box;
            fz_matrix m;
            pdf_page_obj_transform(ctx, obj, &box, &m);
            const fz_rect seen = fz_transform_rect(box, m);
            if (!forms[page])
                forms[page] = stamp(ctx, pdf, obj, box);
            char name[16];
            fz_snprintf(name, sizeof name, "P%d", i);
            pdf_dict_puts(ctx, x, name, forms[page]);

            m = fz_concat(m, fz_translate(-seen.x0, -seen.y0));
            const float k = at("w") / (seen.x1 - seen.x0);
            m = fz_concat(m, fz_scale(k, k));
            m = fz_concat(m, fz_translate(at("x"), at("y")));
            fz_append_printf(ctx, b, "q %g %g %g %g re W n\nq %g %g %g %g %g %g cm /%s Do Q\n", at("cx"), at("cy"), at("cw"), at("ch"), m.a, m.b, m.c, m.d, m.e, m.f, name);
            if (border)
                fz_append_printf(ctx, b, "0.5 G 0.5 w %g %g %g %g re S\n", at("x") + .25f, at("y") + .25f, at("w") - .5f, at("h") - .5f);
            fz_append_string(ctx, b, "Q\n");
        }
        made = pdf_add_page(ctx, pdf, sheet, 0, res, b);
        pdf_insert_page(ctx, pdf, -1, made);
    }
    fz_always(ctx)
    {
        pdf_drop_obj(ctx, made);
        pdf_drop_obj(ctx, res);
        fz_drop_buffer(ctx, b);
    }
    fz_catch(ctx)
        fz_rethrow(ctx);
}

QString Pages::arrange(const QString &from, const QString &to, const QVariantMap &how)
{
    fz_context *ctx = fz_new_context(nullptr, nullptr, 64 << 20);
    if (!ctx)
        return QStringLiteral("Out of memory");
    const QByteArray part = QFile::encodeName(to + QStringLiteral(".part"));
    QString error;
    QVariantList sides;
    std::vector<int> list;
    std::vector<pdf_obj *> forms;
    fz_document *doc = nullptr;
    fz_var(doc);
    fz_try(ctx)
    {
        fz_register_document_handlers(ctx);
        doc = open(ctx, from);
        if (!pdf_specifics(ctx, doc)) {
            fz_document *drawn = asPdf(ctx, doc);
            fz_drop_document(ctx, doc);
            doc = drawn;
        }
        pdf_document *pdf = pdf_specifics(ctx, doc);
        const QVariantList sizes = sizesOf(ctx, doc);
        const int n = int(sizes.size());
        sides = layOut(sizes, how);
        if (sides.isEmpty())
            fz_throw(ctx, FZ_ERROR_ARGUMENT, "No pages to print");
        if (how.value(QStringLiteral("gray")).toBool()) {
            pdf_recolor_options gray{1};
            for (int i = 0; i < n; ++i)
                pdf_recolor_page(ctx, pdf, i, &gray);
        }
        if (how.value(QStringLiteral("asIs")).toBool()) {
            for (const QVariant &s : std::as_const(sides))
                for (const QVariant &i : s.toMap().value(QStringLiteral("items")).toList())
                    list.push_back(i.toMap().value(QStringLiteral("page")).toInt());
        } else {
            pdf_bake_document(ctx, pdf, 1, 1);         // notes and filled-in fields become part of the page
            forms.assign(n, nullptr);
            for (const QVariant &s : std::as_const(sides)) {
                drawSide(ctx, pdf, s.toMap(), how.value(QStringLiteral("upright")).toBool(), forms);
                list.push_back(n + int(list.size()));
            }
        }
        pdf_rearrange_pages(ctx, pdf, int(list.size()), list.data(), PDF_CLEAN_STRUCTURE_DROP);
        pdf_write_options o = pdf_default_write_options;
        o.do_garbage = 2;
        o.do_compress = 1;
        pdf_save_document(ctx, pdf, part.constData(), &o);
    }
    fz_always(ctx)
    {
        for (pdf_obj *f : forms)
            pdf_drop_obj(ctx, f);
        fz_drop_document(ctx, doc);
    }
    fz_catch(ctx)
        error = QString::fromUtf8(fz_caught_message(ctx));
    fz_drop_context(ctx);
    if (error.isEmpty() && ::rename(part.constData(), QFile::encodeName(to).constData()) != 0)
        error = QString::fromLocal8Bit(strerror(errno));
    if (!error.isEmpty())
        QFile::remove(QFile::decodeName(part));
    return error;
}

namespace {
class Leaf : public QQuickImageResponse, public QRunnable
{
public:
    Leaf(const QString &id) : m_id(id) { setAutoDelete(false); }
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(m_image); }
    void run() override
    {
        const QStringList parts = m_id.split(QLatin1Char('/'));
        if (const auto d = Pages::byKey(parts.value(0)))
            draw(*d, parts.value(1).toInt(), qBound(16, parts.value(2).toInt(), 4000), parts.value(3) == QLatin1String("gray"));
        emit finished();
    }

private:
    void draw(Pages::Doc &d, int index, int px, bool gray)
    {
        QMutexLocker g(&d.lock);
        fz_context *ctx = d.ctx;
        fz_page *page = nullptr;
        fz_pixmap *pix = nullptr;
        fz_var(page);
        fz_var(pix);
        fz_try(ctx)
        {
            page = fz_load_page(ctx, d.doc, index);
            const fz_rect r = fz_bound_page(ctx, page);
            const float k = px / qMax(1.f, r.x1 - r.x0);
            pix = fz_new_pixmap_from_page(ctx, page, fz_scale(k, k), gray ? fz_device_gray(ctx) : fz_device_rgb(ctx), 0);
            const QImage view(fz_pixmap_samples(ctx, pix), fz_pixmap_width(ctx, pix), fz_pixmap_height(ctx, pix), fz_pixmap_stride(ctx, pix),
                              gray ? QImage::Format_Grayscale8 : QImage::Format_RGB888);
            m_image = view.copy();
        }
        fz_always(ctx)
        {
            fz_drop_pixmap(ctx, pix);
            fz_drop_page(ctx, page);
        }
        fz_catch(ctx)
            qWarning("preview: page %d: %s", index + 1, fz_caught_message(ctx));
    }
    QString m_id;
    QImage m_image;
};
} // namespace

QQuickImageResponse *LeafProvider::requestImageResponse(const QString &id, const QSize &)
{
    auto *r = new Leaf(id);
    m_pool.start(r);
    return r;
}
