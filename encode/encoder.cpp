#include "encoder.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QTimer>
#include <QRegularExpression>

#include <csignal>
#include <sys/prctl.h>
#include <sys/resource.h>

Encoder::~Encoder()
{
    if (!m_run)
        return;
    m_run->disconnect(this);
    if (m_paused)
        ::kill(pid_t(m_run->processId()), SIGCONT);
    m_run->kill();
    m_run->waitForFinished(2000);
}

bool Encoder::start(const QString &program, const QStringList &args, const QString &logFile)
{
    if (m_run)
        return false;
    m_out.clear(); m_block.clear(); m_name.clear(); m_errLine.clear(); m_ff.clear(); m_why.clear();
    m_paused = m_stopped = false;
    if (!logFile.isEmpty()) {
        QDir().mkpath(QFileInfo(logFile).path());
        m_log.setFileName(logFile);
        if (m_log.open(QIODevice::WriteOnly | QIODevice::Truncate))
            m_log.write((program + QLatin1Char(' ') + args.join(QLatin1Char(' ')) + QLatin1String("\n\n")).toUtf8());
    }
    m_run = new QProcess(this);
    m_run->setChildProcessModifier([] {
        ::prctl(PR_SET_PDEATHSIG, SIGKILL);
        ::setpriority(PRIO_PROCESS, 0, 10); // the desktop stays quick while it works
    });
    connect(m_run, &QProcess::readyReadStandardOutput, this, [this] { out(m_run->readAllStandardOutput()); });
    connect(m_run, &QProcess::readyReadStandardError, this, [this] { note(m_run->readAllStandardError()); });
    connect(m_run, &QProcess::finished, this, [this](int code, QProcess::ExitStatus s) { finish(s == QProcess::NormalExit ? code : 128); });
    connect(m_run, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            m_why = {m_run->errorString()};
            finish(-1);
        }
    });
    m_run->start(program, args);
    emit changed();
    return true;
}

void Encoder::stop()
{
    if (!m_run)
        return;
    m_stopped = true;
    if (m_paused)
        ::kill(pid_t(m_run->processId()), SIGCONT);
    m_run->terminate();
    QTimer::singleShot(4000, m_run, [p = m_run] { p->kill(); });
}

void Encoder::setPaused(bool on)
{
    if (!m_run || on == m_paused || m_run->processId() <= 0)
        return;
    ::kill(pid_t(m_run->processId()), on ? SIGSTOP : SIGCONT);
    m_paused = on;
    emit changed();
}

// stdout: "Name: {", the lines of the object, "}"; or key=value
void Encoder::out(const QByteArray &b)
{
    m_out += b;
    qsizetype at;
    while ((at = m_out.indexOf('\n')) >= 0) {
        const QByteArray line = m_out.left(at);
        m_out.remove(0, at + 1);
        if (!m_name.isEmpty()) {
            m_block += line + '\n';
            if (line == "}") {
                const QString name = QString::fromUtf8(m_name);
                const QVariant v = QJsonDocument::fromJson(m_block).toVariant();
                m_name.clear();
                emit told(name, v);
            }
        } else if (line.endsWith(": {")) {
            m_name = line.chopped(3);
            m_block = "{\n";
        } else if (const auto eq = line.indexOf('='); eq > 0 && !line.contains(' ')) {
            m_ff.insert(QString::fromUtf8(line.left(eq)), QString::fromUtf8(line.mid(eq + 1)));
            if (line.startsWith("progress="))
                emit told(QStringLiteral("ffmpeg"), m_ff);
        } else {
            note(line + '\n');
        }
    }
}

void Encoder::note(const QByteArray &b)
{
    if (m_log.isOpen()) {
        m_log.write(b);
        m_log.flush();
    }
    static const QRegularExpression bad(QStringLiteral("error|invalid|failed|unable|not support|no such|denied|unknown|incompatible|could not"), QRegularExpression::CaseInsensitiveOption);
    m_errLine += b;
    qsizetype at;
    while ((at = m_errLine.indexOf('\n')) >= 0) {
        const QString line = QString::fromUtf8(m_errLine.left(at)).trimmed();
        m_errLine.remove(0, at + 1);
        if (line.contains(bad)) {
            m_why << line;
            if (m_why.size() > 4)
                m_why.removeFirst();
        }
    }
}

void Encoder::finish(int code)
{
    if (!m_run)
        return;
    if (code >= 0) {
        out(m_run->readAllStandardOutput() + '\n');
        note(m_run->readAllStandardError() + '\n');
    }
    m_run->deleteLater();
    m_run = nullptr;
    m_paused = false;
    m_log.close();
    emit changed();
    emit ended(code, m_stopped, m_why.join(QLatin1Char('\n')));
}
