#include "pdfdocument.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QPainter>
#include <QPointer>
#include <QSaveFile>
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
    m_stopRecognizing = true;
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
    m_links.clear();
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
    path = QFileInfo(path).absoluteFilePath();
    if (path != m_path)
        m_password.clear();
    m_wrongPassword = false;
    return load(path, false);
}

void PdfDocument::close()
{
    m_password.clear();
    m_wrongPassword = false;
    load({}, false);
}

bool PdfDocument::unlock(const QString &password)
{
    m_password = password;
    m_wrongPassword = false;
    const bool ok = load(m_path, false);
    if (m_locked) {
        m_wrongPassword = true;
        m_password.clear();
        emit loaded();
    }
    return ok;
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
    m_fields.clear();
    m_labels.clear();
    m_outline.clear();
    m_hits.clear();
    m_error.clear();
    m_title.clear();
    m_properties.clear();
    m_dirty = m_locked = m_encrypted = m_pagesTouched = false;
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
    if (!path.isEmpty()) {
        m_watch.addPath(path);
        m_watch.addPath(QFileInfo(path).absolutePath());
    }
    m_settle.stop();
    m_stamp = stamp();
    m_stale = false;

    const QByteArray p = QFile::encodeName(path), pass = m_password.toUtf8();
    if (!path.isEmpty()) {
        fz_try(m_ctx)
        {
            m_doc = fz_open_document(m_ctx, p.constData());
            m_encrypted = fz_needs_password(m_ctx, m_doc);
            if (m_encrypted && !fz_authenticate_password(m_ctx, m_doc, pass.constData())) {
                m_locked = true;
            } else {
                m_pdf = pdf_specifics(m_ctx, m_doc);
                m_sizes.resize(fz_count_pages(m_ctx, m_doc));
            }
        }
        fz_catch(m_ctx)
        {
            m_error = QString::fromUtf8(fz_caught_message(m_ctx));
            m_sizes.clear();
            closeDoc();
        }
    }
    if (m_locked)
        closeDoc();
    if (m_doc) {
        m_rev = keepImages && oldRev.size() == m_sizes.size() ? oldRev : QVector<int>(m_sizes.size(), 0);
        readPages();
        // after a damaged file was repaired by reading it: undo starts from what is there now
        if (m_pdf) {
            fz_try(m_ctx) pdf_enable_journal(m_ctx, m_pdf);
            fz_catch(m_ctx) {}
        }
        readProperties();
    }
    l.unlock();

    emit loaded();
    emit pagesChanged();
    emit propertiesChanged();
    emit annotationsChanged();
    emit hitsChanged();
    emit dirtyChanged();
    return m_doc != nullptr;
}

// everything that is known per page (caller holds m_lock); m_rev is the caller's
void PdfDocument::readPages()
{
    int n = 0;
    fz_try(m_ctx) n = fz_count_pages(m_ctx, m_doc);
    fz_catch(m_ctx) n = 0;
    m_sizes.resize(n);
    m_annots.resize(n);
    m_fields.resize(n);
    m_labels.resize(n);
    m_links.clear();
    for (int i = 0; i < n; ++i) {
        char label[64] = "";
        fz_page *page = nullptr;
        fz_var(page);
        fz_try(m_ctx)
        {
            page = fz_load_page(m_ctx, m_doc, i);
            const fz_rect b = fz_bound_page(m_ctx, page);
            m_sizes[i] = QSizeF(b.x1 - b.x0, b.y1 - b.y0);
            if (m_pdf)
                pdf_page_label(m_ctx, m_pdf, i, label, sizeof label);
        }
        fz_always(m_ctx) fz_drop_page(m_ctx, page);
        fz_catch(m_ctx) {
            if (m_sizes[i].isEmpty())
                m_sizes[i] = QSizeF(612, 792);      // a broken page: blank, the others still show
        }
        m_labels[i] = label[0] ? QString::fromUtf8(label) : QString::number(i + 1);
        if (m_pdf) {
            readAnnotations(i);
            readFields(i);
        }
    }
    m_outline.clear();
    fz_outline *o = nullptr;
    fz_try(m_ctx) o = fz_load_outline(m_ctx, m_doc);
    fz_catch(m_ctx) o = nullptr;
    flattenOutline(m_ctx, m_doc, o, 0, m_outline);
    fz_drop_outline(m_ctx, o);
}

void PdfDocument::readProperties()
{
    // caller holds m_lock
    auto meta = [this](const char *key) {
        char buf[1024] = "";
        fz_try(m_ctx) {
            if (fz_lookup_metadata(m_ctx, m_doc, key, buf, sizeof buf) <= 0)
                buf[0] = 0;
        }
        fz_catch(m_ctx) buf[0] = 0;
        return QString::fromUtf8(buf);
    };
    // "D:20251224093000+01'00'"
    auto date = [&](const char *key) {
        const QString t = meta(key).remove(QStringLiteral("D:"));
        const QDateTime d = QDateTime::fromString(t.left(14), QStringLiteral("yyyyMMddHHmmss"));
        return d.isValid() ? QVariant(d) : QVariant();
    };
    m_title = meta(FZ_META_INFO_TITLE);
    m_properties = {{QStringLiteral("title"), m_title},
                    {QStringLiteral("author"), meta(FZ_META_INFO_AUTHOR)},
                    {QStringLiteral("subject"), meta(FZ_META_INFO_SUBJECT)},
                    {QStringLiteral("keywords"), meta(FZ_META_INFO_KEYWORDS)},
                    {QStringLiteral("creator"), meta(FZ_META_INFO_CREATOR)},
                    {QStringLiteral("producer"), meta(FZ_META_INFO_PRODUCER)},
                    {QStringLiteral("created"), date(FZ_META_INFO_CREATIONDATE)},
                    {QStringLiteral("modified"), date(FZ_META_INFO_MODIFICATIONDATE)},
                    {QStringLiteral("format"), meta(FZ_META_FORMAT)},
                    {QStringLiteral("encryption"), m_encrypted ? meta(FZ_META_ENCRYPTION) : QString()},
                    {QStringLiteral("size"), QFileInfo(m_path).size()}};
}

QString PdfDocument::pageLabel(int page) const
{
    return page >= 0 && page < m_labels.size() ? m_labels[page] : QString::number(page + 1);
}

int PdfDocument::pageOfLabel(const QString &label) const
{
    return int(m_labels.indexOf(label.trimmed()));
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
    m_links.remove(page);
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

// the first and last character of a page, or of the paragraph a point is in or nearest to
static bool ends(fz_stext_page *s, const fz_point *at, fz_point *first, fz_point *last)
{
    auto middle = [](const fz_quad &q) { return fz_make_point((q.ul.x + q.lr.x) / 2, (q.ul.y + q.lr.y) / 2); };
    const fz_stext_block *best = nullptr;
    float near = 1e9f;
    bool any = false;
    for (fz_stext_block *b = s->first_block; b; b = b->next) {
        if (b->type != FZ_STEXT_BLOCK_TEXT || !b->u.t.first_line || !b->u.t.first_line->first_char)
            continue;
        if (at) {
            const float dx = qMax(0.f, qMax(b->bbox.x0 - at->x, at->x - b->bbox.x1)), dy = qMax(0.f, qMax(b->bbox.y0 - at->y, at->y - b->bbox.y1));
            if (dx + dy < near) {
                near = dx + dy;
                best = b;
            }
            continue;
        }
        if (!any)
            *first = middle(b->u.t.first_line->first_char->quad);
        any = true;
        for (fz_stext_line *l = b->u.t.first_line; l; l = l->next)
            if (l->last_char)
                *last = middle(l->last_char->quad);
    }
    if (at && best && near < 12) {
        any = true;
        *first = middle(best->u.t.first_line->first_char->quad);
        for (fz_stext_line *l = best->u.t.first_line; l; l = l->next)
            if (l->last_char)
                *last = middle(l->last_char->quad);
    }
    // the outer edge of the last character: half a character past its middle is still nearest to its end
    if (any)
        last->x += 1e-3f;
    return any;
}

QVariantMap PdfDocument::span(int pa, double ax, double ay, int pb, double bx, double by, int mode)
{
    QMutexLocker l(&m_lock);
    if (!m_doc || pa < 0 || pb < 0 || pa >= m_sizes.size() || pb >= m_sizes.size())
        return {};
    if (pb < pa) {
        std::swap(pa, pb);
        std::swap(ax, bx);
        std::swap(ay, by);
    }
    fz_point a = fz_make_point(ax, ay), b = fz_make_point(bx, by);
    fz_stext_page *sa = stext(pa), *sb = stext(pb);
    if (!sa || !sb)
        return {};
    if (mode == 1) {
        if (pa == pb) {
            fz_snap_selection(m_ctx, sa, &a, &b, FZ_SELECT_WORDS);
        } else {
            fz_point a2 = a, b2 = b;
            fz_snap_selection(m_ctx, sa, &a, &a2, FZ_SELECT_WORDS);
            fz_snap_selection(m_ctx, sb, &b2, &b, FZ_SELECT_WORDS);
        }
    } else if (mode == 2) {
        fz_point end;
        const fz_point at = a;
        if (!ends(sa, &at, &a, &end))
            return {};
        pb = pa;
        b = end;
    }
    auto place = [](int page, fz_point p) { return QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("x"), p.x}, {QStringLiteral("y"), p.y}}; };
    QVariantList pages;
    QVector<fz_quad> quads(4000);
    for (int i = pa; i <= pb; ++i) {
        fz_stext_page *s = stext(i);
        fz_point first, last;
        if (!s || !ends(s, nullptr, &first, &last))
            continue;
        const int n = fz_highlight_selection(m_ctx, s, i == pa ? a : first, i == pb ? b : last, quads.data(), int(quads.size()));
        QVariantList rects;
        for (int k = 0; k < n; ++k)
            rects.append(rectMap(fz_rect_from_quad(quads[k])));
        if (n)
            pages.append(QVariantMap{{QStringLiteral("page"), i}, {QStringLiteral("rects"), rects}});
    }
    if (pages.isEmpty())
        return {};
    return {{QStringLiteral("from"), place(pa, a)}, {QStringLiteral("to"), place(pb, b)}, {QStringLiteral("pages"), pages}};
}

struct End { int page; fz_point at; };
static End endOf(const QVariantMap &span, const char *which)
{
    const QVariantMap m = span.value(QLatin1String(which)).toMap();
    return {m.value(QStringLiteral("page"), -1).toInt(), fz_make_point(m.value(QStringLiteral("x")).toFloat(), m.value(QStringLiteral("y")).toFloat())};
}

QString PdfDocument::spanText(const QVariantMap &span)
{
    const End a = endOf(span, "from"), b = endOf(span, "to");
    QMutexLocker l(&m_lock);
    QStringList out;
    for (int i = a.page; m_doc && i >= 0 && i <= b.page && i < m_sizes.size(); ++i) {
        fz_stext_page *s = stext(i);
        fz_point first, last;
        if (!s || !ends(s, nullptr, &first, &last))
            continue;
        char *c = nullptr;
        fz_var(c);
        fz_try(m_ctx) c = fz_copy_selection(m_ctx, s, i == a.page ? a.at : first, i == b.page ? b.at : last, 0);
        fz_catch(m_ctx) c = nullptr;
        out.append(QString::fromUtf8(c ? c : "").trimmed());
        fz_free(m_ctx, c);
    }
    return out.join(QLatin1Char('\n')).trimmed();
}

QString PdfDocument::pageText(int page)
{
    {
        QMutexLocker l(&m_lock);
        fz_stext_page *s = m_doc && page >= 0 && page < m_sizes.size() ? stext(page) : nullptr;
        fz_point first, last;
        if (!s || !ends(s, nullptr, &first, &last))
            return {};
        l.unlock();
        return spanText({{QStringLiteral("from"), QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("x"), first.x}, {QStringLiteral("y"), first.y}}},
                         {QStringLiteral("to"), QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("x"), last.x}, {QStringLiteral("y"), last.y}}}});
    }
}

bool PdfDocument::copyArea(int page, double x, double y, double w, double h)
{
    const double scale = 300 / 72.0;
    const QImage all = render(page, scale);
    const QImage part = all.copy(QRectF(x * scale, y * scale, w * scale, h * scale).toAlignedRect().intersected(all.rect()));
    if (all.isNull() || part.isNull())
        return false;
    QGuiApplication::clipboard()->setImage(part);
    return true;
}

void PdfDocument::copyText(const QString &text)
{
    if (!text.isEmpty())
        QGuiApplication::clipboard()->setText(text);
}

QVariantMap PdfDocument::linkAt(int page, double x, double y)
{
    if (page < 0 || page >= m_sizes.size())
        return {};
    if (!m_links.contains(page)) {                 // (the mouse moves: read once per page)
        QVariantList list;
        QMutexLocker l(&m_lock);
        fz_page *p = nullptr;
        fz_link *links = nullptr;
        fz_var(p);
        fz_var(links);
        fz_try(m_ctx)
        {
            p = fz_load_page(m_ctx, m_doc, page);
            links = fz_load_links(m_ctx, p);
            for (fz_link *k = links; k; k = k->next) {
                QVariantMap m = rectMap(k->rect);
                if (fz_is_external_link(m_ctx, k->uri)) {
                    m.insert(QStringLiteral("uri"), QString::fromUtf8(k->uri));
                } else {
                    float lx = 0, ly = 0;
                    const fz_location loc = fz_resolve_link(m_ctx, m_doc, k->uri, &lx, &ly);
                    m.insert(QStringLiteral("page"), fz_page_number_from_location(m_ctx, m_doc, loc));
                    m.insert(QStringLiteral("to"), ly);
                }
                list.append(m);
            }
        }
        fz_always(m_ctx)
        {
            fz_drop_link(m_ctx, links);
            fz_drop_page(m_ctx, p);
        }
        fz_catch(m_ctx) {}
        m_links.insert(page, list);
    }
    for (const QVariant &v : std::as_const(m_links[page])) {
        const QVariantMap m = v.toMap();
        if (QRectF(m[QStringLiteral("x")].toDouble(), m[QStringLiteral("y")].toDouble(), m[QStringLiteral("w")].toDouble(), m[QStringLiteral("h")].toDouble()).contains(x, y))
            return m;
    }
    return {};
}

// --- search ------------------------------------------------------------------------------

// the line a rectangle is in, for the list of results; and whether the characters beside a hit are
// part of a word
static QString lineAt(fz_stext_page *s, fz_rect r, int *before, int *after)
{
    const float cy = (r.y0 + r.y1) / 2, cx = (r.x0 + r.x1) / 2;
    *before = *after = 0;
    for (fz_stext_block *b = s->first_block; b; b = b->next) {
        if (b->type != FZ_STEXT_BLOCK_TEXT)
            continue;
        for (fz_stext_line *l = b->u.t.first_line; l; l = l->next) {
            if (cy < l->bbox.y0 || cy > l->bbox.y1 || cx < l->bbox.x0 || cx > l->bbox.x1)
                continue;
            QString t;
            for (fz_stext_char *c = l->first_char; c; c = c->next) {
                const float x = (c->quad.ul.x + c->quad.lr.x) / 2;
                if (x < r.x0)
                    *before = c->c;
                else if (x > r.x1 && !*after)
                    *after = c->c;
                t += QString::fromUcs4(reinterpret_cast<const char32_t *>(&c->c), 1);
            }
            return t.simplified();
        }
    }
    return {};
}

void PdfDocument::search(const QString &needle, bool matchCase, bool wholeWords)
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
    QThread *t = QThread::create([this, self, gen, n, pages, matchCase, wholeWords] {
        fz_search_options how = FZ_SEARCH_EXACT;
        if (!matchCase)
            how = fz_search_options(FZ_SEARCH_IGNORE_CASE | FZ_SEARCH_IGNORE_DIACRITICS);
        auto letter = [](int c) { return c && (QChar::isLetterOrNumber(char32_t(c)) || c == '_'); };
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
                fz_stext_page *text = stext(i);
                fz_try(m_ctx) count = text ? fz_match_stext_page(m_ctx, text, n.constData(), marks, quads, 512, how) : 0;
                fz_catch(m_ctx) count = 0;
                // a hit broken over two lines is several quads, of which the first is marked
                for (int k = 0; k < count;) {
                    int end = k + 1;
                    while (end < count && !marks[end])
                        ++end;
                    const fz_rect first = fz_rect_from_quad(quads[k]), last = fz_rect_from_quad(quads[end - 1]);
                    int before, after, skip;
                    QVariantMap h = rectMap(first);
                    h.insert(QStringLiteral("text"), lineAt(text, first, &before, &after));
                    if (end - k > 1)
                        lineAt(text, last, &skip, &after);
                    if (!wholeWords || (!letter(before) && !letter(after))) {
                        QVariantList rects;
                        for (int q = k; q < end; ++q)
                            rects.append(rectMap(fz_rect_from_quad(quads[q])));
                        h.insert(QStringLiteral("page"), i);
                        h.insert(QStringLiteral("rects"), rects);
                        found.append(h);
                    }
                    k = end;
                }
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
    case PDF_ANNOT_SQUARE: return QStringLiteral("rectangle");
    case PDF_ANNOT_CIRCLE: return QStringLiteral("ellipse");
    case PDF_ANNOT_LINE: return QStringLiteral("line");
    case PDF_ANNOT_STAMP: return QStringLiteral("stamp");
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
            if (t == PDF_ANNOT_FREE_TEXT) {          // its color is the text's (the annotation's own is the paper)
                const char *font = nullptr;
                float size = 0, tc[4] = {0, 0, 0, 0};
                int tn = 0;
                pdf_annot_default_appearance(m_ctx, a, &font, &size, &tn, tc);
                col = tn == 3 ? QColor::fromRgbF(tc[0], tc[1], tc[2]) : QColor(Qt::black);
            }
            const fz_rect r = pdf_bound_annot(m_ctx, a);
            QVariantList path;                       // ink and lines: where they run
            if (t == PDF_ANNOT_INK) {
                for (int k = 0; k < pdf_annot_ink_list_count(m_ctx, a); ++k) {
                    QVariantList stroke;
                    for (int v = 0; v < pdf_annot_ink_list_stroke_count(m_ctx, a, k); ++v) {
                        const fz_point q = pdf_annot_ink_list_stroke_vertex(m_ctx, a, k, v);
                        stroke.append(QPointF(q.x, q.y));
                    }
                    path.append(QVariant(stroke));
                }
            } else if (t == PDF_ANNOT_LINE) {
                fz_point p1, p2;
                pdf_annot_line(m_ctx, a, &p1, &p2);
                path.append(QVariant(QVariantList{QPointF(p1.x, p1.y), QPointF(p2.x, p2.y)}));
            }
            list.append(QVariantMap{{QStringLiteral("path"), path},
                                    {QStringLiteral("page"), page},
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

// One step of MuPDF's undo journal (caller holds m_lock): what change() does, or nothing.
bool PdfDocument::operation(const char *name, const std::function<bool()> &change)
{
    if (!m_pdf)
        return false;
    const int before = historyStep();
    bool ok = false;
    int begun = 0;
    fz_var(begun);
    fz_var(ok);
    fz_try(m_ctx)
    {
        pdf_begin_operation(m_ctx, m_pdf, name);
        begun = 1;
        ok = change();
        begun = 0;
        if (ok)
            pdf_end_operation(m_ctx, m_pdf);
        else
            pdf_abandon_operation(m_ctx, m_pdf);
    }
    fz_catch(m_ctx)
    {
        qWarning("shade-pdf: %s: %s", name, fz_caught_message(m_ctx));
        ok = false;
        if (begun) {
            fz_try(m_ctx) pdf_abandon_operation(m_ctx, m_pdf);
            fz_catch(m_ctx) {}
        }
    }
    if (ok && m_savedStep > before)
        m_savedStep = -1;                    // the saved state was in the redo steps just dropped
    return ok;
}

// One step that changes the annotations or fields of some pages (caller holds l, the lock):
// change() is called with each page, loaded. Then they are read and drawn again, and, unlocked, the
// views are told.
bool PdfDocument::change(QMutexLocker<QMutex> &l, const char *name, const QList<int> &pages,
                         const std::function<bool(pdf_page *, int)> &change)
{
    for (int p : pages)
        if (p < 0 || p >= m_sizes.size())
            return false;
    const bool ok = operation(name, [&] {
        bool any = false;
        for (int i : pages) {
            fz_page *p = fz_load_page(m_ctx, m_doc, i);
            fz_try(m_ctx)
            {
                any |= change(pdf_page_from_fz_page(m_ctx, p), i);
                pdf_update_page(m_ctx, pdf_page_from_fz_page(m_ctx, p));
            }
            fz_always(m_ctx) fz_drop_page(m_ctx, p);
            fz_catch(m_ctx) fz_rethrow(m_ctx);
        }
        return any;
    });
    if (!ok)
        return false;
    for (int i : pages) {
        touch(i);
        readAnnotations(i);
    }
    l.unlock();
    historyMoved();
    emit annotationsChanged();
    for (int i : pages)
        emit pageChanged(i);
    return true;
}

bool PdfDocument::changeAnnots(QMutexLocker<QMutex> &l, int page, const char *name,
                               const std::function<bool(pdf_page *)> &one)
{
    return change(l, name, {page}, [&](pdf_page *p, int) { return one(p); });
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
    const QVector<int> ids = pageIds();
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
    if (pageIds() != ids) {                  // whole pages came, went or turned
        for (auto *d : std::as_const(m_lists))
            fz_drop_display_list(m_ctx, d);
        m_lists.clear();
        for (auto *t : std::as_const(m_stext))
            fz_drop_stext_page(m_ctx, t);
        m_stext.clear();
        readPages();
        m_rev = QVector<int>(m_sizes.size(), (++m_epoch) * 1000);
        m_pagesTouched = true;
        readProperties();
        l.unlock();
        historyMoved();
        emit pagesChanged();
        emit propertiesChanged();
        emit annotationsChanged();
        return true;
    }
    const QVariantMap wasProperties = m_properties;
    readProperties();
    QList<int> changed, filled;
    for (int i = 0; i < m_annots.size(); ++i) {
        const QVariantList was = m_annots[i], had = m_fields[i];
        readAnnotations(i);
        if (!had.isEmpty())
            readFields(i);
        if (m_fields[i] != had)
            filled.append(i);
        if (m_annots[i] != was || m_fields[i] != had) {
            touch(i);
            changed.append(i);
        }
    }
    l.unlock();
    historyMoved();
    emit annotationsChanged();
    if (m_properties != wasProperties)
        emit propertiesChanged();
    for (int i : std::as_const(changed))
        emit pageChanged(i);
    for (int i : std::as_const(filled))
        emit fieldsChanged(i);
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

bool PdfDocument::addMarkup(const QString &type, const QVariantMap &span, const QColor &color)
{
    if (!m_pdf)
        return false;
    const enum pdf_annot_type t = type == QLatin1String("underline") ? PDF_ANNOT_UNDERLINE
                                : type == QLatin1String("strike") ? PDF_ANNOT_STRIKE_OUT : PDF_ANNOT_HIGHLIGHT;
    const End a = endOf(span, "from"), b = endOf(span, "to");
    const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
    struct Part { QVector<fz_quad> quads; QByteArray quote; };
    QHash<int, Part> parts;
    QList<int> pages;
    for (const QVariant &v : span.value(QStringLiteral("pages")).toList()) {
        const int page = v.toMap().value(QStringLiteral("page")).toInt();
        QVariantMap here = span;                   // this page's share of the text
        QMutexLocker l(&m_lock);
        fz_stext_page *s = stext(page);
        fz_point first, last;
        if (!s || !ends(s, nullptr, &first, &last))
            continue;
        const fz_point from = page == a.page ? a.at : first, to = page == b.page ? b.at : last;
        Part p;
        p.quads.resize(4000);
        p.quads.resize(fz_highlight_selection(m_ctx, s, from, to, p.quads.data(), 4000));
        l.unlock();
        if (p.quads.isEmpty())
            continue;
        here[QStringLiteral("from")] = QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("x"), from.x}, {QStringLiteral("y"), from.y}};
        here[QStringLiteral("to")] = QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("x"), to.x}, {QStringLiteral("y"), to.y}};
        p.quote = spanText(here).left(500).toUtf8();
        parts.insert(page, p);
        pages.append(page);
    }
    if (pages.isEmpty())
        return false;
    QMutexLocker l(&m_lock);
    return change(l, type.toLatin1().constData(), pages, [&](pdf_page *pp, int page) {
        const Part &p = parts[page];
        pdf_annot *an = pdf_create_annot(m_ctx, pp, t);
        fz_try(m_ctx)
        {
            pdf_set_annot_color(m_ctx, an, 3, rgb);
            for (const fz_quad &q : p.quads)
                pdf_add_annot_quad_point(m_ctx, an, q);
            pdf_set_annot_contents(m_ctx, an, p.quote.constData());
            pdf_update_annot(m_ctx, an);
            if (t == PDF_ANNOT_HIGHLIGHT)
                squareHighlight(m_ctx, an);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, an);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

static QVector<fz_point> pointsOf(const QVariantList &l)
{
    QVector<fz_point> out;
    for (const QVariant &v : l) {
        const QPointF p = v.canConvert<QPointF>() && !v.toMap().contains(QStringLiteral("x")) ? v.toPointF()
                        : QPointF(v.toMap().value(QStringLiteral("x")).toDouble(), v.toMap().value(QStringLiteral("y")).toDouble());
        out.append(fz_make_point(p.x(), p.y()));
    }
    return out;
}

bool PdfDocument::addShape(int page, const QString &type, const QVariantList &points, const QColor &color, double width)
{
    const QVector<fz_point> p = pointsOf(points);
    const bool ink = type == QLatin1String("ink"), line = type == QLatin1String("line") || type == QLatin1String("arrow");
    if (p.isEmpty() || (!ink && p.size() < 2))
        return false;
    const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, type.toLatin1().constData(), [&](pdf_page *pp) {
        pdf_annot *a = pdf_create_annot(m_ctx, pp, ink ? PDF_ANNOT_INK : line ? PDF_ANNOT_LINE
                                                   : type == QLatin1String("ellipse") ? PDF_ANNOT_CIRCLE : PDF_ANNOT_SQUARE);
        fz_try(m_ctx)
        {
            pdf_set_annot_color(m_ctx, a, 3, rgb);
            pdf_set_annot_border_width(m_ctx, a, width);
            if (ink) {
                pdf_add_annot_ink_list_stroke(m_ctx, a);
                for (const fz_point &q : p)
                    pdf_add_annot_ink_list_stroke_vertex(m_ctx, a, q);
                if (p.size() == 1)                 // a dot
                    pdf_add_annot_ink_list_stroke_vertex(m_ctx, a, fz_make_point(p[0].x + 0.1f, p[0].y));
            } else if (line) {
                pdf_set_annot_line(m_ctx, a, p.first(), p.last());
                if (type == QLatin1String("arrow"))
                    pdf_set_annot_line_ending_styles(m_ctx, a, PDF_ANNOT_LE_NONE, PDF_ANNOT_LE_CLOSED_ARROW);
            } else {
                pdf_set_annot_rect(m_ctx, a, fz_make_rect(qMin(p.first().x, p.last().x), qMin(p.first().y, p.last().y),
                                                          qMax(p.first().x, p.last().x), qMax(p.first().y, p.last().y)));
            }
            pdf_update_annot(m_ctx, a);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, a);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

bool PdfDocument::addText(int page, double x, double y, double w, double h, const QString &text, const QColor &color, double size)
{
    const QByteArray t = text.toUtf8();
    const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "text", [&](pdf_page *pp) {
        pdf_annot *a = pdf_create_annot(m_ctx, pp, PDF_ANNOT_FREE_TEXT);
        fz_try(m_ctx)
        {
            pdf_set_annot_rect(m_ctx, a, fz_make_rect(x, y, x + w, y + h));
            pdf_set_annot_border_width(m_ctx, a, 0);
            pdf_set_annot_default_appearance(m_ctx, a, "Helv", size, 3, rgb);
            pdf_set_annot_contents(m_ctx, a, t.constData());
            pdf_update_annot(m_ctx, a);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, a);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

bool PdfDocument::addSignature(int page, double x, double y, double w, double h, const QVariantList &strokes, const QColor &color)
{
    const float rgb[3] = {float(color.redF()), float(color.greenF()), float(color.blueF())};
    QVector<QVector<fz_point>> all;
    for (const QVariant &s : strokes) {
        QVector<fz_point> p = pointsOf(s.toList());
        for (fz_point &q : p)
            q = fz_make_point(x + q.x * w, y + q.y * h);
        if (p.size() == 1)
            p.append(fz_make_point(p[0].x + 0.1f, p[0].y));
        if (!p.isEmpty())
            all.append(p);
    }
    if (all.isEmpty())
        return false;
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "signature", [&](pdf_page *pp) {
        pdf_annot *a = pdf_create_annot(m_ctx, pp, PDF_ANNOT_INK);
        fz_try(m_ctx)
        {
            pdf_set_annot_color(m_ctx, a, 3, rgb);
            pdf_set_annot_border_width(m_ctx, a, qBound(0.6, w / 110, 3.0));
            for (const auto &p : std::as_const(all)) {
                pdf_add_annot_ink_list_stroke(m_ctx, a);
                for (const fz_point &q : p)
                    pdf_add_annot_ink_list_stroke_vertex(m_ctx, a, q);
            }
            pdf_update_annot(m_ctx, a);
        }
        fz_always(m_ctx) pdf_drop_annot(m_ctx, a);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

bool PdfDocument::addPicture(int page, double x, double y, double w, double h, const QString &file)
{
    const QByteArray f = QFile::encodeName(file.startsWith(QLatin1String("file:")) ? QUrl(file).toLocalFile() : file);
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "picture", [&](pdf_page *pp) {
        fz_image *im = fz_new_image_from_file(m_ctx, f.constData());
        pdf_annot *a = nullptr;
        fz_var(a);
        fz_try(m_ctx)
        {
            // as large as fits the rectangle, in its own proportions
            const double k = qMin(w / qMax(1, im->w), h / qMax(1, im->h));
            const double pw = im->w * k, ph = im->h * k;
            a = pdf_create_annot(m_ctx, pp, PDF_ANNOT_STAMP);
            pdf_set_annot_rect(m_ctx, a, fz_make_rect(x, y, x + pw, y + ph));
            pdf_set_annot_stamp_image(m_ctx, a, im);
            pdf_update_annot(m_ctx, a);
        }
        fz_always(m_ctx)
        {
            pdf_drop_annot(m_ctx, a);
            fz_drop_image(m_ctx, im);
        }
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

// the topmost annotation at a point; ink and lines only where they are drawn
QVariantMap PdfDocument::annotationAt(int page, double x, double y, double reach) const
{
    if (!m_pdf || page < 0 || page >= m_annots.size())
        return {};
    const QVariantList &all = m_annots[page];
    for (int i = int(all.size()) - 1; i >= 0; --i) {
        const QVariantMap m = all[i].toMap();
        const QRectF r(m[QStringLiteral("x")].toDouble(), m[QStringLiteral("y")].toDouble(), m[QStringLiteral("w")].toDouble(), m[QStringLiteral("h")].toDouble());
        if (!r.adjusted(-reach, -reach, reach, reach).contains(x, y))
            continue;
        const QString type = m[QStringLiteral("type")].toString();
        if (type == QLatin1String("rectangle") || type == QLatin1String("ellipse")) {
            if (r.adjusted(reach * 2, reach * 2, -reach * 2, -reach * 2).contains(x, y))
                continue;                          // (inside: what is under it)
            return m;
        }
        const QVariantList path = m[QStringLiteral("path")].toList();
        if (path.isEmpty())
            return m;
        for (const QVariant &s : path) {
            const QVariantList pts = s.toList();
            for (int k = 1; k < pts.size(); ++k) {
                const QPointF a = pts[k - 1].toPointF(), b = pts[k].toPointF(), p(x, y), d = b - a;
                const double len = d.x() * d.x() + d.y() * d.y();
                const double t = len > 0 ? qBound(0.0, QPointF::dotProduct(p - a, d) / len, 1.0) : 0;
                const QPointF o = p - (a + d * t);
                if (o.x() * o.x() + o.y() * o.y() <= reach * reach)
                    return m;
            }
        }
    }
    return {};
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
        const enum pdf_annot_type kind = pdf_annot_type(m_ctx, a);
        if (kind == PDF_ANNOT_FREE_TEXT) {
            const char *font = nullptr;
            float size = 12, was[4];
            int n = 0;
            pdf_annot_default_appearance(m_ctx, a, &font, &size, &n, was);
            pdf_set_annot_default_appearance(m_ctx, a, "Helv", size > 0 ? size : 12, 3, rgb);
        } else if (kind != PDF_ANNOT_STAMP) {
            pdf_set_annot_color(m_ctx, a, 3, rgb);
        }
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

bool PdfDocument::moveAnnotation(int page, int index, double dx, double dy)
{
    QMutexLocker l(&m_lock);
    return changeAnnots(l, page, "move", [&](pdf_page *pp) {
        pdf_annot *a = nthAnnot(m_ctx, pp, index);
        if (!a)
            return false;
        switch (pdf_annot_type(m_ctx, a)) {
        case PDF_ANNOT_INK: {
            QVector<QVector<fz_point>> all;
            for (int k = 0; k < pdf_annot_ink_list_count(m_ctx, a); ++k) {
                QVector<fz_point> s;
                for (int v = 0; v < pdf_annot_ink_list_stroke_count(m_ctx, a, k); ++v)
                    s.append(pdf_annot_ink_list_stroke_vertex(m_ctx, a, k, v));
                all.append(s);
            }
            pdf_clear_annot_ink_list(m_ctx, a);
            for (const auto &s : std::as_const(all)) {
                pdf_add_annot_ink_list_stroke(m_ctx, a);
                for (const fz_point &q : s)
                    pdf_add_annot_ink_list_stroke_vertex(m_ctx, a, fz_make_point(q.x + dx, q.y + dy));
            }
            break;
        }
        case PDF_ANNOT_LINE: {
            fz_point p, q;
            pdf_annot_line(m_ctx, a, &p, &q);
            pdf_set_annot_line(m_ctx, a, fz_make_point(p.x + dx, p.y + dy), fz_make_point(q.x + dx, q.y + dy));
            break;
        }
        case PDF_ANNOT_TEXT: case PDF_ANNOT_FREE_TEXT: case PDF_ANNOT_SQUARE: case PDF_ANNOT_CIRCLE: case PDF_ANNOT_STAMP: {
            const fz_rect r = pdf_annot_rect(m_ctx, a);
            pdf_set_annot_rect(m_ctx, a, fz_make_rect(r.x0 + dx, r.y0 + dy, r.x1 + dx, r.y1 + dy));
            break;
        }
        default:
            return false;                          // markup belongs to its text
        }
        pdf_update_annot(m_ctx, a);
        return true;
    });
}

QString PdfDocument::annotationsText() const
{
    static const QHash<QString, QString> names = {
        {QStringLiteral("highlight"), QStringLiteral("Highlight")}, {QStringLiteral("underline"), QStringLiteral("Underline")},
        {QStringLiteral("strike"), QStringLiteral("Strikethrough")}, {QStringLiteral("note"), QStringLiteral("Note")}, {QStringLiteral("text"), QStringLiteral("Text")}};
    QString out = QStringLiteral("# ") + (m_title.isEmpty() ? fileName() : m_title) + QStringLiteral("\n");
    for (int i = 0; i < m_annots.size(); ++i) {
        bool head = false;
        for (const QVariant &v : m_annots[i]) {
            const QVariantMap m = v.toMap();
            const QString type = m.value(QStringLiteral("type")).toString(), text = m.value(QStringLiteral("text")).toString().trimmed();
            if (text.isEmpty())
                continue;                          // (a drawing has no words)
            if (!head)
                out += QStringLiteral("\n## Page ") + pageLabel(i) + QStringLiteral("\n\n");
            head = true;
            const bool quote = type == QLatin1String("highlight") || type == QLatin1String("underline") || type == QLatin1String("strike");
            out += QStringLiteral("- **") + names.value(type, QStringLiteral("Annotation")) + QStringLiteral(":** ")
                 + (quote ? QStringLiteral("“") + text.simplified() + QStringLiteral("”") : QString(text).replace(QLatin1Char('\n'), QLatin1String("\n  "))) + QLatin1Char('\n');
        }
    }
    return out;
}

// the document as it is now, as one whole file. swap: over a file that exists, only once it is
// written completely
bool PdfDocument::writeFile(const QString &path, bool swap)
{
    // caller holds m_lock
    const QString target = swap ? path + QStringLiteral(".shade-tmp") : path;
    const QByteArray t = QFile::encodeName(target);
    bool ok = false;
    fz_var(ok);
    fz_try(m_ctx)
    {
        pdf_write_options o = pdf_default_write_options;
        o.do_garbage = 3;                          // what nothing refers to any more: deleted pages
        o.do_compress = 1;
        pdf_save_document(m_ctx, m_pdf, t.constData(), &o);
        ok = true;
    }
    fz_catch(m_ctx) m_error = QString::fromUtf8(fz_caught_message(m_ctx));
    if (!ok) {
        QFile::remove(target);
        return false;
    }
    if (!swap)
        return true;
    if (const QFileInfo was(path); was.exists())
        QFile::setPermissions(target, was.permissions());
    if (::rename(t.constData(), QFile::encodeName(path).constData()) == 0)      // replaces it at once, or not at all
        return true;
    m_error = QStringLiteral("The file could not be replaced");
    QFile::remove(target);
    return false;
}

bool PdfDocument::saveCopy(const QString &path)
{
    if (!m_pdf)
        return false;
    QMutexLocker l(&m_lock);
    bool ok = false;
    fz_var(ok);
    fz_try(m_ctx)
    {
        pdf_save_snapshot(m_ctx, m_pdf, QFile::encodeName(path).constData());    // leaves the open one as it is
        ok = true;
    }
    fz_catch(m_ctx) ok = false;
    return ok;
}

bool PdfDocument::saveAs(const QString &pathOrUrl)
{
    const QString path = pathOrUrl.startsWith(QLatin1String("file:")) ? QUrl(pathOrUrl).toLocalFile() : pathOrUrl;
    if (path == m_path)
        return save();
    if (!m_pdf) {                                  // EPUB, XPS …: as it is
        QFile::remove(path);
        return QFile::copy(m_path, path) && open(path);
    }
    const QString password = m_password;
    QMutexLocker l(&m_lock);
    if (!writeFile(path, true)) {
        l.unlock();
        emit failed(QStringLiteral("Could not save the document: ") + m_error);
        m_error.clear();
        return false;
    }
    l.unlock();
    m_password = password;                         // the copy has the same one
    return load(path, true);
}

bool PdfDocument::save()
{
    if (!m_pdf || !m_dirty)
        return !m_dirty;
    QMutexLocker l(&m_lock);
    bool ok = false;
    // append the changes when the file allows it (and is still the one we read: appending to a
    // file another program rewrote would break it); otherwise write a new file and swap it in
    if (!m_stale && !m_pagesTouched && pdf_can_be_saved_incrementally(m_ctx, m_pdf)) {
        pdf_write_options o = pdf_default_write_options;
        o.do_incremental = 1;
        fz_try(m_ctx)
        {
            pdf_save_document(m_ctx, m_pdf, QFile::encodeName(m_path).constData(), &o);
            ok = true;
        }
        fz_catch(m_ctx) ok = false;
    }
    if (!ok)
        ok = writeFile(m_path, true);
    l.unlock();
    if (ok) {
        // read the file back: MuPDF's in-memory document no longer matches the file after a
        // save (the undo journal breaks across it, and a swapped-in file is a new one), and the
        // next save must append to what is really on disk. The history restarts here.
        load(m_path, true);
    } else {
        emit failed(QStringLiteral("Could not save the document: ") + m_error);
        m_error.clear();
    }
    return ok;
}
