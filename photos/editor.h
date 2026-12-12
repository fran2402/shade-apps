#pragma once

#include <QFutureWatcher>
#include <QImage>
#include <QObject>
#include <QQuickImageProvider>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The edits, as numbers: everything a photo can carry. -100 … +100 for the adjustments.
struct Edit {
    double exposure = 0, contrast = 0, highlights = 0, shadows = 0, saturation = 0, warmth = 0, vignette = 0;
    QString look = QStringLiteral("none");     // none · film · mono · cool · fade · vivid
    int rotate = 0;                            // 0, 90, 180, 270, clockwise
    bool flip = false;                         // left ⇄ right, after rotating
    QRectF crop{0, 0, 1, 1};                   // of the rotated picture, 0 … 1
    static Edit from(const QVariantMap &m);
    QVariantMap toMap() const;
    bool isNeutral() const;
};

// Turns a photo and its edits into pictures: a screen-sized preview while you work (on a worker
// thread, the newest edit wins), small ones for the looks, the full-size one when saving.
class Editor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QVariantMap edit READ edit WRITE setEdit NOTIFY editChanged)
    Q_PROPERTY(QString preview READ preview NOTIFY previewChanged)     // an image:// url
    Q_PROPERTY(int generation READ generation NOTIFY previewChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool saving READ saving NOTIFY savingChanged)
    Q_PROPERTY(bool edited READ edited NOTIFY editChanged)
    Q_PROPERTY(int sourceWidth READ sourceWidth NOTIFY sizeChanged)     // as shown (EXIF turn applied)
    Q_PROPERTY(int sourceHeight READ sourceHeight NOTIFY sizeChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    explicit Editor(QObject *parent = nullptr);

    QString source() const { return m_source; }
    void setSource(const QString &path);
    QVariantMap edit() const { return m_edit.toMap(); }
    void setEdit(const QVariantMap &m);
    QString preview() const;
    int generation() const { return m_gen; }
    bool loading() const { return m_loading; }
    bool saving() const { return m_saving; }
    bool edited() const { return !m_edit.isNeutral(); }
    int sourceWidth() const { return m_w; }
    int sourceHeight() const { return m_h; }
    QString error() const { return m_error; }

    // the looks, each drawn small with the current adjustments
    Q_INVOKABLE QString lookPreview(const QString &look) const;
    // levels from the histogram: exposure, contrast, shadows, highlights
    Q_INVOKABLE QVariantMap suggest() const;
    // full size, edits applied; jpeg quality 92. A backup of the original is kept first when
    // `path` is the photo itself (~/.local/share/shade-photos/originals). saved(path, ok, error)
    Q_INVOKABLE void save(const QString &path);
    Q_INVOKABLE QString backupOf(const QString &path) const;   // "" when there is none
    Q_INVOKABLE bool restore(const QString &path);              // the backup back in place
    Q_INVOKABLE static bool copyImage(const QString &path);
    Q_INVOKABLE static QVariantMap imageSize(const QString &path);

    static QImage render(const QImage &src, const Edit &e, bool applyCrop);

signals:
    void sourceChanged();
    void editChanged();
    void previewChanged();
    void loadingChanged();
    void savingChanged();
    void sizeChanged();
    void errorChanged();
    void saved(const QString &path, bool ok, const QString &error);

private:
    void schedule();
    void publish(const QImage &img, int gen);
    QString m_source, m_error;
    Edit m_edit;
    QImage m_small, m_tiny;          // ≤ 1800 px and ≤ 220 px, turned upright
    int m_w = 0, m_h = 0, m_gen = 0;
    bool m_loading = false, m_saving = false, m_rendering = false, m_dirty = false;
    QFutureWatcher<QImage> m_watch;
};

// image://shadeedit/<id>: what the editors have published
class EditImages : public QQuickImageProvider
{
public:
    EditImages() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;
    static void put(const QString &id, const QImage &img);
};
