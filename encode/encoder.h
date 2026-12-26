#pragma once

#include <QFile>
#include <QObject>
#include <QProcess>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// One run of HandBrakeCLI or ffmpeg. What it prints becomes told(name, object): HandBrake's JSON
// blocks ("Version", "Progress", "JSON Title Set") as they are, ffmpeg's -progress as "ffmpeg".
// The rest goes to the log file. It ends with the app: nothing is left running.
class Encoder : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(bool paused READ paused NOTIFY changed)

public:
    explicit Encoder(QObject *parent = nullptr) : QObject(parent) {}
    ~Encoder() override;

    bool running() const { return m_run != nullptr; }
    bool paused() const { return m_paused; }

    Q_INVOKABLE bool start(const QString &program, const QStringList &args, const QString &logFile = {});
    Q_INVOKABLE void stop();
    Q_INVOKABLE void setPaused(bool on);

signals:
    void changed();
    void told(const QString &name, const QVariant &what);
    // code -1: it didn't start; why: the last lines that sound like the reason
    void ended(int code, bool stopped, const QString &why);

private:
    void out(const QByteArray &b);
    void note(const QByteArray &b);
    void finish(int code);

    QProcess *m_run = nullptr;
    QFile m_log;
    QByteArray m_out, m_block, m_name, m_errLine;
    QVariantMap m_ff;
    QStringList m_why;
    bool m_paused = false, m_stopped = false;
};
