#include "pdfdocument.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QPointer>
#include <QProcess>
#include <QTemporaryDir>
#include <QThread>
#include <QUrl>

// PdfDocument: whole pages. Each change is one step of the undo journal, after which everything
// known per page is read again (changePages).

static QList<int> numbers(const QVariantList &pages, int count)
{
    QList<int> out;
    for (const QVariant &v : pages)
        if (const int p = v.toInt(); p >= 0 && p < count && !out.contains(p))
            out.append(p);
    std::sort(out.begin(), out.end());
    return out;
}

static QString localPath(const QString &pathOrUrl)
{
    return pathOrUrl.startsWith(QLatin1String("file:")) ? QUrl(pathOrUrl).toLocalFile() : pathOrUrl;
}

// a page's object and how it is turned: the same list, the same pages
QVector<int> PdfDocument::pageIds() const
{
    QVector<int> ids;
    fz_try(m_ctx)
    {
        const int n = pdf_count_pages(m_ctx, m_pdf);
        for (int i = 0; i < n; ++i) {
            pdf_obj *o = pdf_lookup_page_obj(m_ctx, m_pdf, i);
            ids.append(pdf_to_num(m_ctx, o));
            ids.append(pdf_dict_get_inheritable_int(m_ctx, o, PDF_NAME(Rotate)));
            ids.append(pdf_to_num(m_ctx, pdf_dict_get(m_ctx, o, PDF_NAME(Contents))));       // recognized text adds to it
            ids.append(pdf_array_len(m_ctx, pdf_dict_get(m_ctx, o, PDF_NAME(Contents))));
        }
    }
    fz_catch(m_ctx) ids.append(-1);
    return ids;
}

bool PdfDocument::changePages(const char *name, const std::function<bool()> &change)
{
    if (!m_pdf)
        return false;
    m_searchGen++;
    QMutexLocker l(&m_lock);
    const bool ok = operation(name, change);
    // (also when it failed: abandoning takes back what was done)
    for (auto *d : std::as_const(m_lists))
        fz_drop_display_list(m_ctx, d);
    m_lists.clear();
    for (auto *t : std::as_const(m_stext))
        fz_drop_stext_page(m_ctx, t);
    m_stext.clear();
    readPages();
    m_rev = QVector<int>(m_sizes.size(), (++m_epoch) * 1000);
    if (ok)
        m_pagesTouched = true;
    m_hits.clear();
    m_searching = false;
    l.unlock();
    historyMoved();
    emit pagesChanged();
    emit annotationsChanged();
    emit hitsChanged();
    return ok;
}

bool PdfDocument::turnPages(const QVariantList &pages, int degrees)
{
    const QList<int> list = numbers(pages, pageCount());
    return !list.isEmpty() && changePages("turn", [&] {
        for (int p : list) {
            pdf_obj *o = pdf_lookup_page_obj(m_ctx, m_pdf, p);
            const int now = pdf_dict_get_inheritable_int(m_ctx, o, PDF_NAME(Rotate));
            pdf_dict_put_int(m_ctx, o, PDF_NAME(Rotate), ((now + degrees) % 360 + 360) % 360);
        }
        return true;
    });
}

bool PdfDocument::deletePages(const QVariantList &pages)
{
    const QList<int> list = numbers(pages, pageCount());
    if (list.isEmpty() || list.size() >= pageCount())            // a PDF has at least one page
        return false;
    QVector<int> keep;
    for (int i = 0; i < pageCount(); ++i)
        if (!list.contains(i))
            keep.append(i);
    // takes the outline entries and links to them along
    return changePages("delete pages", [&] {
        pdf_rearrange_pages(m_ctx, m_pdf, int(keep.size()), keep.constData(), PDF_CLEAN_STRUCTURE_DROP);
        return true;
    });
}

bool PdfDocument::movePages(const QVariantList &pages, int before)
{
    const QList<int> list = numbers(pages, pageCount());
    QVector<int> order;
    for (int i = 0; i <= pageCount(); ++i) {
        if (i == qBound(0, before, pageCount()))
            order += QVector<int>(list.begin(), list.end());
        if (i < pageCount() && !list.contains(i))
            order.append(i);
    }
    bool same = true;
    for (int i = 0; i < order.size(); ++i)
        same = same && order[i] == i;
    return !same && !list.isEmpty() && changePages("move pages", [&] {
        // out of the tree, and in again where they belong: links and the outline keep pointing at them
        QVector<pdf_obj *> held;
        fz_try(m_ctx)
        {
            for (int p : list)
                held.append(pdf_keep_obj(m_ctx, pdf_lookup_page_obj(m_ctx, m_pdf, p)));
            for (int k = int(list.size()) - 1; k >= 0; --k)
                pdf_delete_page(m_ctx, m_pdf, list[k]);
            int at = 0;
            while (at < order.size() && !list.contains(order[at]))
                ++at;
            for (int k = 0; k < held.size(); ++k)
                pdf_insert_page(m_ctx, m_pdf, at + k, held[k]);
        }
        fz_always(m_ctx) for (pdf_obj *o : std::as_const(held)) pdf_drop_obj(m_ctx, o);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

bool PdfDocument::insertBlank(int before)
{
    const QSizeF size = m_sizes.value(qBound(0, before - 1, pageCount() - 1), QSizeF(595, 842));
    return changePages("insert page", [&] {
        fz_buffer *none = fz_new_buffer(m_ctx, 1);
        pdf_obj *res = nullptr, *page = nullptr;
        fz_var(res);
        fz_var(page);
        fz_try(m_ctx)
        {
            res = pdf_new_dict(m_ctx, m_pdf, 1);
            page = pdf_add_page(m_ctx, m_pdf, fz_make_rect(0, 0, size.width(), size.height()), 0, res, none);
            pdf_insert_page(m_ctx, m_pdf, qBound(0, before, pageCount()), page);
        }
        fz_always(m_ctx)
        {
            pdf_drop_obj(m_ctx, page);
            pdf_drop_obj(m_ctx, res);
            fz_drop_buffer(m_ctx, none);
        }
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
}

// a file as a PDF with its annotations and fields drawn into the pages (grafting a page leaves them
// behind); a picture, EPUB … is written into one first
pdf_document *PdfDocument::asPdf(const QString &file, const QString &password, QString *problem)
{
    // caller holds m_lock
    fz_document *src = nullptr;
    fz_document_writer *wri = nullptr;
    fz_buffer *buf = nullptr;
    fz_stream *stm = nullptr;
    pdf_document *out = nullptr;
    const QByteArray name = QFile::encodeName(file), pass = password.toUtf8();
    fz_var(src);
    fz_var(wri);
    fz_var(buf);
    fz_var(stm);
    fz_var(out);
    fz_try(m_ctx)
    {
        src = fz_open_document(m_ctx, name.constData());
        if (fz_needs_password(m_ctx, src) && !fz_authenticate_password(m_ctx, src, pass.constData())) {
            *problem = QStringLiteral("password");
        } else if (pdf_document *p = pdf_specifics(m_ctx, src)) {
            out = pdf_keep_document(m_ctx, p);
        } else {
            buf = fz_new_buffer(m_ctx, 1 << 16);
            wri = fz_new_pdf_writer_with_output(m_ctx, fz_new_output_with_buffer(m_ctx, buf), "compress");
            const int n = fz_count_pages(m_ctx, src);
            for (int i = 0; i < n; ++i) {
                fz_page *page = fz_load_page(m_ctx, src, i);
                fz_try(m_ctx)
                {
                    fz_device *dev = fz_begin_page(m_ctx, wri, fz_bound_page(m_ctx, page));
                    fz_run_page(m_ctx, page, dev, fz_identity, nullptr);
                    fz_end_page(m_ctx, wri);
                }
                fz_always(m_ctx) fz_drop_page(m_ctx, page);
                fz_catch(m_ctx) fz_rethrow(m_ctx);
            }
            fz_close_document_writer(m_ctx, wri);
            stm = fz_open_buffer(m_ctx, buf);
            out = pdf_open_document_with_stream(m_ctx, stm);
        }
        if (out)
            pdf_bake_document(m_ctx, out, 1, 1);
    }
    fz_always(m_ctx)
    {
        fz_drop_stream(m_ctx, stm);
        fz_drop_document_writer(m_ctx, wri);
        fz_drop_buffer(m_ctx, buf);
        fz_drop_document(m_ctx, src);
    }
    fz_catch(m_ctx)
    {
        *problem = QString::fromUtf8(fz_caught_message(m_ctx));
        pdf_drop_document(m_ctx, out);
        out = nullptr;
    }
    return out;
}

bool PdfDocument::insertFile(int before, const QString &pathOrUrl, const QString &password)
{
    if (!m_pdf)
        return false;
    const QString file = localPath(pathOrUrl);
    QString problem;
    pdf_document *src = nullptr;
    {
        QMutexLocker l(&m_lock);
        src = asPdf(file, password, &problem);
    }
    if (!src) {
        emit failed(problem == QLatin1String("password") ? QStringLiteral("%1 is protected by a password. Open it and save a copy without protection.").arg(QFileInfo(file).fileName())
                                                         : QStringLiteral("Could not read %1: %2").arg(QFileInfo(file).fileName(), problem));
        return false;
    }
    const int at = qBound(0, before, pageCount());
    const bool ok = changePages("insert pages", [&] {
        pdf_graft_map *map = pdf_new_graft_map(m_ctx, m_pdf);
        fz_try(m_ctx)
        {
            const int n = pdf_count_pages(m_ctx, src);
            for (int i = 0; i < n; ++i)
                pdf_graft_mapped_page(m_ctx, map, at + i, src, i);
        }
        fz_always(m_ctx) pdf_drop_graft_map(m_ctx, map);
        fz_catch(m_ctx) fz_rethrow(m_ctx);
        return true;
    });
    QMutexLocker l(&m_lock);
    pdf_drop_document(m_ctx, src);
    l.unlock();
    if (!ok)
        emit failed(QStringLiteral("Could not insert %1").arg(QFileInfo(file).fileName()));
    return ok;
}

bool PdfDocument::extractPages(const QVariantList &pages, const QString &pathOrUrl)
{
    const QList<int> list = numbers(pages, pageCount());
    const QString target = localPath(pathOrUrl);
    QTemporaryDir dir;
    const QString all = dir.filePath(QStringLiteral("all.pdf"));
    // taken from a copy, so this document's history doesn't notice
    if (list.isEmpty() || target == m_path || !dir.isValid() || !saveCopy(all)) {
        emit failed(QStringLiteral("Could not extract the pages"));
        return false;
    }
    QMutexLocker l(&m_lock);
    pdf_document *copy = nullptr;
    bool ok = false;
    QString why;
    fz_var(copy);
    fz_var(ok);
    const QVector<int> keep(list.begin(), list.end());
    const QByteArray from = QFile::encodeName(all), to = QFile::encodeName(target + QStringLiteral(".shade-tmp")), pass = m_password.toUtf8();
    fz_try(m_ctx)
    {
        copy = pdf_open_document(m_ctx, from.constData());
        if (pdf_needs_password(m_ctx, copy))
            pdf_authenticate_password(m_ctx, copy, pass.constData());
        pdf_rearrange_pages(m_ctx, copy, int(keep.size()), keep.constData(), PDF_CLEAN_STRUCTURE_DROP);
        pdf_write_options o = pdf_default_write_options;
        o.do_garbage = 3;
        o.do_compress = 1;
        pdf_save_document(m_ctx, copy, to.constData(), &o);
        ok = true;
    }
    fz_always(m_ctx) pdf_drop_document(m_ctx, copy);
    fz_catch(m_ctx) why = QString::fromUtf8(fz_caught_message(m_ctx));
    l.unlock();
    ok = ok && ::rename(to.constData(), QFile::encodeName(target).constData()) == 0;
    if (!ok) {
        QFile::remove(QFile::decodeName(to));
        emit failed(QStringLiteral("Could not extract the pages") + (why.isEmpty() ? QString() : QStringLiteral(": ") + why));
    }
    return ok;
}

bool PdfDocument::setProperties(const QVariantMap &values)
{
    if (!m_pdf)
        return false;
    static const QList<QPair<QString, const char *>> keys = {{QStringLiteral("title"), FZ_META_INFO_TITLE}, {QStringLiteral("author"), FZ_META_INFO_AUTHOR},
                                                             {QStringLiteral("subject"), FZ_META_INFO_SUBJECT}, {QStringLiteral("keywords"), FZ_META_INFO_KEYWORDS}};
    QMutexLocker l(&m_lock);
    const bool ok = operation("properties", [&] {
        bool any = false;
        for (const auto &k : keys) {
            if (!values.contains(k.first) || values.value(k.first).toString() == m_properties.value(k.first).toString())
                continue;
            fz_set_metadata(m_ctx, m_doc, k.second, values.value(k.first).toString().toUtf8().constData());
            any = true;
        }
        return any;
    });
    if (!ok)
        return false;
    readProperties();
    l.unlock();
    historyMoved();
    emit propertiesChanged();
    return true;
}

// --- text recognition --------------------------------------------------------------------

QStringList PdfDocument::recognitionLanguages() const
{
    QProcess p;
    p.start(QStringLiteral("tesseract"), {QStringLiteral("--list-langs")});
    if (!p.waitForFinished(4000) || p.exitCode() != 0)
        return {};
    QStringList l = QString::fromUtf8(p.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts).mid(1);
    l.removeAll(QStringLiteral("osd"));
    return l;
}

// Tesseract reads a picture of each page without text and writes a PDF page with the words where
// they are, invisible; that page is laid over the scan.
void PdfDocument::recognize(const QString &language)
{
    if (!m_pdf || m_recognizing)
        return;
    m_recognizing = true;
    m_recognized = 0;
    m_stopRecognizing = false;
    emit recognizingChanged();
    QPointer<PdfDocument> self(this);
    const int pages = pageCount(), epoch = m_epoch;
    const QString key = m_key;
    QThread *t = QThread::create([self, language, pages, epoch, key] {
        auto dir = std::make_shared<QTemporaryDir>();
        QList<int> done;
        QString problem;
        for (int i = 0; i < pages && problem.isEmpty(); ++i) {
            QPointer<PdfDocument> doc = PdfDocument::byKey(key);
            if (!doc || doc->m_stopRecognizing)
                break;
            bool has = false;
            {
                QMutexLocker l(&doc->m_lock);
                fz_stext_page *s = doc->m_doc && i < doc->m_sizes.size() ? doc->stext(i) : nullptr;
                for (fz_stext_block *b = s ? s->first_block : nullptr; b && !has; b = b->next)
                    has = b->type == FZ_STEXT_BLOCK_TEXT;
            }
            if (!has) {
                const QImage im = doc->render(i, 300 / 72.0);
                const QString png = dir->filePath(QStringLiteral("%1.png").arg(i)), out = dir->filePath(QString::number(i));
                im.save(png);
                QProcess p;
                p.start(QStringLiteral("tesseract"), {png, out, QStringLiteral("-l"), language, QStringLiteral("--dpi"), QStringLiteral("300"),
                                                      QStringLiteral("-c"), QStringLiteral("textonly_pdf=1"), QStringLiteral("pdf")});
                if (!p.waitForStarted()) {
                    problem = QStringLiteral("Tesseract is not installed. Install the packages tesseract and tesseract-data-eng.");
                    break;
                }
                while (!p.waitForFinished(200))
                    if (!self || self->m_stopRecognizing)
                        p.kill();
                QFile::remove(png);
                if (p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0)
                    done.append(i);
                else if (self && !self->m_stopRecognizing)
                    problem = QStringLiteral("Text recognition failed: ") + QString::fromUtf8(p.readAllStandardError()).trimmed().section(QLatin1Char('\n'), -1);
            }
            if (self)
                QMetaObject::invokeMethod(self, [self, i, pages] {
                    if (self) {
                        self->m_recognized = double(i + 1) / pages;
                        emit self->recognizingChanged();
                    }
                });
        }
        if (!self)
            return;
        QMetaObject::invokeMethod(self, [self, dir, done, problem, epoch, key] {
            if (!self)
                return;
            self->m_recognizing = false;
            emit self->recognizingChanged();
            // (another file was opened, or its pages were moved, meanwhile)
            if (self->m_stopRecognizing || self->m_key != key)
                return;
            if (self->m_epoch != epoch) {
                emit self->recognitionDone(0, QStringLiteral("The pages changed during text recognition. Start it again."));
                return;
            }
            int added = 0;
            if (!done.isEmpty())
                self->changePages("recognize text", [&] {
                    fz_context *ctx = self->m_ctx;
                    for (int i : done) {
                        pdf_document *src = nullptr;
                        pdf_page *page = nullptr;
                        pdf_obj *form = nullptr, *res = nullptr, *ref = nullptr, *list = nullptr;
                        fz_buffer *part = nullptr, *open = nullptr, *close = nullptr;
                        fz_var(src); fz_var(page); fz_var(form); fz_var(res); fz_var(ref); fz_var(list); fz_var(part); fz_var(open); fz_var(close);
                        fz_try(ctx)
                        {
                            src = pdf_open_document(ctx, QFile::encodeName(dir->filePath(QString::number(i) + QStringLiteral(".pdf"))).constData());
                            pdf_obj *from = pdf_lookup_page_obj(ctx, src, 0);
                            const fz_rect box = pdf_dict_get_inheritable_rect(ctx, from, PDF_NAME(MediaBox));
                            part = pdf_load_stream(ctx, pdf_dict_get(ctx, from, PDF_NAME(Contents)));
                            res = pdf_graft_object(ctx, self->m_pdf, pdf_dict_get_inheritable(ctx, from, PDF_NAME(Resources)));
                            form = pdf_new_xobject(ctx, self->m_pdf, box, fz_identity, res, part);

                            // from the recognized page (its corner bottom left) to this one's own space,
                            // which may be turned or cropped
                            page = pdf_load_page(ctx, self->m_pdf, i);
                            const fz_rect seen = pdf_bound_page(ctx, page, FZ_CROP_BOX);
                            fz_rect media;
                            fz_matrix ctm;
                            pdf_page_transform(ctx, page, &media, &ctm);
                            const float w = seen.x1 - seen.x0, h = seen.y1 - seen.y0;
                            const fz_matrix flat = fz_make_matrix(w / (box.x1 - box.x0), 0, 0, -h / (box.y1 - box.y0), seen.x0, seen.y0 + h);
                            const fz_matrix m = fz_concat(flat, fz_invert_matrix(ctm));

                            pdf_obj *obj = page->obj;
                            pdf_obj *own = pdf_dict_get_inheritable(ctx, obj, PDF_NAME(Resources));
                            // resources can be shared by pages: this page gets its own
                            res = (pdf_drop_obj(ctx, res), own ? pdf_copy_dict(ctx, own) : pdf_new_dict(ctx, self->m_pdf, 2));
                            pdf_obj *shared = pdf_dict_get(ctx, res, PDF_NAME(XObject));
                            pdf_obj *forms = shared ? pdf_copy_dict(ctx, shared) : pdf_new_dict(ctx, self->m_pdf, 2);
                            pdf_dict_puts(ctx, forms, "ShadeText", form);
                            pdf_dict_put_drop(ctx, res, PDF_NAME(XObject), forms);
                            pdf_dict_put(ctx, obj, PDF_NAME(Resources), res);

                            open = fz_new_buffer(ctx, 8);
                            fz_append_string(ctx, open, "q\n");
                            close = fz_new_buffer(ctx, 128);
                            fz_append_printf(ctx, close, "\nQ q %g %g %g %g %g %g cm /ShadeText Do Q\n", m.a, m.b, m.c, m.d, m.e, m.f);
                            pdf_obj *was = pdf_dict_get(ctx, obj, PDF_NAME(Contents));
                            list = pdf_new_array(ctx, self->m_pdf, 4);
                            pdf_array_push_drop(ctx, list, pdf_add_stream(ctx, self->m_pdf, open, nullptr, 0));
                            if (pdf_is_array(ctx, was))
                                for (int k = 0; k < pdf_array_len(ctx, was); ++k)
                                    pdf_array_push(ctx, list, pdf_array_get(ctx, was, k));
                            else if (was)
                                pdf_array_push(ctx, list, was);
                            pdf_array_push_drop(ctx, list, pdf_add_stream(ctx, self->m_pdf, close, nullptr, 0));
                            pdf_dict_put(ctx, obj, PDF_NAME(Contents), list);
                            ++added;
                        }
                        fz_always(ctx)
                        {
                            fz_drop_buffer(ctx, open);
                            fz_drop_buffer(ctx, close);
                            fz_drop_buffer(ctx, part);
                            pdf_drop_obj(ctx, list);
                            pdf_drop_obj(ctx, form);
                            pdf_drop_obj(ctx, res);
                            pdf_drop_page(ctx, page);
                            pdf_drop_document(ctx, src);
                        }
                        fz_catch(ctx) fz_rethrow(ctx);
                    }
                    return added > 0;
                });
            emit self->recognitionDone(added, problem);
        });
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start(QThread::LowPriority);
}
