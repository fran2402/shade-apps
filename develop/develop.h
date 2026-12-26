#pragma once

#include <QColor>
#include <QHash>
#include <QImage>
#include <QObject>
#include <QPointer>
#include <QQuickAsyncImageProvider>
#include <QPolygonF>
#include <QQuickItem>
#include <QQuickPaintedItem>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

struct ShadeEngine;

// One photo being developed. The engine works on its own thread and always draws the newest state;
// values, undo and the picture come back here. The edits are kept in ~/.local/share/shade-develop
// as they are made: the photo itself is never written to.
class Develop : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    // the photo's state, in parts, each told of only when it changes (a drag changes `values` and little else)
    Q_PROPERTY(QVariantMap values READ values NOTIFY valuesChanged)             // control id → number
    Q_PROPERTY(QVariantMap options READ options NOTIFY optionsChanged)          // what isn't a slider: profile, bw, upright …
    Q_PROPERTY(QVariantMap crop READ crop NOTIFY cropChanged)                   // rect, angle, locked, aspect
    Q_PROPERTY(QVariantMap curves READ curves NOTIFY curvesChanged)             // master, red, green, blue: [[x, y] …]
    Q_PROPERTY(QVariantList pointColors READ pointColors NOTIFY pointColorsChanged)
    Q_PROPERTY(QVariantList masks READ masks NOTIFY masksChanged)               // places on the picture, 0 … 1
    Q_PROPERTY(int mask READ mask NOTIFY masksChanged)                          // the chosen one's id, or -1
    Q_PROPERTY(QVariantList spots READ spots NOTIFY spotsChanged)
    Q_PROPERTY(int spot READ spot NOTIFY spotsChanged)                          // the chosen one's index, or -1
    Q_PROPERTY(QVariantList redEyes READ redEyes NOTIFY spotsChanged)
    Q_PROPERTY(QStringList history READ history NOTIFY historyChanged)
    Q_PROPERTY(QStringList changes READ changes NOTIFY historyChanged)          // what each step set, "+14"; "" when it was more
    Q_PROPERTY(int step READ step NOTIFY historyChanged)
    Q_PROPERTY(QVariantList versions READ versions NOTIFY historyChanged)
    Q_PROPERTY(QVariantMap info READ info NOTIFY infoChanged)                   // camera, lens, aperture …
    Q_PROPERTY(QVariantMap rest READ rest NOTIFY infoChanged)                   // where a control rests, if not where lists.controls says
    Q_PROPERTY(QVariantMap lists READ lists NOTIFY listsChanged)                // presets, profiles, curves, controls
    Q_PROPERTY(double perLong READ perLong NOTIFY cropChanged)                  // the photo's long edge in picture widths
    Q_PROPERTY(bool raw READ raw NOTIFY infoChanged)                    // white balance in kelvin
    Q_PROPERTY(bool edited READ edited NOTIFY stateChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY stateChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY stateChanged)
    Q_PROPERTY(double shotTemp READ shotTemp NOTIFY infoChanged)        // the white balance as shot
    Q_PROPERTY(double shotTint READ shotTint NOTIFY infoChanged)
    Q_PROPERTY(int sourceWidth READ sourceWidth NOTIFY infoChanged)
    Q_PROPERTY(int sourceHeight READ sourceHeight NOTIFY infoChanged)
    // how it is shown, none of it an edit (engine/src/core.rs, Ask::Look)
    Q_PROPERTY(QVariantMap look READ look WRITE setLook NOTIFY lookChanged)
    Q_PROPERTY(QSize trackSize MEMBER m_trackSize)                      // of a slider's strip, in pixels
    Q_PROPERTY(bool copied READ copied NOTIFY copiedChanged)            // settings to paste
    Q_PROPERTY(int saved READ saved NOTIFY savingChanged)               // of a batch: how many are done …
    Q_PROPERTY(int toSave READ toSave NOTIFY savingChanged)             // … and how many there are
    Q_PROPERTY(bool before READ before WRITE setBefore NOTIFY beforeChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool saving READ saving NOTIFY savingChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(double drawMs READ drawMs NOTIFY pictureChanged)         // how long the last picture took

public:
    explicit Develop(QObject *parent = nullptr);
    ~Develop() override;

    QString source() const { return m_source; }
    void setSource(const QString &path);
    QVariantMap values() const { return map("values"); }
    QVariantMap options() const { return map("options"); }
    QVariantMap crop() const { return map("crop"); }
    QVariantMap curves() const { return map("curves"); }
    QVariantMap info() const { return map("info"); }
    QVariantMap rest() const { return map("rest"); }
    QVariantMap lists() const { return m_lists; }
    QVariantList pointColors() const { return list("pointColors"); }
    QVariantList masks() const { return list("masks"); }
    QVariantList spots() const { return list("spots"); }
    QVariantList redEyes() const { return list("redEyes"); }
    QVariantList versions() const { return list("versions"); }
    QStringList history() const { return m_state.value(QStringLiteral("history")).toStringList(); }
    QStringList changes() const { return m_state.value(QStringLiteral("changes")).toStringList(); }
    int mask() const { return index("mask"); }
    int spot() const { return index("spot"); }
    int step() const { return index("step"); }
    double perLong() const { return m_state.value(QStringLiteral("perLong"), 1.0).toDouble(); }
    QVariantMap look() const { return m_look; }
    void setLook(const QVariantMap &look);
    bool copied() const { return m_copied; }
    int saved() const { return m_saved; }
    int toSave() const { return m_toSave; }
    bool raw() const { return flag("raw"); }
    bool edited() const { return flag("edited"); }
    bool canUndo() const { return flag("canUndo"); }
    bool canRedo() const { return flag("canRedo"); }
    double shotTemp() const { return m_state.value(QStringLiteral("shotTemp")).toDouble(); }
    double shotTint() const { return m_state.value(QStringLiteral("shotTint")).toDouble(); }
    int sourceWidth() const { return m_state.value(QStringLiteral("width")).toInt(); }
    int sourceHeight() const { return m_state.value(QStringLiteral("height")).toInt(); }
    bool before() const { return m_before; }
    void setBefore(bool on);
    bool loading() const { return m_loading; }
    bool saving() const { return m_saving; }
    QString error() const { return m_error; }
    double drawMs() const { return m_ms; }

    const QImage &picture() const { return m_picture; }         // the whole photo
    const QImage &comparison() const { return m_comparison; }   // before the edits, when look asks to compare
    const QImage &part() const { return m_part; }               // zoomed in: the part on screen, sharp
    QRectF partAt() const { return m_partAt; }
    const QList<QList<quint32>> &histogram() const { return m_hist; }

    // a drag: begin("Exposure"), set() as often as it moves, end(). One undo step.
    // (with Alt held, what the control clips or touches is shown instead of the photo)
    // around a brush stroke, `r` to each side of its points: one clean line, without the overlaps of a wide pen
    Q_INVOKABLE static QList<QPolygonF> outline(const QList<QPointF> &points, double r);
    Q_INVOKABLE void begin(const QString &label, const QString &control = {});
    Q_INVOKABLE void set(const QString &control, double value);
    Q_INVOKABLE void end();
    // any engine command, with its parameters
    Q_INVOKABLE void run(const QString &command, const QVariantMap &params = {});
    Q_INVOKABLE void undo() { run(QStringLiteral("edit.undo")); }
    Q_INVOKABLE void redo() { run(QStringLiteral("edit.redo")); }
    Q_INVOKABLE void copySettings();
    Q_INVOKABLE void pasteSettings(const QStringList &groups = {});     // none given: all but crop, masks and spots
    // each photo, with its edits, as the file beside it in `to`; a file that exists is never written over
    Q_INVOKABLE void save(const QStringList &photos, const QStringList &to, const QVariantMap &params);
    Q_INVOKABLE void stopSaving() { ask("stopExport"); }
    // small pictures of what presets would make of the photo, drawn when there is time; glimpsed() tells of each.
    // image://developpreset/<id>?<stamp>, the stamp from glimpseOf (0: none yet)
    Q_INVOKABLE void glimpses(const QStringList &presets, double amount, int edge);
    Q_INVOKABLE int glimpseOf(const QString &preset) const { return m_glimpsed.value(preset); }
    // the same for sliders, as `track:<control>`: a strip of the photo as each value along it would leave it.
    // Those wanted (a slider on screen says so, and when it goes) are kept up to date.
    Q_INVOKABLE void wantTrack(const QString &control, bool want);
    Q_INVOKABLE void view(int w, int h, const QRectF &part = {});    // part: what of it is on screen, 0 … 1

signals:
    void sourceChanged();
    void stateChanged();
    void valuesChanged();
    void optionsChanged();
    void cropChanged();
    void curvesChanged();
    void pointColorsChanged();
    void masksChanged();
    void spotsChanged();
    void historyChanged();
    void infoChanged();
    void listsChanged();
    void lookChanged();
    void copiedChanged();
    void pictureChanged();
    void partChanged();
    void beforeChanged();
    void loadingChanged();
    void savingChanged();
    void errorChanged();
    void glimpsed(const QString &preset, int stamp);
    void failed(const QString &message);
    void savedOne(const QString &path, bool ok, const QString &error);
    void savingDone(int ok, int failed);

private:
    static void hear(void *self, int kind, const char *json, const unsigned char *pixels, int w, int h);
    void took(int kind, const QByteArray &json, const QImage &image);
    void finish();
    void ask(const char *what, const QString &a = {}, const QByteArray &b = {}, double x = 0, double y = 0);
    void setState(const QVariantMap &state);
    void showLook();
    bool flag(const char *key) const { return m_state.value(QLatin1String(key)).toBool(); }
    QVariantMap map(const char *key) const { return m_state.value(QLatin1String(key)).toMap(); }
    QVariantList list(const char *key) const { return m_state.value(QLatin1String(key)).toList(); }
    int index(const char *key) const
    {
        const QVariant v = m_state.value(QLatin1String(key));
        return v.isNull() ? -1 : v.toInt();
    }

    ShadeEngine *m_engine = nullptr;
    QString m_source, m_error;
    QVariantMap m_state, m_lists, m_look;
    QString m_altOverlay;               // while a control is dragged with Alt
    int m_saved = 0, m_toSave = 0, m_notSaved = 0;
    bool m_copied = false;
    QImage m_picture, m_part, m_comparison;
    QRectF m_partAt;
    QTimer m_ending;
    QString m_label;
    QList<QList<quint32>> m_hist;       // r, g, b, luma
    QHash<QString, int> m_glimpsed;
    QStringList m_tracks;               // as often as they are wanted
    QTimer m_trackSoon;
    QSize m_trackSize{150, 18};
    int m_stamp = 0;
    double m_ms = 0;
    bool m_before = false, m_loading = false, m_saving = false;
};

// The developed photo as a scene-graph texture, filling the item (give it the photo's shape).
class PhotoItem : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Develop *develop READ develop WRITE setDevelop NOTIFY developChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(double aspect READ aspect NOTIFY readyChanged)           // of what is shown
    Q_PROPERTY(bool small MEMBER m_small NOTIFY developChanged)            // shown much smaller than it is drawn
    Q_PROPERTY(double split MEMBER m_split NOTIFY splitChanged)         // left of here (0 … 1) it is as before the edits

public:
    explicit PhotoItem(QQuickItem *parent = nullptr);
    Develop *develop() const { return m_develop; }
    void setDevelop(Develop *d);
    bool ready() const { return m_develop && !m_develop->picture().isNull(); }
    double aspect() const;

signals:
    void developChanged();
    void readyChanged();
    void splitChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;

private:
    QPointer<Develop> m_develop;
    double m_split = 0;
    bool m_small = false;
    bool m_fresh = false, m_freshPart = false, m_freshComparison = false;
    QSize m_size;                   // of the last picture
};

// The picture's tones: red, green and blue laid over each other, the brightness behind them.
class Histogram : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Develop *develop READ develop WRITE setDevelop NOTIFY developChanged)
    Q_PROPERTY(QColor red MEMBER m_red NOTIFY lookChanged)
    Q_PROPERTY(QColor green MEMBER m_green NOTIFY lookChanged)
    Q_PROPERTY(QColor blue MEMBER m_blue NOTIFY lookChanged)
    Q_PROPERTY(QColor luma MEMBER m_luma NOTIFY lookChanged)

public:
    explicit Histogram(QQuickItem *parent = nullptr);
    Develop *develop() const { return m_develop; }
    void setDevelop(Develop *d);
    void paint(QPainter *p) override;

signals:
    void developChanged();
    void lookChanged();

private:
    QPointer<Develop> m_develop;
    QColor m_red, m_green, m_blue, m_luma;
};

// What is marked on a photo: { rating: 0 … 5, flag: 1 picked, -1 rejected }, and whether it has edits. Kept in the
// app's own folder, like the edits: nothing is written beside or into the photo.
class Marks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)       // read it in a binding that calls of()

public:
    int revision() const { return m_revision; }
    Q_INVOKABLE QVariantMap of(const QString &path);
    Q_INVOKABLE void set(const QString &path, const QString &key, int value);
    Q_INVOKABLE void editsChanged(const QString &path);         // look again whether it has any

signals:
    void changed();
    void failed(const QString &message);

private:
    QHash<QString, QVariantMap> m_known;
    int m_revision = 0;
};

// image://developthumb/<path>?<anything>: small pictures of any file the engine opens, raws too
// The presets' small pictures, as they come from the engine.
class Glimpses : public QQuickImageProvider
{
public:
    Glimpses() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;
};

class Thumbs : public QQuickAsyncImageProvider
{
public:
    Thumbs();
    ~Thumbs() override;
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requested) override;

private:
    QThreadPool m_pool;
};
