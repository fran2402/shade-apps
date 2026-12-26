#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QImage>
#include <QMutex>
#include <QPointF>
#include <QRectF>
#include <QSet>
#include <QObject>
#include <QSizeF>
#include <QTimer>
#include <QVariantList>
#include <QVector>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <functional>

extern "C" {
#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
}

// One open document (PDF, and whatever else MuPDF reads: EPUB, XPS, CBZ…).
// All MuPDF calls on the shared context go through m_lock; rendering clones the context and
// draws a cached display list outside the lock, so pages render on worker threads in parallel.
// pdfdocument.cpp: opening, drawing, text, search, annotations, saving · pdfpages.cpp: whole pages
// (turn, move, delete, insert, extract, text recognition) · pdfforms.cpp: form fields.
// Every change to a PDF is one step of MuPDF's undo journal (change()).
class PdfDocument : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path NOTIFY loaded)
    Q_PROPERTY(QString fileName READ fileName NOTIFY loaded)
    Q_PROPERTY(QString title READ title NOTIFY loaded)
    Q_PROPERTY(QString error READ error NOTIFY loaded)
    Q_PROPERTY(QString key READ key NOTIFY loaded)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY pagesChanged)
    Q_PROPERTY(int epoch READ epoch NOTIFY pagesChanged)              // counts the changes to whole pages
    Q_PROPERTY(bool locked READ locked NOTIFY loaded)                 // wants a password: unlock()
    Q_PROPERTY(bool wrongPassword READ wrongPassword NOTIFY loaded)
    Q_PROPERTY(bool encrypted READ encrypted NOTIFY loaded)
    Q_PROPERTY(bool hasForm READ hasForm NOTIFY pagesChanged)
    Q_PROPERTY(QVariantMap properties READ properties NOTIFY propertiesChanged)
    Q_PROPERTY(bool recognizing READ recognizing NOTIFY recognizingChanged)      // text recognition, running
    Q_PROPERTY(double recognized READ recognized NOTIFY recognizingChanged)      // 0 … 1
    Q_PROPERTY(bool editable READ editable NOTIFY loaded)
    Q_PROPERTY(bool dirty READ dirty NOTIFY dirtyChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY dirtyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY dirtyChanged)
    Q_PROPERTY(QVariantList outline READ outline NOTIFY pagesChanged)
    Q_PROPERTY(QVariantList annotations READ annotations NOTIFY annotationsChanged)
    Q_PROPERTY(QVariantList hits READ hits NOTIFY hitsChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY hitsChanged)

public:
    explicit PdfDocument(QObject *parent = nullptr);
    ~PdfDocument() override;

    QString path() const { return m_path; }
    QString fileName() const;
    QString title() const { return m_title; }
    QString error() const { return m_error; }
    QString key() const { return m_key; }
    int pageCount() const { return m_sizes.size(); }
    int epoch() const { return m_epoch; }
    bool locked() const { return m_locked; }
    bool wrongPassword() const { return m_wrongPassword; }
    bool encrypted() const { return m_encrypted; }
    bool hasForm() const;
    QVariantMap properties() const { return m_properties; }
    bool recognizing() const { return m_recognizing; }
    double recognized() const { return m_recognized; }
    bool editable() const { return m_pdf != nullptr; }
    bool dirty() const { return m_dirty; }
    bool canUndo() const { return m_canUndo; }
    bool canRedo() const { return m_canRedo; }
    QVariantList outline() const { return m_outline; }
    QVariantList annotations() const;
    QVariantList hits() const { return m_hits; }
    bool searching() const { return m_searching; }

    Q_INVOKABLE bool open(const QString &pathOrUrl);
    Q_INVOKABLE bool unlock(const QString &password);
    Q_INVOKABLE QString pageLabel(int page) const;           // as printed on it: "iv", "12"
    Q_INVOKABLE int pageOfLabel(const QString &label) const; // -1: none
    Q_INVOKABLE double pageWidth(int page) const;
    Q_INVOKABLE double pageHeight(int page) const;
    Q_INVOKABLE int revision(int page) const;

    // hits: [{ page, x, y, w, h, rects: [{x,y,w,h}], text (the line it is in) }]
    Q_INVOKABLE void search(const QString &needle, bool matchCase = false, bool wholeWords = false);
    // a selection runs from (page, point) to (page, point), over any number of pages. mode: 0 characters,
    // 1 whole words, 2 the paragraph. → { from: { page, x, y }, to: { … }, pages: [{ page, rects }] }, empty: no text
    Q_INVOKABLE QVariantMap span(int pa, double ax, double ay, int pb, double bx, double by, int mode);
    Q_INVOKABLE QString spanText(const QVariantMap &span);
    Q_INVOKABLE QString pageText(int page);
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE bool copyArea(int page, double x, double y, double w, double h);    // as a picture
    Q_INVOKABLE QVariantMap linkAt(int page, double x, double y);

    // type: highlight · underline · strike
    Q_INVOKABLE bool addMarkup(const QString &type, const QVariantMap &span, const QColor &color);
    // type: ink (points: one stroke) · rectangle · ellipse · line · arrow (points: two corners or ends)
    Q_INVOKABLE bool addShape(int page, const QString &type, const QVariantList &points, const QColor &color, double width);
    Q_INVOKABLE bool addText(int page, double x, double y, double w, double h, const QString &text, const QColor &color, double size);
    // strokes: [[{x,y} …] …] in 0 … 1 of the rectangle; only a drawing of a signature, not a digital one
    Q_INVOKABLE bool addSignature(int page, double x, double y, double w, double h, const QVariantList &strokes, const QColor &color);
    Q_INVOKABLE bool addPicture(int page, double x, double y, double w, double h, const QString &file);
    Q_INVOKABLE QVariantMap annotationAt(int page, double x, double y, double reach) const;
    Q_INVOKABLE bool moveAnnotation(int page, int index, double dx, double dy);
    Q_INVOKABLE QString annotationsText() const;             // all of them, as Markdown
    Q_INVOKABLE bool addNote(int page, double x, double y, const QString &text, const QColor &color);
    Q_INVOKABLE bool editAnnotation(int page, int index, const QString &text, const QColor &color);
    Q_INVOKABLE bool removeAnnotation(int page, int index);
    Q_INVOKABLE bool undo();                 // annotation changes, one at a time
    Q_INVOKABLE bool redo();
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveCopy(const QString &path);   // as it is now, with what is not saved yet
    Q_INVOKABLE bool saveAs(const QString &path);     // and go on with that file

    // whole pages (pages: a list of numbers from 0)
    Q_INVOKABLE bool turnPages(const QVariantList &pages, int degrees);
    Q_INVOKABLE bool deletePages(const QVariantList &pages);
    Q_INVOKABLE bool movePages(const QVariantList &pages, int before);     // before this page (the count: to the end)
    Q_INVOKABLE bool insertBlank(int before);                              // as large as its neighbor
    Q_INVOKABLE bool insertFile(int before, const QString &file, const QString &password = {});   // any document or picture
    Q_INVOKABLE bool extractPages(const QVariantList &pages, const QString &file);
    Q_INVOKABLE bool setProperties(const QVariantMap &values);             // title, author, subject, keywords
    Q_INVOKABLE QStringList recognitionLanguages() const;
    Q_INVOKABLE void recognize(const QString &language);     // text for the pages that have none → recognitionDone
    Q_INVOKABLE void cancelRecognition() { m_stopRecognizing = true; }

    // form fields of a page: [{ page, index, type (text check radio combo list button signature), value, options,
    // multiple, lines, max, secret, readOnly, label, x, y, w, h }]
    Q_INVOKABLE QVariantList fields(int page) const;
    Q_INVOKABLE bool setField(int page, int index, const QVariant &value);   // text, a choice, a list of them; check, radio: any
    Q_INVOKABLE void close();                // nothing open: the tab is kept for the next file
    Q_INVOKABLE bool reload();               // the file again, as it is on disk now

    // thread-safe; called by the page image provider
    QImage render(int page, double scale);
    static PdfDocument *byKey(const QString &key);

signals:
    void loaded();
    void pagesChanged();
    void fieldsChanged(int page);
    void propertiesChanged();
    void recognizingChanged();
    void recognitionDone(int pages, const QString &problem);   // how many got text
    void failed(const QString &message);
    void dirtyChanged();
    void annotationsChanged();
    void hitsChanged();
    void pageChanged(int page);
    void changedOnDisk();                    // another program wrote the file (and finished)

private:
    void closeDoc();
    bool load(const QString &path, bool keepImages);
    void readAnnotations(int page);
    void readFields(int page);
    void readProperties();
    void readPages();                        // sizes, labels, outline, annotations, fields: all again
    QVector<int> pageIds() const;            // tells whether whole pages changed (undo)
    bool operation(const char *name, const std::function<bool()> &change);
    bool change(QMutexLocker<QMutex> &l, const char *name, const QList<int> &pages,
                const std::function<bool(pdf_page *, int)> &change);
    bool changeAnnots(QMutexLocker<QMutex> &l, int page, const char *name,
                      const std::function<bool(pdf_page *)> &change);
    bool changePages(const char *name, const std::function<bool()> &change);
    pdf_document *asPdf(const QString &file, const QString &password, QString *problem);
    bool writeFile(const QString &path, bool swap);
    int historyStep() const;
    void historyMoved();
    bool step(bool back);
    void touch(int page);
    fz_stext_page *stext(int page);
    fz_display_list *displayList(int page);

    fz_context *m_ctx = nullptr;
    fz_document *m_doc = nullptr;
    pdf_document *m_pdf = nullptr;
    mutable QMutex m_lock;

    QString m_path, m_title, m_error, m_key;
    QVector<QSizeF> m_sizes;
    QVector<int> m_rev;
    QHash<int, fz_display_list *> m_lists;
    QHash<int, fz_stext_page *> m_stext;
    QVector<QVariantList> m_annots;
    QVector<QVariantList> m_fields;
    QVector<QString> m_labels;
    QHash<int, QVariantList> m_links;        // of the pages the mouse went over
    QVariantList m_outline, m_hits;
    QVariantMap m_properties;
    QString m_password;
    bool m_locked = false, m_wrongPassword = false, m_encrypted = false;
    int m_epoch = 0;
    bool m_pagesTouched = false;             // whole pages changed: saved as a new file, without what was deleted
    bool m_recognizing = false;
    double m_recognized = 0;
    std::atomic<bool> m_stopRecognizing{false};
    bool m_dirty = false;
    bool m_canUndo = false;
    bool m_canRedo = false;
    int m_savedStep = 0;                     // history step written to the file (-1: none left)
    bool m_searching = false;
    std::atomic<int> m_searchGen{0};

    QString stamp() const;
    bool looksComplete() const;
    QFileSystemWatcher m_watch;
    QTimer m_settle;
    QString m_stamp;                         // the file as last opened or saved
    bool m_stale = false;                    // the file changed on disk since we read it
};
