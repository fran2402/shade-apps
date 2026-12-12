#pragma once

#include <QHash>
#include <QObject>
#include <QQueue>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Still frames and facts about video files, from ffmpeg / ffprobe in the background, cached in
// ~/.cache/shade-video: the seek bar's hover preview and the queue's thumbnails and lengths.
class Frames : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Frames(QObject *parent = nullptr);

    // the cached image's path when there is one; otherwise "" now and ready(key, path) later.
    // `seconds` is rounded to `step` so hovering along the bar reuses frames.
    Q_INVOKABLE QString frame(const QString &video, double seconds, int width = 320, double step = 2);
    Q_INVOKABLE static QString key(const QString &video, double seconds, int width = 320, double step = 2);
    // {duration, width, height, codec, audio, subs} now when known; else {} and probed(path, info)
    Q_INVOKABLE QVariantMap probe(const QString &video);

signals:
    void ready(const QString &key, const QString &path);
    void probed(const QString &video, const QVariantMap &info);

private:
    struct Job { QString key, video, out; double at; int width; bool isProbe; };
    void pump();
    QString m_dir;
    QQueue<Job> m_queue;
    QHash<QString, bool> m_pending;
    QHash<QString, QVariantMap> m_info;
    int m_running = 0;
};
