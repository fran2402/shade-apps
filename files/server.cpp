#include "fileops.h"
#include "volumes.h"

#include <QFileInfo>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QThread>
#include <QUrl>
#include <memory>

// FileOps: drives (UDisks2, volumes.cpp) and servers (GVfs, through its `gio` program).

void FileOps::driveJob(const std::function<QString(QString *)> &job, const QString &unlocking)
{
    QThread *t = QThread::create([this, job, unlocking] {
        QString path;
        const QString e = job(&path);
        QMetaObject::invokeMethod(this, [this, e, path, unlocking] {
            refreshDrives();
            if (e == QLatin1String("-"))
                return;                            // canceled in the password dialog
            if (!e.isEmpty() && !unlocking.isEmpty())
                emit unlockFailed(unlocking, e);
            else if (!e.isEmpty())
                emit error(e);
            else if (!path.isEmpty())
                emit opened(path);
        }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start();
}

void FileOps::mountDrive(const QString &object)
{
    driveJob([object](QString *path) { return Volumes::mount(object, path); });
}

void FileOps::unlockDrive(const QString &object, const QString &passphrase)
{
    driveJob([object, passphrase](QString *path) { return Volumes::unlock(object, passphrase, path); }, object);
}

void FileOps::releaseDrive(const QString &object, bool eject)
{
    driveJob([object, eject](QString *) { return Volumes::release(object, eject); });
}

// `gio mount` asks on its output and reads the answers from its input: user, domain and password are
// answered from the dialog, anything else (an unknown host key) is put to the person
void FileOps::connectServer(const QString &address, const QString &user, const QString &password)
{
    QString text = address.trimmed();
    if (!text.contains(QLatin1String("://")))
        text.prepend(QLatin1String("sftp://"));
    QUrl url(text);
    if (!url.isValid() || url.host().isEmpty()) {
        emit serverFailed(tr("The address is not valid. Use the form protocol://server/folder."));
        return;
    }
    if (!user.isEmpty() && url.userName().isEmpty() && url.scheme() != QLatin1String("smb"))
        url.setUserName(user);
    url.setPassword(QString());                    // never on a command line
    if (m_server) {
        m_server->disconnect(this);
        m_server->kill();
        m_server->deleteLater();
    }
    auto *p = new QProcess(this);
    m_server = p;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("LC_ALL"), QStringLiteral("C.UTF-8"));      // its questions, in the words looked for below
    p->setProcessEnvironment(env);
    p->setProcessChannelMode(QProcess::MergedChannels);
    QProcess::UnixProcessParameters own;
    own.flags = QProcess::UnixProcessFlag::CreateNewSession;
    p->setUnixProcessParameters(own);
    auto pending = std::make_shared<QString>();
    auto all = std::make_shared<QString>();
    auto tried = std::make_shared<int>(0);
    connect(p, &QProcess::readyRead, this, [this, p, pending, all, tried, user, password] {
        const QString now = QString::fromUtf8(p->readAll());
        pending->append(now);
        all->append(now);
        static const QRegularExpression asks(QStringLiteral("(User|Domain|Password)(?: \\[[^\\]]*\\])?: ?$"));
        if (const auto m = asks.match(*pending); m.hasMatch()) {
            const QString what = m.captured(1);
            pending->clear();
            if (what == QLatin1String("Password") && (password.isEmpty() || ++*tried > 1)) {
                p->disconnect(this);
                p->kill();
                p->deleteLater();
                emit serverFailed(password.isEmpty() ? tr("The server requires a password") : tr("Incorrect user name or password"));
                return;
            }
            p->write(((what == QLatin1String("User") ? user : what == QLatin1String("Password") ? password : QString()) + QLatin1Char('\n')).toUtf8());
            return;
        }
        static const QRegularExpression choice(QStringLiteral("Choice: ?$"));
        if (choice.match(*pending).hasMatch()) {
            QStringList choices, question;
            static const QRegularExpression option(QStringLiteral("^\\[(\\d+)\\] (.*)$"));
            for (const QString &l : pending->split(QLatin1Char('\n'))) {
                if (const auto o = option.match(l); o.hasMatch())
                    choices.append(o.captured(2));
                else if (!l.trimmed().isEmpty() && !l.startsWith(QLatin1String("Choice")))
                    question.append(l.trimmed());
            }
            pending->clear();
            emit serverAsks(question.join(QLatin1Char('\n')), choices);
        }
    });
    const QString uri = url.toString(QUrl::FullyEncoded);
    connect(p, &QProcess::finished, this, [this, p, all, uri](int code) {
        p->deleteLater();
        if (code != 0 && !all->contains(QLatin1String("already mounted"))) {
            QString why = all->trimmed().section(QLatin1Char('\n'), -1).section(QStringLiteral("%1: ").arg(uri), -1);
            if (why.contains(QLatin1String("not supported")) || why.contains(QLatin1String("not mountable")) || why.contains(QLatin1String("doesn’t implement mount")) || why.contains(QLatin1String("doesn't implement mount"))) {
                const QString s = QUrl(uri).scheme();
                why = tr("Support for %1 is not installed").arg(s.toUpper());
                if (s == QLatin1String("smb") || s.startsWith(QLatin1String("dav")) || s == QLatin1String("nfs"))
                    why += tr(". Install gvfs-%1.").arg(s.startsWith(QLatin1String("dav")) ? QStringLiteral("dav") : s);
            }
            emit serverFailed(tr("Could not connect: %1").arg(why.isEmpty() ? tr("the server is not responding") : why));
            return;
        }
        auto *info = new QProcess(this);           // where GVfs shows it as a folder
        connect(info, &QProcess::finished, this, [this, info] {
            info->deleteLater();
            static const QRegularExpression local(QStringLiteral("^local path: (.*)$"), QRegularExpression::MultilineOption);
            const QString path = local.match(QString::fromUtf8(info->readAllStandardOutput())).captured(1);
            refreshDrives();
            if (path.isEmpty())
                emit serverFailed(tr("Connected, but the server is not available as a folder. Check that gvfsd-fuse is running."));
            else
                emit opened(path);
        });
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("LC_ALL"), QStringLiteral("C.UTF-8"));
        info->setProcessEnvironment(env);
        info->start(QStringLiteral("gio"), {QStringLiteral("info"), uri});
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        p->deleteLater();
        emit serverFailed(tr("GVfs is not installed. Install the package gvfs."));
    });
    p->start(QStringLiteral("gio"), {QStringLiteral("mount"), uri});
}

void FileOps::answerServer(int choice)
{
    if (!m_server)
        return;
    if (choice > 0) {
        m_server->write(QByteArray::number(choice) + '\n');
        return;
    }
    m_server->disconnect(this);
    m_server->kill();
    m_server->deleteLater();
}

void FileOps::disconnectMount(const QString &path)
{
    auto *p = new QProcess(this);
    p->setProcessChannelMode(QProcess::MergedChannels);
    connect(p, &QProcess::finished, this, [this, p](int code) {
        p->deleteLater();
        if (code != 0)
            emit error(tr("Could not disconnect: %1").arg(QString::fromUtf8(p->readAll()).trimmed().section(QLatin1Char('\n'), -1).section(QLatin1String(": "), -1)));
        refreshDrives();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) { p->deleteLater(); emit error(tr("Could not disconnect this folder")); }
    });
    if (path.contains(QLatin1String("/gvfs/")))
        p->start(QStringLiteral("gio"), {QStringLiteral("mount"), QStringLiteral("-u"), path});
    else
        p->start(QStringLiteral("fusermount3"), {QStringLiteral("-u"), path});
}
