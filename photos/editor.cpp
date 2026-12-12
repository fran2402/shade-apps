#include "editor.h"

#include <QClipboard>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QImageReader>
#include <QImageWriter>
#include <QMutex>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTransform>
#include <QtConcurrent>
#include <cmath>
#include <numeric>

// ── what the provider serves: published previews, and the newest small picture + edit for the looks
namespace {
QMutex gLock;
QHash<QString, QImage> gImages;
QStringList gOrder;
QImage gTiny;
Edit gEdit;

double clamp01(double v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
double smooth(double a, double b, double x)
{
    const double t = clamp01((x - a) / (b - a));
    return t * t * (3 - 2 * t);
}
QString backupDir()
{
    const QString d = QDir::homePath() + QStringLiteral("/.local/share/shade-photos/originals");
    QDir().mkpath(d);
    return d;
}
}

Edit Edit::from(const QVariantMap &m)
{
    Edit e;
    e.exposure = m.value(QStringLiteral("exposure")).toDouble();
    e.contrast = m.value(QStringLiteral("contrast")).toDouble();
    e.highlights = m.value(QStringLiteral("highlights")).toDouble();
    e.shadows = m.value(QStringLiteral("shadows")).toDouble();
    e.saturation = m.value(QStringLiteral("saturation")).toDouble();
    e.warmth = m.value(QStringLiteral("warmth")).toDouble();
    e.vignette = m.value(QStringLiteral("vignette")).toDouble();
    e.look = m.value(QStringLiteral("look"), QStringLiteral("none")).toString();
    e.rotate = ((m.value(QStringLiteral("rotate")).toInt() % 360) + 360) % 360;
    e.flip = m.value(QStringLiteral("flip")).toBool();
    const QVariantMap c = m.value(QStringLiteral("crop")).toMap();
    if (!c.isEmpty())
        e.crop = QRectF(c.value(QStringLiteral("x")).toDouble(), c.value(QStringLiteral("y")).toDouble(),
                        c.value(QStringLiteral("w"), 1).toDouble(), c.value(QStringLiteral("h"), 1).toDouble())
                     .intersected(QRectF(0, 0, 1, 1));
    if (e.crop.width() < 0.01 || e.crop.height() < 0.01)
        e.crop = QRectF(0, 0, 1, 1);
    return e;
}

QVariantMap Edit::toMap() const
{
    return {{QStringLiteral("exposure"), exposure}, {QStringLiteral("contrast"), contrast},
            {QStringLiteral("highlights"), highlights}, {QStringLiteral("shadows"), shadows},
            {QStringLiteral("saturation"), saturation}, {QStringLiteral("warmth"), warmth},
            {QStringLiteral("vignette"), vignette}, {QStringLiteral("look"), look},
            {QStringLiteral("rotate"), rotate}, {QStringLiteral("flip"), flip},
            {QStringLiteral("crop"), QVariantMap{{QStringLiteral("x"), crop.x()}, {QStringLiteral("y"), crop.y()},
                                                 {QStringLiteral("w"), crop.width()}, {QStringLiteral("h"), crop.height()}}}};
}

bool Edit::isNeutral() const
{
    return exposure == 0 && contrast == 0 && highlights == 0 && shadows == 0 && saturation == 0 && warmth == 0
        && vignette == 0 && look == QLatin1String("none") && rotate == 0 && !flip && crop == QRectF(0, 0, 1, 1);
}

// ── the picture work

QImage Editor::render(const QImage &input, const Edit &e, bool applyCrop)
{
    if (input.isNull())
        return {};
    QImage img = input.convertToFormat(QImage::Format_ARGB32);
    if (e.rotate)
        img = img.transformed(QTransform().rotate(e.rotate));
    if (e.flip)
        img = img.mirrored(true, false);
    if (applyCrop && e.crop != QRectF(0, 0, 1, 1)) {
        const QRect r = QRect(int(std::round(e.crop.x() * img.width())), int(std::round(e.crop.y() * img.height())),
                              int(std::round(e.crop.width() * img.width())), int(std::round(e.crop.height() * img.height())))
                            .intersected(img.rect());
        if (r.width() > 1 && r.height() > 1)
            img = img.copy(r);
    }

    // per channel, as tables: exposure (in linear light), warmth, contrast
    const double gain = std::pow(2.0, e.exposure / 100.0 * 1.6);
    const double warm = e.warmth / 100.0;
    const double con = e.contrast >= 0 ? 1 + e.contrast / 100.0 * 0.9 : 1 + e.contrast / 100.0 * 0.6;
    auto toLin = [](double v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
    auto toGam = [](double v) { v = clamp01(v); return v <= 0.0031308 ? v * 12.92 : 1.055 * std::pow(v, 1 / 2.4) - 0.055; };
    float lut[3][256];
    const double mult[3] = {1 + warm * 0.14, 1 + warm * 0.02, 1 - warm * 0.16};
    for (int i = 0; i < 256; ++i) {
        const double lin = toLin(i / 255.0) * gain;
        for (int c = 0; c < 3; ++c) {
            double v = toGam(lin * mult[c]);
            v = (v - 0.5) * con + 0.5;
            lut[c][i] = float(clamp01(v));
        }
    }
    const double sh = e.shadows / 100.0, hi = e.highlights / 100.0;
    const double sat = 1 + e.saturation / 100.0 * (e.saturation > 0 ? 0.9 : 1.0);
    const double vig = e.vignette / 100.0;
    const QString look = e.look;
    const int lk = look == QLatin1String("film") ? 1 : look == QLatin1String("mono") ? 2 : look == QLatin1String("cool") ? 3
                 : look == QLatin1String("fade") ? 4 : look == QLatin1String("vivid") ? 5 : 0;
    // the rows below are written from several threads: the picture must be ours alone first.
    // (convertToFormat hands back a shared copy when the format already matches, and scanLine()
    // on a shared image detaches, so every thread would copy and free the same data at once.)
    img.detach();
    const int W = img.width(), H = img.height();
    const double cx = W / 2.0, cy = H / 2.0, rmax = std::sqrt(cx * cx + cy * cy);

    QList<int> rows(H);
    std::iota(rows.begin(), rows.end(), 0);
    QtConcurrent::blockingMap(rows, [&](int y) {
        QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < W; ++x) {
            const QRgb p = line[x];
            double r = lut[0][qRed(p)], g = lut[1][qGreen(p)], b = lut[2][qBlue(p)];
            double L = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            // shadows lift the dark end, highlights pull the bright end; hue kept
            if (sh != 0 || hi != 0) {
                const double ls = clamp01(L);
                // a curve that leaves black black and white white: shadows act on the lower
                // tones, highlights on the upper ones
                const double nl = ls + sh * 2.0 * ls * std::pow(1 - ls, 3) + hi * 2.0 * (1 - ls) * std::pow(ls, 3);
                // brightening adds (no noise blown up in the dark), darkening scales (keeps colour)
                const double d = nl - ls;
                if (d > 0) {
                    r += d; g += d; b += d;
                } else if (ls > 1e-4) {
                    const double k = nl / ls;
                    r *= k; g *= k; b *= k;
                }
                L = nl;
            }
            if (sat != 1) {
                r = L + (r - L) * sat; g = L + (g - L) * sat; b = L + (b - L) * sat;
            }
            switch (lk) {
            case 1: {   // film: a little sepia, lifted blacks, a touch more contrast
                const double sr = 0.393 * r + 0.769 * g + 0.189 * b, sg = 0.349 * r + 0.686 * g + 0.168 * b, sb = 0.272 * r + 0.534 * g + 0.131 * b;
                r = r * 0.8 + sr * 0.2; g = g * 0.8 + sg * 0.2; b = b * 0.8 + sb * 0.2;
                r = 0.035 + ((r - 0.5) * 1.08 + 0.5) * 0.95; g = 0.035 + ((g - 0.5) * 1.08 + 0.5) * 0.95; b = 0.05 + ((b - 0.5) * 1.08 + 0.5) * 0.92;
                break;
            }
            case 2: {   // mono
                const double m = (0.2126 * r + 0.7152 * g + 0.0722 * b - 0.5) * 1.12 + 0.5;
                r = g = b = m;
                break;
            }
            case 3: {   // cool
                const double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                r = (l + (r - l) * 0.9) * 0.95; g = l + (g - l) * 0.9; b = (l + (b - l) * 0.9) * 1.06 + 0.01;
                break;
            }
            case 4: {   // fade
                const double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                r = 0.08 + (l + (r - l) * 0.82) * 0.86; g = 0.08 + (l + (g - l) * 0.82) * 0.86; b = 0.09 + (l + (b - l) * 0.82) * 0.85;
                break;
            }
            case 5: {   // vivid
                const double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                r = ((l + (r - l) * 1.3) - 0.5) * 1.06 + 0.5; g = ((l + (g - l) * 1.3) - 0.5) * 1.06 + 0.5; b = ((l + (b - l) * 1.3) - 0.5) * 1.06 + 0.5;
                break;
            }
            default: break;
            }
            if (vig != 0) {
                const double d = std::sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / rmax;
                const double f = vig > 0 ? 1 - vig * 0.7 * smooth(0.3, 1.0, d) : 1 + (-vig) * 0.45 * smooth(0.3, 1.0, d);
                r *= f; g *= f; b *= f;
            }
            line[x] = qRgba(int(clamp01(r) * 255 + 0.5), int(clamp01(g) * 255 + 0.5), int(clamp01(b) * 255 + 0.5), qAlpha(p));
        }
    });
    return img;
}

// ── the editor

Editor::Editor(QObject *parent) : QObject(parent)
{
    connect(&m_watch, &QFutureWatcher<QImage>::finished, this, [this] {
        m_rendering = false;
        publish(m_watch.result(), ++m_gen);
        if (m_dirty) {
            m_dirty = false;
            schedule();
        }
    });
}

void Editor::setSource(const QString &path)
{
    if (path == m_source)
        return;
    m_source = path;
    emit sourceChanged();
    m_edit = Edit();
    emit editChanged();
    m_small = m_tiny = QImage();
    if (!m_error.isEmpty()) {
        m_error.clear();
        emit errorChanged();
    }
    if (path.isEmpty())
        return;
    m_loading = true;
    emit loadingChanged();
    auto *w = new QFutureWatcher<QImage>(this);
    connect(w, &QFutureWatcher<QImage>::finished, this, [this, w, path] {
        w->deleteLater();
        if (path != m_source)
            return;
        const QImage full = w->result();
        m_loading = false;
        emit loadingChanged();
        if (full.isNull()) {
            m_error = QStringLiteral("can't read this picture");
            emit errorChanged();
            return;
        }
        m_w = full.width();
        m_h = full.height();
        emit sizeChanged();
        m_small = full.width() > 1800 || full.height() > 1800 ? full.scaled(1800, 1800, Qt::KeepAspectRatio, Qt::SmoothTransformation) : full;
        m_tiny = full.scaled(220, 220, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        schedule();
    });
    w->setFuture(QtConcurrent::run([path] {
        QImageReader r(path);
        r.setAutoTransform(true);
        return r.read().convertToFormat(QImage::Format_ARGB32);
    }));
}

void Editor::setEdit(const QVariantMap &m)
{
    const Edit e = Edit::from(m);
    m_edit = e;
    emit editChanged();
    schedule();
}

void Editor::schedule()
{
    {
        QMutexLocker l(&gLock);
        gTiny = m_tiny;
        gEdit = m_edit;
    }
    if (m_small.isNull())
        return;
    if (m_rendering) {
        m_dirty = true;
        return;
    }
    m_rendering = true;
    const QImage src = m_small;
    const Edit e = m_edit;
    m_watch.setFuture(QtConcurrent::run([src, e] { return render(src, e, false); }));
}

void Editor::publish(const QImage &img, int gen)
{
    EditImages::put(QStringLiteral("p") + QString::number(gen), img);
    emit previewChanged();
}

QString Editor::preview() const
{
    return m_gen ? QStringLiteral("image://shadeedit/p") + QString::number(m_gen) : QString();
}

QString Editor::lookPreview(const QString &look) const
{
    return QStringLiteral("image://shadeedit/look/") + look + QLatin1Char('/') + QString::number(m_gen);
}

QVariantMap Editor::suggest() const
{
    if (m_small.isNull())
        return {};
    QList<int> hist(256, 0);
    long n = 0;
    const QImage img = m_small.scaled(400, 400, Qt::KeepAspectRatio);
    for (int y = 0; y < img.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); ++x, ++n)
            hist[qBound(0, int(0.2126 * qRed(line[x]) + 0.7152 * qGreen(line[x]) + 0.0722 * qBlue(line[x])), 255)]++;
    }
    auto pct = [&](double q) {
        long acc = 0;
        for (int i = 0; i < 256; ++i) {
            acc += hist[i];
            if (acc >= q * n)
                return i / 255.0;
        }
        return 1.0;
    };
    double mean = 0;
    for (int i = 0; i < 256; ++i)
        mean += i / 255.0 * hist[i];
    mean /= std::max(1L, n);
    const double lo = pct(0.02), hi = pct(0.98), med = pct(0.5);
    auto r = [](double v, double a, double b) { return std::round(std::max(a, std::min(b, v))); };
    return {{QStringLiteral("exposure"), r((0.42 - (mean + med) / 2) * 80, -30, 35)},
            {QStringLiteral("contrast"), r((0.9 - (hi - lo)) * 70, -20, 35)},
            {QStringLiteral("shadows"), r(lo < 0.06 ? 30 : lo < 0.12 ? 15 : 0, 0, 40)},
            {QStringLiteral("highlights"), r(hi > 0.97 ? -35 : hi > 0.92 ? -15 : 0, -40, 0)},
            {QStringLiteral("saturation"), 8.0}};
}

QString Editor::backupOf(const QString &path) const
{
    const QString name = QString::fromLatin1(QCryptographicHash::hash(QFileInfo(path).absoluteFilePath().toUtf8(), QCryptographicHash::Md5).toHex())
                       + QLatin1Char('.') + QFileInfo(path).suffix();
    const QString b = backupDir() + QLatin1Char('/') + name;
    return QFileInfo::exists(b) ? b : QString();
}

bool Editor::restore(const QString &path)
{
    const QString b = backupOf(path);
    if (b.isEmpty())
        return false;
    QFile::remove(path + QStringLiteral(".shade-tmp"));
    if (!QFile::copy(b, path + QStringLiteral(".shade-tmp")))
        return false;
    QFile::remove(path);
    if (!QFile::rename(path + QStringLiteral(".shade-tmp"), path))
        return false;
    QFile::remove(b);
    if (path == m_source) {
        const QString s = m_source;
        m_source.clear();
        setSource(s);
    }
    return true;
}

void Editor::save(const QString &path)
{
    if (m_saving || m_source.isEmpty())
        return;
    m_saving = true;
    emit savingChanged();
    const QString src = m_source;
    const Edit e = m_edit;
    QString backup;
    if (QFileInfo(path).absoluteFilePath() == QFileInfo(src).absoluteFilePath()) {
        backup = backupOf(src);
        if (backup.isEmpty()) {
            backup = backupDir() + QLatin1Char('/')
                   + QString::fromLatin1(QCryptographicHash::hash(QFileInfo(src).absoluteFilePath().toUtf8(), QCryptographicHash::Md5).toHex())
                   + QLatin1Char('.') + QFileInfo(src).suffix();
            QFile::copy(src, backup);
        }
    }
    auto *w = new QFutureWatcher<QString>(this);
    connect(w, &QFutureWatcher<QString>::finished, this, [this, w, path, src] {
        w->deleteLater();
        const QString err = w->result();
        m_saving = false;
        emit savingChanged();
        if (err.isEmpty() && path == src) {
            // the file on disk now carries the edits: start from it, untouched
            m_source.clear();
            setSource(src);
        }
        emit saved(path, err.isEmpty(), err);
    });
    w->setFuture(QtConcurrent::run([src, e, path, backup]() -> QString {
        QImageReader r(src);
        r.setAutoTransform(true);
        const QImage full = r.read();
        if (full.isNull())
            return QStringLiteral("can't read ") + QFileInfo(src).fileName();
        QImage out = render(full, e, true);
        const QString suffix = QFileInfo(path).suffix().toLower();
        const bool jpeg = suffix == QLatin1String("jpg") || suffix == QLatin1String("jpeg");
        if (jpeg)
            out = out.convertToFormat(QImage::Format_RGB32);
        QSaveFile f(path);
        if (!f.open(QIODevice::WriteOnly))
            return QStringLiteral("can't write ") + path;
        QImageWriter wr(&f, suffix.isEmpty() ? QByteArray("png") : (jpeg ? QByteArray("jpeg") : suffix.toLatin1()));
        if (jpeg || suffix == QLatin1String("webp"))
            wr.setQuality(92);
        if (!wr.write(out)) {
            f.cancelWriting();
            return wr.errorString();
        }
        if (!f.commit())
            return QStringLiteral("can't write ") + path;
        // the camera's details come along (taken, camera, place); upright now, so no turn
        if (!QStandardPaths::findExecutable(QStringLiteral("exiftool")).isEmpty()) {
            QProcess p;
            p.start(QStringLiteral("exiftool"), {QStringLiteral("-q"), QStringLiteral("-overwrite_original"),
                                                 QStringLiteral("-TagsFromFile"), backup.isEmpty() ? src : backup,
                                                 QStringLiteral("-all:all"), QStringLiteral("-Orientation#=1"),
                                                 QStringLiteral("-Software=shade photos"), path});
            p.waitForFinished(20000);
        }
        return {};
    }));
}

bool Editor::copyImage(const QString &path)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    const QImage img = r.read();
    if (img.isNull())
        return false;
    QGuiApplication::clipboard()->setImage(img);
    return true;
}

QVariantMap Editor::imageSize(const QString &path)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    QSize s = r.size();
    if (r.transformation() & QImageIOHandler::TransformationRotate90)
        s.transpose();
    return {{QStringLiteral("width"), s.width()}, {QStringLiteral("height"), s.height()}};
}

// ── the provider

void EditImages::put(const QString &id, const QImage &img)
{
    QMutexLocker l(&gLock);
    gImages.insert(id, img);
    gOrder << id;
    while (gOrder.size() > 3)
        gImages.remove(gOrder.takeFirst());
}

QImage EditImages::requestImage(const QString &id, QSize *size, const QSize &requested)
{
    QImage img;
    if (id.startsWith(QLatin1String("look/"))) {
        QImage tiny;
        Edit e;
        {
            QMutexLocker l(&gLock);
            tiny = gTiny;
            e = gEdit;
        }
        e.look = id.section(QLatin1Char('/'), 1, 1);
        e.crop = QRectF(0, 0, 1, 1);
        img = Editor::render(tiny, e, false);
    } else {
        QMutexLocker l(&gLock);
        img = gImages.value(id);
    }
    if (size)
        *size = img.size();
    if (requested.isValid() && !img.isNull() && (img.width() > requested.width() || img.height() > requested.height()))
        img = img.scaled(requested, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return img;
}
