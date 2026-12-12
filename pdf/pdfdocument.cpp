#include "pdfdocument.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QPointer>
#include <QThread>
#include <QUrl>
#include <QUuid>
#include <functional>
#include <mutex>

// MuPDF's own locks, shared by every context cloned from ours
static std::mutex s_fzLocks[FZ_LOCK_MAX];
static void fzLock(void *, int lock) { s_fzLocks[lock].lock(); }
static void fzUnlock(void *, int lock) { s_fzLocks[lock].unlock(); }
static fz_locks_context s_locks = {nullptr, fzLock, fzUnlock};

static QMutex s_registryLock;
static QHash<QString, QPointer<PdfDocument>> s_registry;

static QVariantMap rectMap(fz_rect r)
{
    return {{QStringLiteral("x"), r.x0}, {QStringLiteral("y"), r.y0},
            {QStringLiteral("w"), r.x1 - r.x0}, {QStringLiteral("h"), r.y1 - r.y0}};
}

PdfDocument::PdfDocument(QObject *parent) : QObject(parent)
{
    m_ctx = fz_new_context(nullptr, &s_locks, FZ_STORE_DEFAULT);
    if (m_ctx)
        fz_register_document_handlers(m_ctx);
    m_key = QUuid::createUuid().toString(QUuid::Id128);
    {
        QMutexLocker g(&s_registryLock);
        s_registry.insert(m_key, this);
    }

    // the file changed on disk (a LaTeX run, another viewer saving): wait until the writes stop,
    // then say so. Writers often replace the file, which drops it from the watch: the folder
    // is watched too, to pick it up again.
    m_settle.setSingleShot(true);
    m_settle.setInterval(400);
    auto changed = [this] {
        if (!m_path.isEmpty() && !m_watch.files().contains(m_path) && QFileInfo::exists(m_path))
            m_watch.addPath(m_path);
        m_settle.start();
    };
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, changed);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this, changed] {
        if (stamp() != m_stamp)
            changed();
    });
    connect(&m_settle, &QTimer::timeout, this, [this] {
        const QString now = stamp();
        if (now.isEmpty() || now == m_stamp)
            return;                                  // gone for now, or our own save
        if (!looksComplete()) {
            m_settle.start();                        // still being written
            return;
        }
        m_stamp = now;
        m_stale = true;
        emit changedOnDisk();
    });
}

// size and modification time: tells the file's versions apart (empty when there is no file)
QString PdfDocument::stamp() const
{
    const QFileInfo f(m_path);
    return f.exists() ? QString::number(f.size()) + QLatin1Char('@')
                            + QString::number(f.lastModified().toMSecsSinceEpoch())
                      : QString();
}

// a PDF is whole once it ends in %%EOF; other formats: trust the pause in the writes
bool PdfDocument::looksComplete() const
{
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    if (!f.peek(5).startsWith("%PDF-"))
        return f.size() > 0;
    f.seek(qMax<qint64>(0, f.size() - 1024));
    return f.readAll().contains("%%EOF");
}

bool PdfDocument::reload()
{
    return m_path.isEmpty() ? false : open(m_path);
}

PdfDocument::~PdfDocument()
{
    m_searchGen++;
    {
        QMutexLocker g(&s_registryLock);
        s_registry.remove(m_key);
    }
    QMutexLocker l(&m_lock);
    closeDoc();
    fz_drop_context(m_ctx);
}

PdfDocument *PdfDocument::byKey(const QString &key)
{
    QMutexLocker g(&s_registryLock);
    return s_registry.value(key);
}

QString PdfDocument::fileName() const
{
    return QFileInfo(m_path).fileName();
}

void PdfDocument::closeDoc()
{
    for (auto *l : std::as_const(m_lists))
        fz_drop_display_list(m_ctx, l);
    m_lists.clear();
    for (auto *s : std::as_const(m_stext))
        fz_drop_stext_page(m_ctx, s);
    m_stext.clear();
    if (m_doc)
        fz_drop_document(m_ctx, m_doc);
    m_doc = nullptr;
    m_pdf = nullptr;
}

static void flattenOutline(fz_context *ctx, fz_document *doc, fz_outline *o, int level, QVariantList &out)
{
    for (; o; o = o->next) {
        int page = -1;
        fz_try(ctx) page = fz_page_number_from_location(ctx, doc, o->page);
        fz_catch(ctx) page = -1;
        out.append(QVariantMap{{QStringLiteral("title"), QString::fromUtf8(o->title ? o->title : "")},
                               {QStringLiteral("page"), page},
                               {QStringLiteral("level"), level}});
        if (o->down)
            flattenOutline(ctx, doc, o->down, level + 1, out);
    }
}

bool PdfDocument::open(const QString &pathOrUrl)
{
    QString path = pathOrUrl;
    if (path.startsWith(QStringLiteral("file:")))
        path = QUrl(pathOrUrl).toLocalFile();
    return load(QFileInfo(path).absoluteFilePath(), false);
}

// keepImages: the file is what we just wrote, so it draws as the pages on screen do: the
// page image URLs stay (same key, same revisions) and nothing is drawn again
bool PdfDocument::load(const QString &path, bool keepImages)
{
    m_searchGen++;
    QMutexLocker l(&m_lock);
    closeDoc();
    const QVector<int> oldRev = m_rev;
    m_sizes.clear();
    m_rev.clear();
    m_annots.clear();
    m_outline.clear();
    m_hits.clear();
    m_error.clear();
    m_title.clear();
    m_dirty = false;
    m_savedStep = 0;
    m_canUndo = m_canRedo = false;
    m_path = path;
    if (!keepImages) {
        // a new key per opening: every page image URL changes, so none comes from the old file
        QMutexLocker g(&s_registryLock);
        s_registry.remove(m_key);
        m_key = QUuid::createUuid().toString(QUuid::Id128);
        s_registry.insert(m_key, this);
    }
    if (!m_watch.files().isEmpty())
        m_watch.removePaths(m_watch.files());
    if (!m_watch.directories().isEmpty())
        m_watch.removePaths(m_watch.directories());
    m_watch.addPath(path);
    m_watch.addPath(QFileInfo(path).absolutePath());
    m_settle.stop();
    m_stamp = stamp();
    m_stale = false;

    const QByteArray p = QFile::encodeName(path);
    fz_try(m_ctx)
    {
        m_doc = fz_open_document(m_ctx, p.constData());
        const int n = fz_count_pages(m_ctx, m_doc);
        m_sizes.resize(n);
        m_rev = keepImages && oldRev.size() == n ? oldRev : QVector<int>(n, 0);
        for (int i = 0; i < n; ++i) {
            fz_page *page = fz_load_page(m_ctx, m_doc, i);
            fz_rect b = fz_bound_page(m_ctx, page);
            m_sizes[i] = QSizeF(b.x1 - b.x0, b.y1 - b.y0);
            fz_drop_page(m_ctx, page);
        }
        m_pdf = pdf_specifics(m_ctx, m_doc);
        if (m_pdf)
            pdf_enable_journal(m_ctx, m_pdf);        // undo / redo of the annotations
        char buf[512];
        if (fz_lookup_metadata(m_ctx, m_doc, FZ_META_INFO_TITLE, buf, sizeof buf) > 0)
            m_title = QString::fromUtf8(buf);
    }
    fz_catch(m_ctx)
    {
        m_error = QString::fromUtf8(fz_caught_message(m_ctx));
        closeDoc();
        m_sizes.clear();
    }

    if (m_doc) {
        fz_outline *o = nullptr;
        fz_try(m_ctx) o = fz_load_outline(m_ctx, m_doc);
        fz_catch(m_ctx) o = nullptr;
        flattenOutline(m_ctx, m_doc, o, 0, m_outline);
        fz_drop_outline(m_ctx, o);
        m_annots.resize(m_sizes.size());
        if (m_pdf)
            for (int i = 0; i < m_sizes.size(); ++i)
                readAnnotations(i);
    }
    l.unlock();

    emit loaded();
    emit annotationsChanged();
    emit hitsChanged();
    emit dirtyChanged();
    return m_doc != nullptr;
}

double PdfDocument::pageWidth(int page) const
{
    return page >= 0 && page < m_sizes.size() ? m_sizes[page].width() : 612;
}

double PdfDocument::pageHeight(int page) const
{
    return page >= 0 && page < m_sizes.size() ? m_sizes[page].height() : 792;
}

int PdfDocument::revision(int page) const
{
    return page >= 0 && page < m_rev.size() ? m_rev[page] : 0;
}

// --- rendering ---------------------------------------------------------------------------

fz_display_list *PdfDocument::displayList(int page)
{
    QMutexLocker l(&m_lock);
    if (!m_doc || page < 0 || page >= m_sizes.size())
        return nullptr;
    fz_display_list *list = m_lists.value(page);
    if (!list) {
        fz_try(m_ctx) list = fz_new_display_list_from_page_number(m_ctx, m_doc, page);
        fz_catch(m_ctx) list = nullptr;
        if (!list)
            return nullptr;
        m_lists.insert(page, list);
    }
    return fz_keep_display_list(m_ctx, list);
}

QImage PdfDocument::render(int page, double scale)
{
    fz_display_list *list = displayList(page);
    if (!list)
        return {};
    fz_context *ctx = fz_clone_context(m_ctx);
    QImage img;
    fz_pixmap *pix = nullptr;
    fz_try(ctx)
    {
        pix = fz_new_pixmap_from_display_list(ctx, list, fz_scale(scale, scale), fz_device_rgb(ctx), 0);
        const QImage view(fz_pixmap_samples(ctx, pix), fz_pixmap_width(ctx, pix), fz_pixmap_height(ctx, pix),
                          fz_pixmap_stride(ctx, pix), QImage::Format_RGB888);
        img = view.copy();
    }
    fz_always(ctx)
    {
        fz_drop_pixmap(ctx, pix);
        fz_drop_display_list(ctx, list);
    }
    fz_catch(ctx) img = QImage();
    fz_drop_context(ctx);
    return img;
}

void PdfDocument::touch(int page)
{
    // caller holds m_lock
    if (auto *l = m_lists.take(page))
        fz_drop_display_list(m_ctx, l);
    if (auto *s = m_stext.take(page))
        fz_drop_stext_page(m_ctx, s);
    if (page < m_rev.size())
        m_rev[page]++;
}

// --- text --------------------------------------------------------------------------------

fz_stext_page *PdfDocument::stext(int page)
{
    // caller holds m_lock
    fz_stext_page *s = m_stext.value(page);
    if (!s) {
        fz_try(m_ctx) s = fz_new_stext_page_from_page_number(m_ctx, m_doc, page, nullptr);
        fz_catch(m_ctx) s = nullptr;
        if (s)
            m_stext.insert(page, s);
    }
    return s;
}

QVariantList PdfDocument::selection(int page, double ax, double ay, double bx, double by)
{
    QVariantList out;
    QMutexLocker l(&m_lock);
    if (!m_doc || page < 0 || page >= m_sizes.size())
        return out;
    fz_stext_page *s = stext(page);
    if (!s)
        return out;
    fz_quad quads[1000];
    const int n = fz_highlight_selection(m_ctx, s, fz_make_point(ax, ay), fz_make_point(bx, by), quads, 1000);
    for (int i = 0; i < n; ++i)
        out.append(rectMap(fz_rect_from_quad(quads[i])));
    return out;
}

QString PdfDocument::selectionText(int page, double ax, double ay, double bx, double by)
{
    QMutexLocker l(&m_lock);
    if (!m_doc || page < 0 || page >= m_sizes.size())
        return {};
    fz_stext_page *s = stext(page);
    if (!s)
        return {};
    QString text;
    char *c = nullptr;
    fz_try(m_ctx)
    {
        c = fz_copy_selection(m_ctx, s, fz_make_point(ax, ay), fz_make_point(bx, by), 0);
        text = QString::fromUtf8(c);
    }
    fz_always(m_ctx) fz_free(m_ctx, c);
    fz_catch(m_ctx) text.clear();
    return text.trimmed();
}

void PdfDocument::copyText(const QString &text)
{
    if (!text.isEmpty())
        QGuiApplication::clipboard()->setText(text);
}

QVariantMap PdfDocument::linkAt(int page, double x, double y)
{
    QVariantMap out;
    QMutexLocker l(&m_lock);
    if (!m_doc || page < 0 || page >= m_sizes.size())
        return out;
    fz_page *p = nullptr;
    fz_link *links = nullptr;
    fz_try(m_ctx)
    {
        p = fz_load_page(m_ctx, m_doc, page);
        links = fz_load_links(m_ctx, p);
        for (fz_link *k = links; k; k = k->next) {
            if (!fz_is_point_inside_rect(fz_make_point(x, y), k->rect))
                continue;
            if (fz_is_external_link(m_ctx, k->uri)) {
                out.insert(QStringLiteral("uri"), QString::fromUtf8(k->uri));
            } else {
                float lx = 0, ly = 0;
                fz_location loc = fz_resolve_link(m_ctx, m_doc, k->uri, &lx, &ly);
                out.insert(QStringLiteral("page"), fz_page_number_from_location(m_ctx, m_doc, loc));
                out.insert(QStringLiteral("y"), ly);
            }
            break;
        }
    }
    fz_always(m_ctx)
    {
        fz_drop_link(m_ctx, links);
        fz_drop_page(m_ctx, p);
    }
    fz_catch(m_ctx) out.clear();
    return out;
}

// --- search ------------------------------------------------------------------------------

void PdfDocument::search(const QString &needle)
{
    const int gen = ++m_searchGen;
    m_hits.clear();
    m_searching = !needle.isEmpty() && m_doc;
    emit hitsChanged();
    if (!m_searching)
        return;

    const QByteArray n = needle.toUtf8();
    const int pages = m_sizes.size();
    QPointer<PdfDocument> self(this);
    QThread *t = QThread::create([this, self, gen, n, pages] {
        QVariantList found;
        fz_quad quads[512];
        int marks[512];
        for (int i = 0; i < pages; ++i) {
            if (m_searchGen != gen)
                return;
            int count = 0;
            {
                QMutexLocker l(&m_lock);
                if (!m_doc)
                    return;
                fz_try(m_ctx) count = fz_search_page_number(m_ctx, m_doc, i, n.constData(), marks, quads, 512);
                fz_catch(m_ctx) count = 0;
            }
            for (int k = 0; k < count; ++k) {
                QVariantMap h = rectMap(fz_rect_from_quad(quads[k]));
                h.insert(QStringLiteral("page"), i);
                found.append(h);
            }
            // report progressively: the first hits show while later pages are still searched
            if ((i % 16 == 15 || i == pages - 1) && self) {
                const bool done = i == pages - 1;
                QMetaObject::invokeMethod(self, [self, gen, found, done] {
                    if (!self || self->m_searchGen != gen)
                        return;
                    self->m_hits = found;
                    self->m_searching = !done;
                    emit self->hitsChanged();
                });
            }
        }
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start(QThread::LowPriority);
}

// --- annotations -------------------------------------------------------------------------

static QString annotType(enum pdf_annot_type t)
{
    switch (t) {
    case PDF_ANNOT_HIGHLIGHT: return QStringLiteral("highlight");
    case PDF_ANNOT_UNDERLINE: return QStringLiteral("underline");
    case PDF_ANNOT_STRIKE_OUT: return QStringLiteral("strike");
    case PDF_ANNOT_TEXT: return QStringLiteral("note");
    case PDF_ANNOT_FREE_TEXT: return QStringLiteral("text");
    case PDF_ANNOT_INK: return QStringLiteral("ink");
    default: return QStringLiteral("other");
    }
}

void PdfDocument::readAnnotations(int page)
{
    // caller holds m_lock
    QVariantList list;
    fz_page *p = nullptr;
    fz_try(m_ctx)
    {
        p = fz_load_page(m_ctx, m_doc, page);
        pdf_page *pp = pdf_page_from_fz_page(m_ctx, p);
        int index = 0;
        for (pdf_annot *a = pp ? pdf_first_annot(m_ctx, pp) : nullptr; a; a = pdf_next_annot(m_ctx, a), ++index) {
            const enum pdf_annot_type t = pdf_annot_type(m_ctx, a);
            if (t == PDF_ANNOT_LINK || t == PDF_ANNOT_WIDGET || t == PDF_ANNOT_POPUP)
                continue;
            int n = 0;
            float c[4] = {1, 0.85f, 0.2f, 0};
            pdf_annot_color(m_ctx, a, &n, c);
            QColor col = n == 3 ? QColor::fromRgbF(c[0], c[1], c[2])
                         : n == 1 ? QColor::fromRgbF(c[0], c[0], c[0])
                                  : QColor(QStringLiteral("#e5c07b"));
            const fz_rect r = pdf_bound_annot(m_ctx, a);
            list.append(QVariantMap{{QStringLiteral("page"), page},
                                    {QStringLiteral("index"), index},
                                    {QStringLiteral("type"), annotType(t)},
                                    {QStringLiteral("text"), QString::fromUtf8(pdf_annot_contents(m_ctx, a))},
                                    {QStringLiteral("color"), col.name()},
                                    {QStringLiteral("x"), r.x0},
                                    {QStringLiteral("y"), r.y0},
                                    {QStringLiteral("w"), r.x1 - r.x0},
                                    {QStringLiteral("h"), r.y1 - r.y0}});
        }
    }
    fz_always(m_ctx) fz_drop_page(m_ctx, p);
    fz_catch(m_ctx) {}
    if (page < m_annots.size())
        m_annots[page] = list;
}

QVariantList PdfDocument::annotations() const
{
    QVariantList all;
    for (const auto &p : m_annots)
        all.append(p);
    return all;
}

// One change to page's annotations, as one step of MuPDF's undo journal (caller holds l, the
// lock): change() edits the loaded page and returns whether it did. Then a new display list and
// annotation list, and, unlocked, the views are told.
bool PdfDocument::changeAnnots(QMutexLocker<QMutex> &l, int page, const char *name,
                               const std::function<bool(pdf_page *)> &change)
{
    if (!m_pdf || page < 0 || page >= m_sizes.size())
        return false;
    const int before = historyStep();
    bool ok = false;
    int begun = 0;
    fz_page *p = nullptr;
    fz_var(begun);
    fz_var(p);
    fz_try(m_ctx)
    {
        p = fz_load_page(m_ctx, m_doc, page);
        pdf_begin_operation(m_ctx, m_pdf, name);
        begun = 1;
        ok = change(pdf_page_from_fz_page(m_ctx, p));
        begun = 0;
        if (ok)
            pdf_end_operation(m_ctx, m_pdf);
        else
            pdf_abandon_operation(m_ctx, m_pdf);
    }
    fz_always(m_ctx) fz_drop_page(m_ctx, p);
    fz_catch(m_ctx)
    {
        ok = false;
        if (begun) {
            fz_try(m_ctx) pdf_abandon_operation(m_ctx, m_pdf);
            fz_catch(m_ctx) {}
        }
    }
    if (!ok)
        return false;
    if (m_savedStep > before)
        m_savedStep = -1;                    // the saved state was in the redo steps just dropped
    touch(page);
    readAnnotations(page);
    l.unlock();
    historyMoved();
    emit annotationsChanged();
    emit pageChanged(page);
    return true;
}

// where the document is in its undo history (0 = as opened)
int PdfDocument::historyStep() const
{
    int steps = 0, at = 0;
    if (m_pdf) {
        fz_try(m_ctx) at = pdf_undoredo_state(m_ctx, m_pdf, &steps);
        fz_catch(m_ctx) at = 0;
    }
    return at;
}

// unsaved = elsewhere in the history than the last save (caller doesn't hold m_lock)
void PdfDocument::historyMoved()
{
    QMutexLocker l(&m_lock);
    const int at = historyStep();
    m_canUndo = m_pdf && pdf_can_undo(m_ctx, m_pdf);
    m_canRedo = m_pdf && pdf_can_redo(m_ctx, m_pdf);
    l.unlock();
    m_dirty = at != m_savedStep;
    emit dirtyChanged();
}

bool PdfDocument::undo() { return step(true); }
bool PdfDocument::redo() { return step(false); }

// one step back or forward; the pages whose annotations differ afterwards are drawn again
bool PdfDocument::step(bool back)
{
    if (!m_pdf)
        return false;
    QMutexLocker l(&m_lock);
    bool ok = false;
    fz_try(m_ctx)
    {
        if (back ? pdf_can_undo(m_ctx, m_pdf) : pdf_can_redo(m_ctx, m_pdf)) {
            back ? pdf_undo(m_ctx, m_pdf) : pdf_redo(m_ctx, m_pdf);
            ok = true;
        }
    }
    fz_catch(m_ctx) ok = false;
    if (!ok)
        return false;
    QList<int> changed;
    for (int i = 0; i < m_annots.size(); ++i) {
        const QVariantList was = m_annots[i];
        readAnnotations(i);
        if (m_annots[i] != was) {
            touch(i);
            changed.append(i);
        }
    }
    l.unlock();
    historyMoved();
    emit annotationsChanged();
    for (int i : std::as_const(changed))
        emit pageChanged(i);
    return true;
}

// MuPDF draws a highlight with rounded ends; shade draws the plain boxes a text selection has:
// the quads filled in multiply (the text stays dark under the ink), set as the appearance
static void squareHighlight(fz_context *ctx, pdf_annot *a)
{
    const int n = pdf_annot_quad_point_count(ctx, a);
    if (n <= 0)
        return;
    int cn = 0;
    float c[4] = {1, 0.85f, 0.2f, 0};
    pdf_annot_color(ctx, a, &cn, c);
    fz_colorspace *cs = cn == 1 ? fz_device_gray(ctx) : cn == 4 ? fz_device_cmyk(ctx) : fz_device_rgb(ctx);
    if (cn != 1 && cn != 3 && cn != 4)
        c[0] = 1, c[1] = 0.85f, c[2] = 0.2f;
    fz_rect bounds = fz_empty_rect;
    for (int i = 0; i < n; ++i)
        bounds = fz_union_rect(bounds, fz_rect_from_quad(pdf_annot_quad_point(ctx, a, i)));
    fz_display_list *list = nullptr;
    fz_device *dev = nullptr;
    fz_path *path = nullptr;
    fz_var(list);
    fz_var(dev);
    fz_var(path);
    fz_try(ctx)
    {
        list = fz_new_display_list(ctx, bounds);
        dev = fz_new_list_device(ctx, list);
        path = fz_new_path(ctx);
        for (int i = 0; i < n; ++i) {
            const fz_rect r = fz_rect_from_quad(pdf_annot_quad_point(ctx, a, i));
            fz_rectto(ctx, path, r.x0, r.y0, r.x1, r.y1);
        }
        fz_begin_group(ctx, dev, bounds, nullptr, 0, 0, FZ_BLEND_MULTIPLY, pdf_annot_opacity(ctx, a));
        fz_fill_path(ctx, dev, path, 0, fz_identity, cs, c, 1, fz_default_color_params);
        fz_end_group(ctx, dev);
        fz_close_device(ctx, dev);
        pdf_set_annot_appearance_from_display_list(ctx, a, "N", nullptr, fz_identity, list);
    }
    fz_always(ctx)
    {
        fz_drop_path(ctx, path);
        fz_drop_device(ctx, dev);
        fz_drop_display_list(ctx, list);
    }
    fz_catch(ctx) fz_rethrow(ctx);
}

bool PdfDocument::addHighlight(int page, double ax, double ay, double bx, double by, const QColor &color)
{
    if (!m_pdf)
        return false;
    const QByteArray quote = selectionText(page, ax, ay, bx, by).left(500).toUtf8();
    QMutexLocker l(&m_lock);
    fz_stext_page *s = stext(page);
    if (!s)
        return false;
    fz_quad quads[1000];
    const int n = fz_highlight_selection(m_ctx, s, fz_make_point(ax, ay), fz_make_point(bx, by), quads, 1000);
    if (n <= 0)
        return false;
    return changeAnnots(l, page, "highlight", [&](pdf_page *pp) {
        pdf_annot *a = pdf_create_annot(m_ctx, pp, PDF_ANNOT_HIGHLIGHT);
        const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
        fz_try(m_ctx)
        {
            pdf_set_annot_color(m_ctx, a, 3, rgb);
            for (int i = 0; i < n; ++i)
                pdf_add_annot_quad_point(m_ctx, a, quads[i]);
            pdf_set_annot_contents(m_ctx, a, quote.constData());
            pdf_update_annot(m_ctx, a);
            squareHighlight(m_ctx, a);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, a);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

bool PdfDocument::addNote(int page, double x, double y, const QString &text, const QColor &color)
{
    const QByteArray t = text.toUtf8();
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "note", [&](pdf_page *pp) {
        pdf_annot *a = pdf_create_annot(m_ctx, pp, PDF_ANNOT_TEXT);
        const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
        fz_try(m_ctx)
        {
            pdf_set_annot_rect(m_ctx, a, fz_make_rect(x, y, x + 20, y + 20));
            pdf_set_annot_color(m_ctx, a, 3, rgb);
            pdf_set_annot_icon_name(m_ctx, a, "Comment");
            pdf_set_annot_contents(m_ctx, a, t.constData());
            pdf_update_annot(m_ctx, a);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, a);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

// the index-th annotation of a page, counting every kind (as readAnnotations numbers them)
static pdf_annot *nthAnnot(fz_context *ctx, pdf_page *pp, int index)
{
    pdf_annot *a = pp ? pdf_first_annot(ctx, pp) : nullptr;
    for (int i = 0; a && i < index; ++i)
        a = pdf_next_annot(ctx, a);
    return a;
}

bool PdfDocument::editAnnotation(int page, int index, const QString &text, const QColor &color)
{
    const QByteArray t = text.toUtf8();
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "edit", [&](pdf_page *pp) {
        pdf_annot *a = nthAnnot(m_ctx, pp, index);
        if (!a)
            return false;
        const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
        pdf_set_annot_color(m_ctx, a, 3, rgb);
        pdf_set_annot_contents(m_ctx, a, t.constData());
        pdf_update_annot(m_ctx, a);
        if (pdf_annot_type(m_ctx, a) == PDF_ANNOT_HIGHLIGHT)
            squareHighlight(m_ctx, a);
        return true;
    });
}

bool PdfDocument::removeAnnotation(int page, int index)
{
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "delete", [&](pdf_page *pp) {
        pdf_annot *a = nthAnnot(m_ctx, pp, index);
        if (!a)
            return false;
        pdf_delete_annot(m_ctx, pp, a);
        return true;
    });
}

bool PdfDocument::save()
{
    if (!m_pdf || !m_dirty)
        return !m_dirty;
    QMutexLocker l(&m_lock);
    const QByteArray target = QFile::encodeName(m_path);
    bool ok = false;
    // append the changes when the file allows it (and is still the one we read: appending to a
    // file another program rewrote would break it); otherwise write a new file and swap it in
    if (!m_stale && pdf_can_be_saved_incrementally(m_ctx, m_pdf)) {
        pdf_write_options o = pdf_default_write_options;
        o.do_incremental = 1;
        fz_try(m_ctx)
        {
            pdf_save_document(m_ctx, m_pdf, target.constData(), &o);
            ok = true;
        }
        fz_catch(m_ctx) ok = false;
    }
    if (!ok) {
        const QString tmp = m_path + QStringLiteral(".shade-tmp");
        const QByteArray t = QFile::encodeName(tmp);
        pdf_write_options o = pdf_default_write_options;
        o.do_garbage = 1;
        fz_try(m_ctx)
        {
            pdf_save_document(m_ctx, m_pdf, t.constData(), &o);
            ok = true;
        }
        fz_catch(m_ctx) ok = false;
        if (ok) {
            QFile::remove(m_path + QStringLiteral(".shade-old"));
            ok = QFile::rename(m_path, m_path + QStringLiteral(".shade-old")) && QFile::rename(tmp, m_path);
            if (ok)
                QFile::remove(m_path + QStringLiteral(".shade-old"));
        }
    }
    l.unlock();
    if (ok) {
        // read the file back: MuPDF's in-memory document no longer matches the file after a
        // save (the undo journal breaks across it, and a swapped-in file is a new one), and the
        // next save must append to what is really on disk. The history restarts here.
        load(m_path, true);
    } else {
        m_error = QStringLiteral("could not save annotations");
        emit loaded();
    }
    return ok;
}
