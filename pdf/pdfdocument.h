#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QImage>
#include <QMutex>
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
class PdfDocument : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path NOTIFY loaded)
    Q_PROPERTY(QString fileName READ fileName NOTIFY loaded)
    Q_PROPERTY(QString title READ title NOTIFY loaded)
    Q_PROPERTY(QString error READ error NOTIFY loaded)
    Q_PROPERTY(QString key READ key NOTIFY loaded)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY loaded)
    Q_PROPERTY(bool editable READ editable NOTIFY loaded)
    Q_PROPERTY(bool dirty READ dirty NOTIFY dirtyChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY dirtyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY dirtyChanged)
    Q_PROPERTY(QVariantList outline READ outline NOTIFY loaded)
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
    bool editable() const { return m_pdf != nullptr; }
    bool dirty() const { return m_dirty; }
    bool canUndo() const { return m_canUndo; }
    bool canRedo() const { return m_canRedo; }
    QVariantList outline() const { return m_outline; }
    QVariantList annotations() const;
    QVariantList hits() const { return m_hits; }
    bool searching() const { return m_searching; }

    Q_INVOKABLE bool open(const QString &pathOrUrl);
    Q_INVOKABLE double pageWidth(int page) const;
    Q_INVOKABLE double pageHeight(int page) const;
    Q_INVOKABLE int revision(int page) const;

    Q_INVOKABLE void search(const QString &needle);
    Q_INVOKABLE QVariantList selection(int page, double ax, double ay, double bx, double by);
    Q_INVOKABLE QString selectionText(int page, double ax, double ay, double bx, double by);
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE QVariantMap linkAt(int page, double x, double y);

    Q_INVOKABLE bool addHighlight(int page, double ax, double ay, double bx, double by, const QColor &color);
    Q_INVOKABLE bool addNote(int page, double x, double y, const QString &text, const QColor &color);
    Q_INVOKABLE bool editAnnotation(int page, int index, const QString &text, const QColor &color);
    Q_INVOKABLE bool removeAnnotation(int page, int index);
    Q_INVOKABLE bool undo();                 // annotation changes, one at a time
    Q_INVOKABLE bool redo();
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool reload();               // the file again, as it is on disk now

    // thread-safe; called by the page image provider
    QImage render(int page, double scale);
    static PdfDocument *byKey(const QString &key);

signals:
    void loaded();
    void dirtyChanged();
    void annotationsChanged();
    void hitsChanged();
    void pageChanged(int page);
    void changedOnDisk();                    // another program wrote the file (and finished)

private:
    void closeDoc();
    bool load(const QString &path, bool keepImages);
    void readAnnotations(int page);
    bool changeAnnots(QMutexLocker<QMutex> &l, int page, const char *name,
                      const std::function<bool(pdf_page *)> &change);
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
    QVariantList m_outline, m_hits;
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
