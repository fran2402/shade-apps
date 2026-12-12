#include "frames.h"

#include <QCryptographicHash>
#include <algorithm>
#include <cmath>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>

static const int kParallel = 2;

Frames::Frames(QObject *parent) : QObject(parent)
{
    m_dir = QDir::homePath() + QStringLiteral("/.cache/shade-video");
    QDir().mkpath(m_dir);
}

QString Frames::key(const QString &video, double seconds, int width, double step)
{
    const double at = step > 0 ? std::floor(seconds / step) * step : seconds;
    const QFileInfo fi(video);
    const QByteArray id = (video + QString::number(fi.lastModified().toSecsSinceEpoch())).toUtf8();
    return QString::fromLatin1(QCryptographicHash::hash(id, QCryptographicHash::Md5).toHex().left(16))
        + QLatin1Char('-') + QString::number(int(at * 10)) + QLatin1Char('-') + QString::number(width);
}

QString Frames::frame(const QString &video, double seconds, int width, double step)
{
    if (video.isEmpty() || video.contains(QLatin1String("://")) || QStandardPaths::findExecutable(QStringLiteral("ffmpeg")).isEmpty())
        return {};
    const QString k = key(video, seconds, width, step);
    const QString out = m_dir + QLatin1Char('/') + k + QStringLiteral(".jpg");
    if (QFileInfo::exists(out))
        return out;
    if (!m_pending.contains(k)) {
        m_pending.insert(k, true);
        const double at = step > 0 ? std::floor(seconds / step) * step : seconds;
        // a newer hover beats older ones still waiting
        if (m_queue.size() > 6)
            m_queue.erase(std::remove_if(m_queue.begin(), m_queue.end(), [this](const Job &j) {
                              if (j.isProbe) return false;
                              m_pending.remove(j.key);
                              return true;
                          }), m_queue.end());
        m_queue.enqueue({k, video, out, at, width, false});
        pump();
    }
    return {};
}

QVariantMap Frames::probe(const QString &video)
{
    if (m_info.contains(video))
        return m_info.value(video);
    if (video.isEmpty() || video.contains(QLatin1String("://")) || QStandardPaths::findExecutable(QStringLiteral("ffprobe")).isEmpty())
        return {};
    const QString k = QStringLiteral("probe:") + video;
    if (!m_pending.contains(k)) {
        m_pending.insert(k, true);
        m_queue.prepend({k, video, {}, 0, 0, true});
        pump();
    }
    return {};
}

void Frames::pump()
{
    while (m_running < kParallel && !m_queue.isEmpty()) {
        const Job j = m_queue.dequeue();
        ++m_running;
        auto *p = new QProcess(this);
        connect(p, &QProcess::finished, this, [this, p, j](int code) {
            --m_running;
            m_pending.remove(j.key);
            if (j.isProbe) {
                const QJsonObject o = QJsonDocument::fromJson(p->readAllStandardOutput()).object();
                QVariantMap info;
                info[QStringLiteral("duration")] = o.value(QStringLiteral("format")).toObject().value(QStringLiteral("duration")).toString().toDouble();
                int audio = 0, subs = 0;
                for (const QJsonValue &sv : o.value(QStringLiteral("streams")).toArray()) {
                    const QJsonObject s = sv.toObject();
                    const QString type = s.value(QStringLiteral("codec_type")).toString();
                    if (type == QLatin1String("video") && !info.contains(QStringLiteral("width"))
                        && s.value(QStringLiteral("disposition")).toObject().value(QStringLiteral("attached_pic")).toInt() == 0) {
                        info[QStringLiteral("width")] = s.value(QStringLiteral("width")).toInt();
                        info[QStringLiteral("height")] = s.value(QStringLiteral("height")).toInt();
                        info[QStringLiteral("codec")] = s.value(QStringLiteral("codec_name")).toString();
                    } else if (type == QLatin1String("audio")) {
                        ++audio;
                    } else if (type == QLatin1String("subtitle")) {
                        ++subs;
                    }
                }
                info[QStringLiteral("audio")] = audio;
                info[QStringLiteral("subs")] = subs;
                m_info.insert(j.video, info);
                emit probed(j.video, info);
            } else if (code == 0 && QFileInfo::exists(j.out)) {
                emit ready(j.key, j.out);
            }
            p->deleteLater();
            pump();
        });
        connect(p, &QProcess::errorOccurred, this, [this, p, j](QProcess::ProcessError e) {
            if (e != QProcess::FailedToStart)
                return;
            --m_running;
            m_pending.remove(j.key);
            p->deleteLater();
            pump();
        });
        if (j.isProbe) {
            p->start(QStringLiteral("ffprobe"), {QStringLiteral("-v"), QStringLiteral("quiet"), QStringLiteral("-print_format"), QStringLiteral("json"),
                                                 QStringLiteral("-show_format"), QStringLiteral("-show_streams"), j.video});
        } else {
            // -ss before -i: a fast keyframe seek, close enough for a preview
            p->start(QStringLiteral("ffmpeg"), {QStringLiteral("-v"), QStringLiteral("quiet"), QStringLiteral("-y"),
                                                QStringLiteral("-ss"), QString::number(j.at, 'f', 1), QStringLiteral("-i"), j.video,
                                                QStringLiteral("-frames:v"), QStringLiteral("1"),
                                                QStringLiteral("-vf"), QStringLiteral("scale=%1:-2").arg(j.width),
                                                QStringLiteral("-q:v"), QStringLiteral("4"), j.out});
        }
    }
}
