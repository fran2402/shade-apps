#include "mpvitem.h"

#include <QDir>
#include <QJSValue>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QtQuick/qquickopenglutils.h>
#include <clocale>
#include <cmath>
#include <mpv/client.h>
#include <mpv/render_gl.h>

// ── QVariant ⇄ mpv_node
namespace {
QVariant fromNode(const mpv_node *n)
{
    switch (n->format) {
    case MPV_FORMAT_STRING: return QString::fromUtf8(n->u.string);
    case MPV_FORMAT_FLAG: return bool(n->u.flag);
    case MPV_FORMAT_INT64: return qlonglong(n->u.int64);
    case MPV_FORMAT_DOUBLE: return n->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList l;
        for (int i = 0; i < n->u.list->num; ++i)
            l << fromNode(&n->u.list->values[i]);
        return l;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap m;
        for (int i = 0; i < n->u.list->num; ++i)
            m.insert(QString::fromUtf8(n->u.list->keys[i]), fromNode(&n->u.list->values[i]));
        return m;
    }
    default: return {};
    }
}

// a node tree that owns its strings and lists for the length of one call
struct NodeBuilder {
    mpv_node node;
    explicit NodeBuilder(const QVariant &v) { set(&node, v); }
    ~NodeBuilder() { free(&node); }
    static void set(mpv_node *dst, const QVariant &in)
    {
        const QVariant v = in.metaType() == QMetaType::fromType<QJSValue>() ? in.value<QJSValue>().toVariant() : in;
        const int t = v.typeId();
        if (t == QMetaType::QString || t == QMetaType::QByteArray || t == QMetaType::QUrl) {
            dst->format = MPV_FORMAT_STRING;
            dst->u.string = qstrdup(v.toString().toUtf8().constData());
        } else if (t == QMetaType::Bool) {
            dst->format = MPV_FORMAT_FLAG;
            dst->u.flag = v.toBool();
        } else if (t == QMetaType::Int || t == QMetaType::LongLong || t == QMetaType::UInt || t == QMetaType::ULongLong) {
            dst->format = MPV_FORMAT_INT64;
            dst->u.int64 = v.toLongLong();
        } else if (t == QMetaType::Double || t == QMetaType::Float) {
            dst->format = MPV_FORMAT_DOUBLE;
            dst->u.double_ = v.toDouble();
        } else if (t == QMetaType::QVariantList || t == QMetaType::QStringList) {
            const QVariantList l = v.toList();
            auto *list = new mpv_node_list{};
            list->num = int(l.size());
            list->values = new mpv_node[l.size()];
            for (int i = 0; i < l.size(); ++i)
                set(&list->values[i], l[i]);
            dst->format = MPV_FORMAT_NODE_ARRAY;
            dst->u.list = list;
        } else if (t == QMetaType::QVariantMap) {
            const QVariantMap m = v.toMap();
            auto *list = new mpv_node_list{};
            list->num = int(m.size());
            list->values = new mpv_node[m.size()];
            list->keys = new char *[m.size()];
            int i = 0;
            for (auto it = m.cbegin(); it != m.cend(); ++it, ++i) {
                list->keys[i] = qstrdup(it.key().toUtf8().constData());
                set(&list->values[i], it.value());
            }
            dst->format = MPV_FORMAT_NODE_MAP;
            dst->u.list = list;
        } else {
            dst->format = MPV_FORMAT_NONE;
        }
    }
    static void free(mpv_node *n)
    {
        if (n->format == MPV_FORMAT_STRING) {
            delete[] n->u.string;
        } else if (n->format == MPV_FORMAT_NODE_ARRAY || n->format == MPV_FORMAT_NODE_MAP) {
            for (int i = 0; i < n->u.list->num; ++i) {
                free(&n->u.list->values[i]);
                if (n->u.list->keys)
                    delete[] n->u.list->keys[i];
            }
            delete[] n->u.list->values;
            delete[] n->u.list->keys;
            delete n->u.list;
        }
    }
};

void *procAddress(void *, const char *name)
{
    QOpenGLContext *c = QOpenGLContext::currentContext();
    return c ? reinterpret_cast<void *>(c->getProcAddress(QByteArray(name))) : nullptr;
}

class MpvRenderer : public QQuickFramebufferObject::Renderer
{
public:
    explicit MpvRenderer(MpvItem *item) : m_item(item) {}

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override
    {
        if (!m_item->m_gl) {
            mpv_opengl_init_params gl{procAddress, nullptr};
            mpv_render_param params[]{
                {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
                {MPV_RENDER_PARAM_INVALID, nullptr}};
            if (mpv_render_context_create(&m_item->m_gl, m_item->handle(), params) < 0)
                qWarning("shade-video: mpv couldn't start its OpenGL renderer");
            else {
                mpv_render_context_set_update_callback(m_item->m_gl, [](void *ctx) {
                    QMetaObject::invokeMethod(static_cast<MpvItem *>(ctx), "frameReady", Qt::QueuedConnection);
                }, m_item);
                QMetaObject::invokeMethod(m_item, "rendererReady", Qt::QueuedConnection);
            }
        }
        return QQuickFramebufferObject::Renderer::createFramebufferObject(size);
    }

    void render() override
    {
        if (!m_item->m_gl)
            return;
        QOpenGLFramebufferObject *fbo = framebufferObject();
        mpv_opengl_fbo mpfbo{int(fbo->handle()), fbo->width(), fbo->height(), 0};
        int flip = 0;
        mpv_render_param params[]{{MPV_RENDER_PARAM_OPENGL_FBO, &mpfbo},
                                  {MPV_RENDER_PARAM_FLIP_Y, &flip},
                                  {MPV_RENDER_PARAM_INVALID, nullptr}};
        mpv_render_context_render(m_item->m_gl, params);
        QQuickOpenGLUtils::resetOpenGLState();
    }

private:
    MpvItem *m_item;
};
}

// ── the item

MpvItem::MpvItem(QQuickItem *parent) : QQuickFramebufferObject(parent)
{
    std::setlocale(LC_NUMERIC, "C");   // libmpv refuses to start otherwise
    m_mpv = mpv_create();
    if (!m_mpv)
        qFatal("shade-video: mpv_create failed");

    const QString state = QDir::homePath() + QStringLiteral("/.local/state/shade-video/watch_later");
    QDir().mkpath(state);
    const QString shots = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + QStringLiteral("/Screenshots");

    auto opt = [this](const char *k, const QString &v) { mpv_set_option_string(m_mpv, k, v.toUtf8().constData()); };
    opt("vo", QStringLiteral("libmpv"));
    opt("hwdec", QStringLiteral("auto-safe"));
    opt("keep-open", QStringLiteral("yes"));                 // the app moves on to the next file itself
    opt("idle", QStringLiteral("yes"));
    opt("input-default-bindings", QStringLiteral("no"));
    opt("input-vo-keyboard", QStringLiteral("no"));
    opt("osc", QStringLiteral("no"));
    opt("osd-level", QStringLiteral("0"));
    opt("sub-auto", QStringLiteral("fuzzy"));                // movie.en.srt next to movie.mkv
    // subtitles are always in Arial: plain ones by sub-font, every ASS style by the override, and
    // no fonts a file brings along (embedded fonts would stand in for Arial)
    opt("sub-font", QStringLiteral("Arial"));
    opt("sub-ass-style-overrides", QStringLiteral("FontName=Arial"));
    opt("embeddedfonts", QStringLiteral("no"));
    opt("sub-bold", QStringLiteral("no"));
    opt("sub-border-size", QStringLiteral("2.5"));
    opt("sub-shadow-offset", QStringLiteral("0"));
    opt("sub-back-color", QStringLiteral("#99000000"));
    opt("sub-font-size", QStringLiteral("40"));
    opt("sub-margin-y", QStringLiteral("48"));
    opt("sub-use-margins", QStringLiteral("yes"));         // the margin counts from the window, not the picture
    opt("sub-ass-force-margins", QStringLiteral("yes"));
    opt("resume-playback", QStringLiteral("yes"));
    opt("save-position-on-quit", QStringLiteral("yes"));
    opt("watch-later-dir", state);
    opt("watch-later-options", QStringLiteral("start,sid,aid,secondary-sid,sub-delay,audio-delay,sub-visibility,ab-loop-a,ab-loop-b"));
    opt("screenshot-directory", shots);
    opt("screenshot-format", QStringLiteral("png"));
    opt("screenshot-template", QStringLiteral("%F-%wH.%wM.%wS"));
    opt("ytdl", QStringLiteral("yes"));                       // URLs, when yt-dlp is installed
    opt("volume-max", QStringLiteral("150"));
    opt("audio-client-name", QStringLiteral("shade-video"));
    opt("title", QStringLiteral("${media-title}"));
    mpv_request_log_messages(m_mpv, "error");

    if (mpv_initialize(m_mpv) < 0)
        qFatal("shade-video: mpv_initialize failed");

    for (const char *p : {"path", "media-title", "duration", "time-pos", "demuxer-cache-time", "pause", "idle-active",
                          "eof-reached", "volume", "mute", "speed", "chapter-list", "chapter", "track-list", "sid",
                          "aid", "sub-delay", "ab-loop-a", "ab-loop-b", "hwdec-current", "video-params/w",
                          "video-params/h", "video-codec"})
        mpv_observe_property(m_mpv, 0, p, MPV_FORMAT_NODE);

    mpv_set_wakeup_callback(m_mpv, [](void *ctx) {
        QMetaObject::invokeMethod(static_cast<MpvItem *>(ctx), "drain", Qt::QueuedConnection);
    }, this);
    connect(this, &MpvItem::frameReady, this, &QQuickItem::update);
}

MpvItem::~MpvItem()
{
    if (m_mpv && !m_idle)
        saveState();
    if (m_gl)
        mpv_render_context_free(m_gl);
    mpv_terminate_destroy(m_mpv);
}

QQuickFramebufferObject::Renderer *MpvItem::createRenderer() const
{
    window()->setPersistentGraphics(true);
    window()->setPersistentSceneGraph(true);
    return new MpvRenderer(const_cast<MpvItem *>(this));
}

void MpvItem::drain()
{
    while (m_mpv) {
        mpv_event *e = mpv_wait_event(m_mpv, 0);
        if (e->event_id == MPV_EVENT_NONE)
            break;
        switch (e->event_id) {
        case MPV_EVENT_PROPERTY_CHANGE: {
            auto *p = static_cast<mpv_event_property *>(e->data);
            observed(QString::fromUtf8(p->name), p->format == MPV_FORMAT_NODE ? fromNode(static_cast<mpv_node *>(p->data)) : QVariant());
            break;
        }
        case MPV_EVENT_FILE_LOADED:
            if (!m_error.isEmpty()) {
                m_error.clear();
                emit errorChanged();
            }
            emit fileLoaded();
            break;
        case MPV_EVENT_END_FILE: {
            auto *ef = static_cast<mpv_event_end_file *>(e->data);
            QString reason = QStringLiteral("other");
            if (ef->reason == MPV_END_FILE_REASON_EOF) reason = QStringLiteral("eof");
            else if (ef->reason == MPV_END_FILE_REASON_STOP) reason = QStringLiteral("stop");
            else if (ef->reason == MPV_END_FILE_REASON_QUIT) reason = QStringLiteral("quit");
            else if (ef->reason == MPV_END_FILE_REASON_ERROR) {
                reason = QStringLiteral("error");
                m_error = QString::fromUtf8(mpv_error_string(ef->error));
                emit errorChanged();
            }
            emit endOfFile(reason);
            break;
        }
        case MPV_EVENT_LOG_MESSAGE: {
            auto *m = static_cast<mpv_event_log_message *>(e->data);
            qWarning("mpv [%s] %s", m->prefix, QByteArray(m->text).trimmed().constData());
            break;
        }
        default:
            break;
        }
    }
}

void MpvItem::observed(const QString &name, const QVariant &v)
{
    auto num = [&v](double fb) { return v.isValid() ? v.toDouble() : fb; };
    if (name == QLatin1String("path")) { m_path = v.toString(); emit pathChanged(); }
    else if (name == QLatin1String("media-title")) { m_title = v.toString(); emit titleChanged(); }
    else if (name == QLatin1String("duration")) { m_duration = num(0); emit durationChanged(); }
    else if (name == QLatin1String("time-pos")) { m_position = num(0); emit positionChanged(); }
    else if (name == QLatin1String("demuxer-cache-time")) { m_cached = num(0); emit cachedChanged(); }
    else if (name == QLatin1String("pause")) { m_paused = v.toBool(); emit pausedChanged(); }
    else if (name == QLatin1String("idle-active")) { m_idle = v.toBool(); emit idleChanged(); }
    else if (name == QLatin1String("eof-reached")) { m_ended = v.toBool(); emit endedChanged(); }
    else if (name == QLatin1String("volume")) { m_volume = num(100); emit volumeChanged(); }
    else if (name == QLatin1String("mute")) { m_muted = v.toBool(); emit mutedChanged(); }
    else if (name == QLatin1String("speed")) { m_speed = num(1); emit speedChanged(); }
    else if (name == QLatin1String("chapter-list")) { m_chapters = v.toList(); emit chaptersChanged(); }
    else if (name == QLatin1String("chapter")) { m_chapter = v.isValid() ? v.toInt() : -1; emit chapterChanged(); }
    else if (name == QLatin1String("track-list")) { m_tracks = v.toList(); emit tracksChanged(); }
    else if (name == QLatin1String("sid")) { m_sid = v.isValid() ? v : QVariant(false); emit sidChanged(); }
    else if (name == QLatin1String("aid")) { m_aid = v.isValid() ? v : QVariant(false); emit aidChanged(); }
    else if (name == QLatin1String("sub-delay")) { m_subDelay = num(0); emit subDelayChanged(); }
    else if (name == QLatin1String("ab-loop-a")) { m_abA = v.typeId() == QMetaType::Double ? v.toDouble() : -1; emit abChanged(); }
    else if (name == QLatin1String("ab-loop-b")) { m_abB = v.typeId() == QMetaType::Double ? v.toDouble() : -1; emit abChanged(); }
    else if (name == QLatin1String("hwdec-current")) { m_hwdec = v.toString(); emit hwdecChanged(); }
    else if (name == QLatin1String("video-params/w")) { m_vw = v.toInt(); emit videoSizeChanged(); }
    else if (name == QLatin1String("video-params/h")) { m_vh = v.toInt(); emit videoSizeChanged(); }
    else if (name == QLatin1String("video-codec")) { m_codec = v.toString(); emit videoCodecChanged(); }
}

void MpvItem::load(const QString &pathOrUrl, bool append)
{
    const QVariantList cmd{QStringLiteral("loadfile"), pathOrUrl, append ? QStringLiteral("append") : QStringLiteral("replace")};
    if (!m_ready) {
        if (!append)
            m_waiting.clear();
        m_waiting << cmd;
        return;
    }
    if (!append && !m_idle)
        saveState();
    command(cmd);
    if (!append)
        setPaused(false);
}

void MpvItem::rendererReady()
{
    m_ready = true;
    const auto waiting = m_waiting;
    m_waiting.clear();
    for (const QVariantList &c : waiting)
        command(c);
}

void MpvItem::command(const QVariantList &args)
{
    NodeBuilder n(args);
    mpv_node result;
    if (mpv_command_node(m_mpv, &n.node, &result) >= 0)
        mpv_free_node_contents(&result);
}

QVariant MpvItem::get(const QString &name) const
{
    mpv_node n;
    if (mpv_get_property(m_mpv, name.toUtf8().constData(), MPV_FORMAT_NODE, &n) < 0)
        return {};
    const QVariant v = fromNode(&n);
    mpv_free_node_contents(&n);
    return v;
}

bool MpvItem::set(const QString &name, const QVariant &in)
{
    const QVariant value = in.metaType() == QMetaType::fromType<QJSValue>() ? in.value<QJSValue>().toVariant() : in;
    const int t = value.typeId();
    // single values as text: mpv converts to whatever the option is (a JS number is a double,
    // which an integer option refuses as a node)
    if (t == QMetaType::Double || t == QMetaType::Float || t == QMetaType::Int || t == QMetaType::LongLong
        || t == QMetaType::Bool || t == QMetaType::QString) {
        const QByteArray v = t == QMetaType::Bool ? QByteArray(value.toBool() ? "yes" : "no")
                           : (t == QMetaType::Double || t == QMetaType::Float) && value.toDouble() == std::floor(value.toDouble())
                               ? QByteArray::number(qlonglong(value.toDouble()))
                               : value.toString().toUtf8();
        return mpv_set_property_string(m_mpv, name.toUtf8().constData(), v.constData()) >= 0;
    }
    NodeBuilder n(value);
    return mpv_set_property(m_mpv, name.toUtf8().constData(), MPV_FORMAT_NODE, &n.node) >= 0;
}

void MpvItem::seek(double seconds, bool relative)
{
    command({QStringLiteral("seek"), seconds, relative ? QStringLiteral("relative+exact") : QStringLiteral("absolute+exact")});
}

void MpvItem::saveState()
{
    command({QStringLiteral("write-watch-later-config")});
}

void MpvItem::setPaused(bool p) { set(QStringLiteral("pause"), p); }
void MpvItem::setVolume(double v) { set(QStringLiteral("volume"), qBound(0.0, v, 150.0)); }
void MpvItem::setMuted(bool m) { set(QStringLiteral("mute"), m); }
void MpvItem::setSpeed(double s) { set(QStringLiteral("speed"), qBound(0.1, s, 4.0)); }
