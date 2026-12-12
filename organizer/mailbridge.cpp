#include "mailbridge.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

#ifndef SHADE_ORGANIZER_HELPER
#define SHADE_ORGANIZER_HELPER ""
#endif

Mail::Mail(QObject *parent) : QObject(parent)
{
    connect(&m_proc, &QProcess::readyReadStandardOutput, this, [this] {
        m_buf += m_proc.readAllStandardOutput();
        int i;
        while ((i = m_buf.indexOf('\n')) >= 0) {
            const QByteArray l = m_buf.left(i);
            m_buf.remove(0, i + 1);
            if (!l.trimmed().isEmpty())
                line(l);
        }
    });
    connect(&m_proc, &QProcess::readyReadStandardError, this, [this] {
        const QByteArray e = m_proc.readAllStandardError();
        qWarning("organizer-mail: %s", e.trimmed().constData());
    });
    connect(&m_proc, &QProcess::finished, this, [this] {
        m_ready = false;
        if (m_error.isEmpty())
            m_error = QStringLiteral("the mail helper stopped");
        emit readyChanged();
        // whoever waited gets an answer
        const auto waiting = m_waiting;
        m_waiting.clear();
        for (QJSValue cb : waiting)
            if (cb.isCallable())
                cb.call({QJSValue(false), QJSValue(m_error)});
    });
    start();
}

Mail::~Mail()
{
    // closing: answers still owed (and the 'finished' that would call them back) go nowhere; the
    // QML engine those callbacks live in is half torn down already
    m_proc.disconnect(this);
    m_proc.closeWriteChannel();
    if (!m_proc.waitForFinished(1500))
        m_proc.kill();
}

void Mail::start()
{
    QString helper = qEnvironmentVariable("SHADE_ORGANIZER_HELPER");
    for (const QString &c : {helper, QCoreApplication::applicationDirPath() + QStringLiteral("/organizer-mail.py"),
                             QStringLiteral(SHADE_ORGANIZER_HELPER)}) {
        if (!c.isEmpty() && QFileInfo::exists(c)) {
            helper = c;
            break;
        }
    }
    if (helper.isEmpty() || !QFileInfo::exists(helper)) {
        m_error = QStringLiteral("organizer-mail.py isn't installed");
        emit readyChanged();
        return;
    }
    m_error.clear();
    m_proc.start(QStringLiteral("python3"), {QStringLiteral("-u"), helper});
}

void Mail::restart()
{
    m_proc.kill();
    m_proc.waitForFinished(1000);
    m_ready = false;
    m_buf.clear();
    start();
}

void Mail::call(const QString &cmd, const QVariantMap &args, const QJSValue &cb)
{
    QVariantMap req = args;
    const int id = m_next++;
    req[QStringLiteral("id")] = id;
    req[QStringLiteral("cmd")] = cmd;
    if (cb.isCallable())
        m_waiting.insert(id, cb);
    const QByteArray l = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + '\n';
    if (m_ready)
        m_proc.write(l);
    else if (m_proc.state() != QProcess::NotRunning)
        m_queue << l;
    else if (cb.isCallable()) {
        QJSValue f = m_waiting.take(id);
        f.call({QJSValue(false), QJSValue(m_error)});
    }
}

void Mail::line(const QByteArray &l)
{
    const QJsonObject o = QJsonDocument::fromJson(l).object();
    if (o.contains(QStringLiteral("event"))) {
        const QString name = o.value(QStringLiteral("event")).toString();
        const QVariant data = o.value(QStringLiteral("data")).toVariant();
        if (name == QLatin1String("ready")) {
            m_ready = true;
            m_error = data.toMap().value(QStringLiteral("error")).toString();
            emit readyChanged();
            for (const QByteArray &q : std::as_const(m_queue))
                m_proc.write(q);
            m_queue.clear();
        }
        emit event(name, data);
        return;
    }
    const int id = o.value(QStringLiteral("id")).toInt();
    QJSValue cb = m_waiting.take(id);
    if (!cb.isCallable())
        return;
    QJSEngine *e = qjsEngine(this);
    if (!e)
        return;
    const bool ok = o.value(QStringLiteral("ok")).toBool();
    const QJSValue data = ok ? e->toScriptValue(o.value(QStringLiteral("data")).toVariant())
                             : QJSValue(o.value(QStringLiteral("error")).toString());
    cb.call({QJSValue(ok), data});
}
