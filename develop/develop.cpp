#include "develop.h"
#include "engine/engine.h"

#include <QPainterPath>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QPainterPath>
#include <QMutex>
#include <QQuickWindow>
#include <QRunnable>
#include <QSGImageNode>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <utility>

// ── the photo

Develop::Develop(QObject *parent) : QObject(parent), m_engine(sd_new(&Develop::hear, this))
{
    // a drag's end waits a moment: the click that starts a double click is no step of its own
    m_ending.setSingleShot(true);
    m_ending.setInterval(350);
    m_trackSoon.setSingleShot(true);
    m_trackSoon.setInterval(250);
    connect(&m_trackSoon, &QTimer::timeout, this, [this] {
        QStringList all = m_tracks;
        all.removeDuplicates();
        ask("tracks", {}, QJsonDocument(QJsonArray::fromStringList(all)).toJson(QJsonDocument::Compact), m_trackSize.width(), m_trackSize.height());
    });
    connect(this, &Develop::stateChanged, &m_trackSoon, qOverload<>(&QTimer::start));
    connect(&m_ending, &QTimer::timeout, this, [this] { ask("end"); });
}

void Develop::finish()
{
    if (m_ending.isActive()) {
        m_ending.stop();
        ask("end");
    }
}

Develop::~Develop()
{
    finish();
    sd_free(m_engine);      // waits for the worker: it never calls hear() again
}

void Develop::ask(const char *what, const QString &a, const QByteArray &b, double x, double y)
{
    sd_ask(m_engine, what, a.toUtf8().constData(), b.constData(), x, y);
}

// one file per photo and kind, named by the photo's path
static QString fileOf(const char *kind, const QString &path)
{
    const QByteArray id = QCryptographicHash::hash(QFileInfo(path).absoluteFilePath().toUtf8(), QCryptographicHash::Sha1).toHex();
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/shade-develop/")
           + QLatin1String(kind) + QLatin1Char('/') + QString::fromLatin1(id) + QStringLiteral(".json");
}
static QString editsOf(const QString &path) { return fileOf("edits", path); }

static QByteArray compact(const QVariantMap &m) { return QJsonDocument(QJsonObject::fromVariantMap(m)).toJson(QJsonDocument::Compact); }

void Develop::setSource(const QString &path)
{
    if (path == m_source)
        return;
    finish();
    m_source = path;
    m_part = {};
    m_comparison = {};
    m_before = false;
    m_altOverlay.clear();
    if (!m_error.isEmpty()) {
        m_error.clear();
        emit errorChanged();
    }
    m_loading = !path.isEmpty();
    setState({});
    emit sourceChanged();
    emit beforeChanged();
    emit loadingChanged();
    if (!path.isEmpty()) {
        ask("open", path, editsOf(path).toUtf8());
        showLook();
    }
}

// what changed is told, and only that
void Develop::setState(const QVariantMap &state)
{
    const QVariantMap was = std::exchange(m_state, state);
    auto differs = [&](std::initializer_list<const char *> keys) {
        for (const char *k : keys)
            if (was.value(QLatin1String(k)) != state.value(QLatin1String(k)))
                return true;
        return false;
    };
    if (differs({"raw", "shotTemp", "shotTint", "width", "height", "info", "rest"}))
        emit infoChanged();
    if (differs({"options"}))
        emit optionsChanged();
    if (differs({"crop", "perLong"}))
        emit cropChanged();
    if (differs({"curves"}))
        emit curvesChanged();
    if (differs({"pointColors"}))
        emit pointColorsChanged();
    if (differs({"values"}))
        emit valuesChanged();
    if (differs({"masks", "mask"}))
        emit masksChanged();
    if (differs({"spots", "spot", "redEyes"}))
        emit spotsChanged();
    if (differs({"history", "changes", "step", "versions"}))
        emit historyChanged();
    emit stateChanged();
}

void Develop::setLook(const QVariantMap &look)
{
    if (look == m_look)
        return;
    m_look = look;
    if (!look.value(QStringLiteral("compare")).toBool() && !m_comparison.isNull()) {
        m_comparison = {};
        emit pictureChanged();
    }
    emit lookChanged();
    showLook();
}

void Develop::showLook()
{
    QVariantMap look = m_look;
    if (!m_altOverlay.isEmpty())
        look.insert(QStringLiteral("overlay"), m_altOverlay);
    ask("look", {}, compact(look));
}

void Develop::setBefore(bool on)
{
    if (on == m_before)
        return;
    m_before = on;
    ask("before", {}, {}, on ? 1 : 0);
    emit beforeChanged();
}

void Develop::begin(const QString &label, const QString &control)
{
    static const QHash<QString, QString> shows{
        {QStringLiteral("light.exposure"), QStringLiteral("clipHighlights")}, {QStringLiteral("light.highlights"), QStringLiteral("clipHighlights")},
        {QStringLiteral("light.whites"), QStringLiteral("clipHighlights")},   {QStringLiteral("light.shadows"), QStringLiteral("clipShadows")},
        {QStringLiteral("light.blacks"), QStringLiteral("clipShadows")},      {QStringLiteral("detail.sharpenAmount"), QStringLiteral("gray")},
        {QStringLiteral("detail.sharpenRadius"), QStringLiteral("sharpenDetail")}, {QStringLiteral("detail.sharpenDetail"), QStringLiteral("sharpenDetail")},
        {QStringLiteral("detail.sharpenMasking"), QStringLiteral("sharpenMask")}};
    if (m_ending.isActive() && label == m_label) {
        m_ending.stop();        // still the same change
    } else {
        finish();
        m_label = label;
        ask("begin", label);
    }
    if (QGuiApplication::queryKeyboardModifiers() & Qt::AltModifier) {
        m_altOverlay = shows.value(control);
        if (!m_altOverlay.isEmpty())
            showLook();
    }
}
void Develop::set(const QString &control, double value)
{
    if (m_before)
        setBefore(false);       // changing something shows it
    ask("set", control, {}, value);
}
void Develop::end()
{
    m_ending.start();
    if (!m_altOverlay.isEmpty()) {
        m_altOverlay.clear();
        showLook();
    }
}
void Develop::view(int w, int h, const QRectF &part)
{
    QByteArray at = "null";
    if (!part.isEmpty())
        at = QJsonDocument(QJsonArray{part.x(), part.y(), part.width(), part.height()}).toJson(QJsonDocument::Compact);
    else if (!m_part.isNull()) {
        m_part = {};
        emit partChanged();
    }
    ask("view", {}, at, w, h);
}

void Develop::run(const QString &command, const QVariantMap &params)
{
    // inside a drag (a mask's handle, a brush stroke) it is one of its changes
    if (m_ending.isActive())
        finish();
    if (m_before)
        setBefore(false);
    ask("run", command, compact(params));
}

void Develop::copySettings()
{
    finish();
    ask("copy");
    m_copied = true;
    emit copiedChanged();
}

void Develop::pasteSettings(const QStringList &groups)
{
    finish();
    ask("paste", {}, compact({{QStringLiteral("groups"), groups}}));
}

void Develop::save(const QStringList &photos, const QStringList &to, const QVariantMap &params)
{
    if (m_saving || photos.isEmpty() || photos.size() != to.size())
        return;
    finish();
    m_saving = true;
    m_saved = m_notSaved = 0;
    m_toSave = photos.size();
    emit savingChanged();
    QVariantList jobs;
    for (int i = 0; i < photos.size(); ++i)
        jobs.append(QVariant(QStringList{photos[i], editsOf(photos[i]), to[i]}));
    ask("export", {}, compact({{QStringLiteral("jobs"), jobs}, {QStringLiteral("params"), params}}));
}

// on the engine's thread: copy what it lends, and go on in the interface's
void Develop::hear(void *self, int kind, const char *json, const unsigned char *pixels, int w, int h)
{
    auto *d = static_cast<Develop *>(self);
    QImage image;
    if ((kind == 0 || kind == 5) && pixels && w > 0 && h > 0)
        image = QImage(pixels, w, h, w * 4, QImage::Format_RGBX8888).copy();
    QMetaObject::invokeMethod(d, [d, kind, text = QByteArray(json), image] { d->took(kind, text, image); }, Qt::QueuedConnection);
}

namespace {
struct {
    QMutex mutex;
    QHash<QString, QImage> images;
} s_glimpses;
}

QImage Glimpses::requestImage(const QString &id, QSize *size, const QSize &)
{
    QMutexLocker lock(&s_glimpses.mutex);
    const QImage image = s_glimpses.images.value(QUrl::fromPercentEncoding(id.section(QLatin1Char('?'), 0, 0).toUtf8()));
    if (size)
        *size = image.size();
    return image;
}

void Develop::wantTrack(const QString &control, bool want)
{
    if (want)
        m_tracks.append(control);
    else
        m_tracks.removeOne(control);
    m_trackSoon.start();
}

void Develop::glimpses(const QStringList &presets, double amount, int edge)
{
    ask("glimpses", {}, QJsonDocument(QJsonArray::fromStringList(presets)).toJson(QJsonDocument::Compact), amount, edge);
}

void Develop::took(int kind, const QByteArray &json, const QImage &image)
{
    if (kind == 3) {
        const QString message = QString::fromUtf8(json);
        if (m_loading) {        // it never opened
            m_loading = false;
            m_error = message;
            m_picture = {};
            m_hist.clear();
            emit loadingChanged();
            emit errorChanged();
            emit pictureChanged();
        } else {
            emit failed(message);
        }
        return;
    }
    if (kind == 5) {
        if (m_loading)          // still the photo before
            return;
        const QString preset = QString::fromUtf8(json);
        {
            QMutexLocker lock(&s_glimpses.mutex);
            s_glimpses.images.insert(preset, image);
        }
        const int stamp = image.isNull() ? 0 : ++m_stamp;
        m_glimpsed.insert(preset, stamp);
        emit glimpsed(preset, stamp);
        return;
    }
    const QJsonObject o = QJsonDocument::fromJson(json).object();
    if (kind == 1) {
        setState(o.toVariantMap());
    } else if (kind == 4) {
        m_lists = o.toVariantMap();
        emit listsChanged();
    } else if (kind == 2) {
        const bool ok = o.value(QStringLiteral("ok")).toBool(), last = o.value(QStringLiteral("last")).toBool();
        ++(ok ? m_saved : m_notSaved);
        m_saving = !last;
        emit savingChanged();
        emit savedOne(o.value(QStringLiteral("path")).toString(), ok, o.value(QStringLiteral("error")).toString());
        if (last)
            emit savingDone(m_saved, m_notSaved);
    } else if (kind == 0 && o.value(QStringLiteral("before")).toBool() && !m_before) {
        m_comparison = image;       // (one that comes after the comparing ended is let go of with the next look)
        emit pictureChanged();
    } else if (kind == 0 && o.contains(QStringLiteral("part"))) {
        const QJsonArray at = o.value(QStringLiteral("part")).toArray();
        m_part = image;
        m_partAt = QRectF(at[0].toDouble(), at[1].toDouble(), at[2].toDouble(), at[3].toDouble());
        m_ms = o.value(QStringLiteral("ms")).toDouble();
        emit partChanged();
    } else if (kind == 0) {
        m_picture = image;
        if (o.value(QStringLiteral("tried")).toBool() && !m_part.isNull()) {
            m_part = {};
            emit partChanged();
        }
        m_ms = o.value(QStringLiteral("ms")).toDouble();
        const QJsonObject hist = o.value(QStringLiteral("histogram")).toObject();
        m_hist.clear();
        for (const char *key : {"r", "g", "b", "luma"}) {
            QList<quint32> bins;
            const QJsonArray a = hist.value(QLatin1String(key)).toArray();
            bins.reserve(a.size());
            for (const QJsonValue &v : a)
                bins.append(quint32(v.toDouble()));
            m_hist.append(bins);
        }
        if (m_loading) {
            m_loading = false;
            emit loadingChanged();
        }
        emit pictureChanged();
    }
}

// ── the picture on screen

QList<QPolygonF> Develop::outline(const QList<QPointF> &points, double r)
{
    if (points.isEmpty() || r <= 0)
        return {};
    QPainterPath line(points.first());
    // (points close together change nothing to be seen, and a long stroke has many)
    for (qsizetype i = 1; i < points.size(); i++)
        if (i + 1 == points.size() || QLineF(line.currentPosition(), points[i]).length() >= r / 2)
            line.lineTo(points[i]);
    if (points.size() == 1)
        line.lineTo(points.first() + QPointF(0.1, 0));
    QPainterPathStroker pen;
    pen.setWidth(2 * r);
    pen.setCapStyle(Qt::RoundCap);
    pen.setJoinStyle(Qt::RoundJoin);
    return pen.createStroke(line).simplified().toSubpathPolygons();
}

PhotoItem::PhotoItem(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
}

double PhotoItem::aspect() const
{
    if (!ready())
        return 1.5;
    const QSize s = m_size.isEmpty() ? m_develop->picture().size() : m_size;
    return double(s.width()) / s.height();
}

void PhotoItem::setDevelop(Develop *d)
{
    if (d == m_develop)
        return;
    if (m_develop)
        m_develop->disconnect(this);
    m_develop = d;
    if (d)
        connect(d, &Develop::pictureChanged, this, [this] {
            m_fresh = m_freshComparison = true;
            // drafts are smaller, their sides rounded: that must not nudge the photo's shape
            const QSize s = m_develop->picture().size();
            const double was = m_size.isEmpty() ? 0 : double(m_size.width()) / m_size.height();
            const double now = s.isEmpty() ? 0 : double(s.width()) / s.height();
            if (qAbs(now - was) > 0.01 * was || (s.width() > m_size.width() && s != m_size)) {
                m_size = s;
                emit readyChanged();
            }
            update();
        });
    if (d)
        connect(d, &Develop::partChanged, this, [this] {
            m_freshPart = true;
            update();
        });
    connect(this, &PhotoItem::splitChanged, this, &QQuickItem::update, Qt::UniqueConnection);
    emit developChanged();
    emit readyChanged();
}

QSGNode *PhotoItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    // the whole photo; over it, zoomed in, the sharp part; over that, left of the split, the photo before
    struct Whole : QSGNode {
        QSGImageNode *photo = nullptr, *part = nullptr, *before = nullptr;
    };
    auto *all = static_cast<Whole *>(old);
    if (!ready() || width() <= 0 || height() <= 0) {
        delete all;
        return nullptr;
    }
    auto lay = [&](QSGImageNode *&n, const QImage &image, bool fresh) {
        if (image.isNull()) {
            if (n) {
                all->removeChildNode(n);
                delete n;
                n = nullptr;
            }
            return false;
        }
        if (!n) {
            n = window()->createImageNode();
            n->setOwnsTexture(true);
            n->setFiltering(QSGTexture::Linear);
            if (m_small)
                n->setMipmapFiltering(QSGTexture::Linear);
            fresh = true;
        }
        if (fresh) {
            n->setTexture(window()->createTextureFromImage(image, m_small ? QQuickWindow::CreateTextureOptions(QQuickWindow::TextureIsOpaque | QQuickWindow::TextureHasMipmaps)
                                                                     : QQuickWindow::CreateTextureOptions(QQuickWindow::TextureIsOpaque)));
            n->setSourceRect(QRectF(QPointF(0, 0), n->texture()->textureSize()));
        }
        if (!n->parent())
            all->appendChildNode(n);        // with its picture in it: the software renderer looks at once
        return true;
    };
    if (!all)
        all = new Whole;
    if (lay(all->photo, m_develop->picture(), m_fresh))
        all->photo->setRect(boundingRect());
    // a part that comes back after one was let go of belongs under the comparison
    if (!all->part && !m_develop->part().isNull())
        lay(all->before, {}, false);
    if (lay(all->part, m_develop->part(), m_freshPart)) {
        const QRectF at = m_develop->partAt();
        all->part->setRect(QRectF(at.x() * width(), at.y() * height(), at.width() * width(), at.height() * height()));
    }
    const double split = qBound(0.0, m_split, 1.0);
    if (lay(all->before, split > 0 ? m_develop->comparison() : QImage(), m_freshComparison)) {
        const QSizeF size = all->before->texture()->textureSize();
        all->before->setSourceRect(QRectF(0, 0, size.width() * split, size.height()));
        all->before->setRect(QRectF(0, 0, width() * split, height()));
    }
    m_fresh = m_freshPart = m_freshComparison = false;
    return all;
}

// ── what is marked

QVariantMap Marks::of(const QString &path)
{
    auto it = m_known.constFind(path);
    if (it != m_known.constEnd())
        return *it;
    QVariantMap m;
    QFile f(fileOf("marks", path));
    if (f.open(QIODevice::ReadOnly))
        m = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
    m.insert(QStringLiteral("rating"), qBound(0, m.value(QStringLiteral("rating")).toInt(), 5));
    m.insert(QStringLiteral("flag"), qBound(-1, m.value(QStringLiteral("flag")).toInt(), 1));
    m.insert(QStringLiteral("edited"), QFileInfo::exists(editsOf(path)));
    m_known.insert(path, m);
    return m;
}

void Marks::set(const QString &path, const QString &key, int value)
{
    if (path.isEmpty())
        return;
    QVariantMap m = of(path);
    m.insert(key, value);
    const QString file = fileOf("marks", path);
    const int rating = m.value(QStringLiteral("rating")).toInt(), flag = m.value(QStringLiteral("flag")).toInt();
    bool kept;
    if (!rating && !flag) {
        kept = !QFile::exists(file) || QFile::remove(file);
    } else {
        QDir().mkpath(QFileInfo(file).absolutePath());
        QSaveFile f(file);
        kept = f.open(QIODevice::WriteOnly)
               && f.write(compact({{QStringLiteral("rating"), rating}, {QStringLiteral("flag"), flag}})) > 0 && f.commit();
    }
    if (!kept) {
        emit failed(QStringLiteral("couldn't save the rating or flag: can't write ") + file);
        return;
    }
    m_known.insert(path, m);
    ++m_revision;
    emit changed();
}

void Marks::editsChanged(const QString &path)
{
    if (path.isEmpty())
        return;
    QVariantMap m = of(path);
    const bool edited = QFileInfo::exists(editsOf(path));
    if (m.value(QStringLiteral("edited")).toBool() == edited)
        return;
    m.insert(QStringLiteral("edited"), edited);
    m_known.insert(path, m);
    ++m_revision;
    emit changed();
}

// ── the histogram

Histogram::Histogram(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &Histogram::lookChanged, this, [this] { update(); });
}

void Histogram::setDevelop(Develop *d)
{
    if (d == m_develop)
        return;
    if (m_develop)
        m_develop->disconnect(this);
    m_develop = d;
    if (d)
        connect(d, &Develop::pictureChanged, this, [this] { update(); });
    emit developChanged();
}

void Histogram::paint(QPainter *p)
{
    if (!m_develop || m_develop->histogram().size() != 4)
        return;
    const auto &bins = m_develop->histogram();
    // the height is set by the tones between the ends, so a clipped black doesn't flatten the rest
    quint32 top = 1;
    for (int c = 0; c < 3; ++c)
        for (int i = 2; i < bins[c].size() - 2; ++i)
            top = qMax(top, bins[c][i]);
    auto shape = [&](const QList<quint32> &b) {
        QPainterPath path(QPointF(0, height()));
        const int n = b.size();
        for (int i = 0; i < n; ++i) {
            // three bins at a time: a photo with few levels would draw a comb
            const double v = (double(b[qMax(0, i - 1)]) + b[i] + b[qMin(n - 1, i + 1)]) / 3;
            path.lineTo(width() * i / qMax(1, n - 1), height() - (height() - 1) * qMin(1.0, std::sqrt(v / top)));
        }
        path.lineTo(width(), height());
        path.closeSubpath();
        return path;
    };
    p->setRenderHint(QPainter::Antialiasing);
    const QColor colors[] = {m_red, m_green, m_blue};
    if (!bins[3].isEmpty())
        p->fillPath(shape(bins[3]), m_luma);
    for (int c = 0; c < 3; ++c) {
        if (bins[c].isEmpty())
            continue;
        const QPainterPath path = shape(bins[c]);
        QColor fill = colors[c];
        fill.setAlphaF(0.18f);      // Shade: the fill under a chart line
        p->fillPath(path, fill);
        p->strokePath(path, QPen(colors[c], 1.5));
    }
}

// ── the strip's small pictures

namespace {
class Response : public QQuickImageResponse
{
public:
    QImage image;
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(image); }
};
}

Thumbs::Thumbs()
{
    m_pool.setMaxThreadCount(qBound(1, QThread::idealThreadCount() / 4, 4));     // the picture being edited comes first
}

Thumbs::~Thumbs()
{
    m_pool.clear();
    m_pool.waitForDone();
}

QQuickImageResponse *Thumbs::requestImageResponse(const QString &id, const QSize &requested)
{
    auto *r = new Response;
    const QString file = QUrl::fromPercentEncoding(id.section(QLatin1Char('?'), 0, 0).toUtf8());
    const QByteArray path = file.toUtf8(), edits = editsOf(file).toUtf8();
    const int edge = qMax(128, qMax(requested.width(), requested.height()));
    m_pool.start([r, path, edits, edge] {
        int w = 0, h = 0;
        if (unsigned char *p = sd_thumb(path.constData(), edits.constData(), edge, &w, &h)) {
            r->image = QImage(p, w, h, w * 4, QImage::Format_RGBX8888).copy();
            sd_thumb_free(p, w, h);
        }
        emit r->finished();
    });
    return r;
}
