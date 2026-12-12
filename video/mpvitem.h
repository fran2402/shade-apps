#pragma once

#include <QQuickFramebufferObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

struct mpv_handle;
struct mpv_render_context;

// libmpv drawn into the Qt Quick scene (OpenGL). The properties QML binds to are observed from
// mpv and arrive on the GUI thread; anything else goes through get / set / command.
class MpvItem : public QQuickFramebufferObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double cached READ cached NOTIFY cachedChanged)           // seconds buffered ahead
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    Q_PROPERTY(bool idle READ idle NOTIFY idleChanged)                  // nothing loaded
    Q_PROPERTY(bool ended READ ended NOTIFY endedChanged)               // eof-reached (keep-open)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)   // [{title, time}]
    Q_PROPERTY(int chapter READ chapter NOTIFY chapterChanged)
    Q_PROPERTY(QVariantList tracks READ tracks NOTIFY tracksChanged)         // mpv's track-list
    Q_PROPERTY(QVariant sid READ sid NOTIFY sidChanged)                      // int or false
    Q_PROPERTY(QVariant aid READ aid NOTIFY aidChanged)
    Q_PROPERTY(double subDelay READ subDelay NOTIFY subDelayChanged)
    Q_PROPERTY(double abA READ abA NOTIFY abChanged)                         // -1: not set
    Q_PROPERTY(double abB READ abB NOTIFY abChanged)
    Q_PROPERTY(QString hwdec READ hwdec NOTIFY hwdecChanged)
    Q_PROPERTY(int videoWidth READ videoWidth NOTIFY videoSizeChanged)
    Q_PROPERTY(int videoHeight READ videoHeight NOTIFY videoSizeChanged)
    Q_PROPERTY(QString videoCodec READ videoCodec NOTIFY videoCodecChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    explicit MpvItem(QQuickItem *parent = nullptr);
    ~MpvItem() override;
    Renderer *createRenderer() const override;

    Q_INVOKABLE void load(const QString &pathOrUrl, bool append = false);
    Q_INVOKABLE void command(const QVariantList &args);
    Q_INVOKABLE QVariant get(const QString &name) const;
    Q_INVOKABLE bool set(const QString &name, const QVariant &value);
    Q_INVOKABLE void seek(double seconds, bool relative = false);
    Q_INVOKABLE void saveState();        // write-watch-later-config: position, tracks, delays

    QString path() const { return m_path; }
    QString title() const { return m_title; }
    double duration() const { return m_duration; }
    double position() const { return m_position; }
    double cached() const { return m_cached; }
    bool paused() const { return m_paused; }
    void setPaused(bool p);
    bool idle() const { return m_idle; }
    bool ended() const { return m_ended; }
    double volume() const { return m_volume; }
    void setVolume(double v);
    bool muted() const { return m_muted; }
    void setMuted(bool m);
    double speed() const { return m_speed; }
    void setSpeed(double s);
    QVariantList chapters() const { return m_chapters; }
    int chapter() const { return m_chapter; }
    QVariantList tracks() const { return m_tracks; }
    QVariant sid() const { return m_sid; }
    QVariant aid() const { return m_aid; }
    double subDelay() const { return m_subDelay; }
    double abA() const { return m_abA; }
    double abB() const { return m_abB; }
    QString hwdec() const { return m_hwdec; }
    int videoWidth() const { return m_vw; }
    int videoHeight() const { return m_vh; }
    QString videoCodec() const { return m_codec; }
    QString error() const { return m_error; }

    // used by the renderer
    mpv_handle *handle() const { return m_mpv; }
    mpv_render_context *m_gl = nullptr;

signals:
    void pathChanged();
    void titleChanged();
    void durationChanged();
    void positionChanged();
    void cachedChanged();
    void pausedChanged();
    void idleChanged();
    void endedChanged();
    void volumeChanged();
    void mutedChanged();
    void speedChanged();
    void chaptersChanged();
    void chapterChanged();
    void tracksChanged();
    void sidChanged();
    void aidChanged();
    void subDelayChanged();
    void abChanged();
    void hwdecChanged();
    void videoSizeChanged();
    void videoCodecChanged();
    void errorChanged();
    void fileLoaded();
    void endOfFile(const QString &reason);   // eof, error, stop, quit
    void frameReady();                       // from mpv's render thread → GUI: repaint

private slots:
    void drain();
    void rendererReady();     // the GL context exists: files asked for before it can load now

private:
    void observed(const QString &name, const QVariant &value);

    mpv_handle *m_mpv = nullptr;
    QString m_path, m_title, m_hwdec, m_codec, m_error;
    double m_duration = 0, m_position = 0, m_cached = 0, m_volume = 100, m_speed = 1, m_subDelay = 0;
    double m_abA = -1, m_abB = -1;
    bool m_paused = false, m_idle = true, m_ended = false, m_muted = false;
    int m_chapter = -1, m_vw = 0, m_vh = 0;
    QVariantList m_chapters, m_tracks;
    QVariant m_sid = false, m_aid = false;
    QList<QVariantList> m_waiting;   // loadfile commands that came before the renderer
    bool m_ready = false;
};
