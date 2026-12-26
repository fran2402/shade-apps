// `shade-print --service`: the D-Bus side, started by the bus when something wants to print.
//  · org.freedesktop.impl.portal.Print (as org.freedesktop.impl.portal.desktop.shade.print): the print
//    dialog of every app that goes through xdg-desktop-portal: GTK, Chromium, Electron, Flatpaks
//  · org.shade.Print: a document from the "Shade" print queue (queue/shade, a CUPS backend), which is
//    how the apps without a portal end up in the same dialog: Firefox and its relatives, Qt
// The dialog itself is a `shade-print --ask` window, told what to ask on stdin (main.cpp).
//
// An app that uses the portal prints in two steps. PreparePrint: the dialog, before there are pages; the
// app learns the paper and which pages. Print: the pages, with the token of the first step. What the app
// has to do itself (paper, orientation, which pages) goes back to it; what the printer does (copies,
// both sides, several pages on a sheet …) stays here, and the app is told "1 copy": it would otherwise
// be done twice.
#include "service.h"
#include "cups.h"
#include "pages.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusUnixFileDescriptor>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRandomGenerator>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>
#include <functional>
#include <memory>
#include <unistd.h>

namespace {

QTimer *idle = nullptr;
int windows = 0;

// documents wait here; only this user can look
QString spool()
{
    const QString d = QDir::homePath() + QStringLiteral("/.cache/shade-print");
    QDir().mkpath(d);
    QFile::setPermissions(d, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return d;
}

QString appName(QString id)
{
    if (id.isEmpty())
        return {};
    if (id.endsWith(QLatin1String(".desktop")))
        id.chop(8);
    QFile f(QStandardPaths::locate(QStandardPaths::ApplicationsLocation, id + QStringLiteral(".desktop")));
    if (f.open(QIODevice::ReadOnly))
        for (const QByteArray &line : f.readAll().split('\n'))
            if (line.startsWith("Name="))
                return QString::fromUtf8(line.mid(5)).trimmed();
    return id.section(QLatin1Char('.'), -1);
}

void tell(const QString &title, const QString &text)
{
    QProcess::startDetached(QStringLiteral("notify-send"), {QStringLiteral("-a"), QStringLiteral("Printers"), QStringLiteral("-i"), QStringLiteral("printer"), title, text});
}

// a dialog; done(exit code, its answer)
QProcess *dialog(const QJsonObject &question, std::function<void(int, QJsonObject)> done)
{
    auto *p = new QProcess;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *v : {"HL_INITIAL_WORKSPACE_TOKEN", "XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID"})
        env.remove(QString::fromLatin1(v));
    p->setProcessEnvironment(env);
    p->setProcessChannelMode(QProcess::ForwardedErrorChannel);
    ++windows;
    auto end = std::make_shared<std::function<void(int, QJsonObject)>>(std::move(done));
    auto finish = [p, end](int code, const QJsonObject &o) {
        if (!*end)
            return;
        const auto f = std::exchange(*end, nullptr);
        --windows;
        p->deleteLater();
        f(code, o);
    };
    QObject::connect(p, &QProcess::finished, p, [p, finish](int code, QProcess::ExitStatus s) {
        finish(s == QProcess::NormalExit ? code : 2, QJsonDocument::fromJson(p->readAllStandardOutput().trimmed()).object());
    });
    QObject::connect(p, &QProcess::errorOccurred, p, [finish](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finish(2, {});
    });
    p->start(QCoreApplication::applicationFilePath(), {QStringLiteral("--ask")});
    p->write(QJsonDocument(question).toJson(QJsonDocument::Compact));
    p->closeWriteChannel();
    return p;
}

// `work` on a thread, then `then` back here
void away(std::function<void()> work, std::function<void()> then)
{
    ++windows;
    QThread *t = QThread::create(std::move(work));
    QObject::connect(t, &QThread::finished, qApp, [t, then] {
        t->deleteLater();
        --windows;
        then();
    });
    t->start();
}

// an open dialog, as the portal knows it: the app can take its question back
class Request : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.impl.portal.Request")
public:
    Request(const QString &path, QProcess *p) : QObject(p), m_path(path)
    {
        QDBusConnection::sessionBus().registerObject(path, this, QDBusConnection::ExportAllSlots);
        connect(p, &QObject::destroyed, this, [path] { QDBusConnection::sessionBus().unregisterObject(path); });
    }
    ~Request() override { QDBusConnection::sessionBus().unregisterObject(m_path); }
public slots:
    void Close()
    {
        if (auto *p = qobject_cast<QProcess *>(parent()))
            p->terminate();
    }

private:
    QString m_path;
};

class Portal : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.impl.portal.Print")

    struct Ticket { QString app; QJsonObject answer; qint64 at; };
    QHash<uint, Ticket> m_tickets;

    static void reply(const QDBusMessage &call, uint code, const QVariantMap &results = {})
    {
        QDBusConnection::sessionBus().send(call.createReply(QVariantList{QVariant::fromValue(code), results}));
    }

public:
    // an app that never came back with its pages: an hour is long enough to draw them
    bool waiting()
    {
        const qint64 old = QDateTime::currentSecsSinceEpoch() - 3600;
        m_tickets.removeIf([old](const auto &t) { return t->at < old; });
        return !m_tickets.isEmpty();
    }

public slots:
    uint PreparePrint(const QDBusObjectPath &handle, const QString &app, const QString &, const QString &title, const QVariantMap &settings,
                      const QVariantMap &pageSetup, const QVariantMap &options, QVariantMap &)
    {
        idle->start();
        setDelayedReply(true);
        const QDBusMessage call = message();
        const QJsonObject q{{QStringLiteral("prepare"), true}, {QStringLiteral("title"), title}, {QStringLiteral("app"), appName(app)},
            {QStringLiteral("settings"), QJsonObject::fromVariantMap(settings)}, {QStringLiteral("pageSetup"), QJsonObject::fromVariantMap(pageSetup)},
            {QStringLiteral("options"), QJsonObject::fromVariantMap(options)}};
        QProcess *p = dialog(q, [this, call, app](int code, const QJsonObject &a) {
            if (code != 0 || a.isEmpty()) {
                reply(call, code == 1 ? 1 : 2);
                return;
            }
            uint token;
            do
                token = QRandomGenerator::global()->generate();
            while (!token || m_tickets.contains(token));
            m_tickets.insert(token, {app, a, QDateTime::currentSecsSinceEpoch()});
            QVariantMap settings, setup;                 // settings are all strings, measures all doubles
            const QJsonObject s = a.value(QStringLiteral("settings")).toObject(), g = a.value(QStringLiteral("pageSetup")).toObject();
            for (auto i = s.begin(); i != s.end(); ++i)
                settings.insert(i.key(), i->toVariant().toString());
            for (auto i = g.begin(); i != g.end(); ++i)
                setup.insert(i.key(), i->isDouble() ? QVariant(i->toDouble()) : i->toVariant());
            reply(call, 0, {{QStringLiteral("settings"), settings}, {QStringLiteral("page-setup"), setup}, {QStringLiteral("token"), token}});
        });
        new Request(handle.path(), p);
        return 0;
    }

    uint Print(const QDBusObjectPath &handle, const QString &app, const QString &, const QString &title, const QDBusUnixFileDescriptor &fd,
               const QVariantMap &options, QVariantMap &)
    {
        idle->start();
        setDelayedReply(true);
        const QDBusMessage call = message();
        const uint token = options.value(QStringLiteral("token")).toUInt();
        QJsonObject ticket;
        if (token && m_tickets.contains(token) && m_tickets.value(token).app == app)
            ticket = m_tickets.take(token).answer;

        // the pages may still be on their way (a pipe): read them all first
        const QString file = spool() + QStringLiteral("/%1-%2").arg(QDateTime::currentMSecsSinceEpoch()).arg(QRandomGenerator::global()->generate(), 8, 16, QLatin1Char('0'));
        auto error = std::make_shared<QString>();
        const QString name = !title.isEmpty() && title != QLatin1String("Print") ? title
                           : app.isEmpty() ? QStringLiteral("Document") : QStringLiteral("Document from ") + appName(app);
        away([fd, file, error, ticket, name] {
            QFile out(file);
            if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly, QFile::ReadOwner | QFile::WriteOwner)) {
                *error = out.errorString();
                return;
            }
            char buf[1 << 16];
            ssize_t n;
            while ((n = ::read(fd.fileDescriptor(), buf, sizeof buf)) > 0 || (n < 0 && errno == EINTR))
                if (n > 0 && out.write(buf, n) != n)
                    break;
            if (n < 0 || out.error() != QFile::NoError || !out.flush() || !out.size())
                *error = out.size() ? out.errorString() : QStringLiteral("The app sent an empty document.");
            out.close();
            if (!error->isEmpty() || ticket.isEmpty())
                return;
            const QString to = ticket.value(QStringLiteral("saveTo")).toString();
            if (to.isEmpty())
                *error = Cups::printNow(ticket.value(QStringLiteral("printer")).toString(), file, name, ticket.value(QStringLiteral("options")).toObject().toVariantMap(),
                                        ticket.value(QStringLiteral("how")).toObject().toVariantMap());
            else {
                // laid out as the preview showed it; as it came, {asIs} only reads it and writes it again
                QVariantMap how = ticket.value(QStringLiteral("how")).toObject().toVariantMap();
                if (how.isEmpty())
                    how.insert(QStringLiteral("asIs"), true);
                *error = Pages::arrange(file, to, how);
            }
        }, [this, call, handle, app, title, file, error, ticket, name] {
            if (!error->isEmpty() || !ticket.isEmpty()) {
                QFile::remove(file);
                if (!error->isEmpty())
                    tell(QStringLiteral("“%1” could not be printed").arg(name), *error);
                reply(call, error->isEmpty() ? 0 : 2);
                return;
            }
            // no dialog yet: now, with the pages to look at
            QProcess *p = dialog({{QStringLiteral("file"), file}, {QStringLiteral("temporary"), true}, {QStringLiteral("title"), name}, {QStringLiteral("app"), appName(app)}},
                                 [call, file](int code, const QJsonObject &) {
                QFile::remove(file);
                reply(call, code == 0 ? 0 : code == 1 ? 1 : 2);
            });
            new Request(handle.path(), p);
        });
        return 0;
    }
};

class Queue : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.shade.Print")
public slots:
    // a job of the "Shade" queue: its file (in spool(), ours from now on), its name, its options as `lp` writes them
    void Queued(const QString &path, const QString &title, const QString &options)
    {
        idle->start();
        const QString file = QDir::cleanPath(path);
        if (!file.startsWith(spool() + QLatin1Char('/')))
            return;
        dialog({{QStringLiteral("file"), file}, {QStringLiteral("temporary"), true}, {QStringLiteral("title"), title}, {QStringLiteral("jobOptions"), options}},
               [file](int, const QJsonObject &) { QFile::remove(file); });
    }
};

} // namespace

int Service::run(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("shade"));
    app.setApplicationName(QStringLiteral("shade-print"));

    // documents nobody came back for (a crash, a power cut)
    for (const QFileInfo &f : QDir(spool()).entryInfoList(QDir::Files))
        if (f.lastModified().daysTo(QDateTime::currentDateTime()) >= 1)
            QFile::remove(f.filePath());

    Portal portal;
    Queue queue;
    QTimer timer;
    idle = &timer;
    timer.setInterval(10 * 60 * 1000);
    QObject::connect(&timer, &QTimer::timeout, &app, [&portal] {
        if (!windows && !portal.waiting())
            QCoreApplication::quit();                  // the bus starts it again
    });
    timer.start();

    QDBusConnection bus = QDBusConnection::sessionBus();
    const bool a = bus.registerObject(QStringLiteral("/org/freedesktop/portal/desktop"), &portal, QDBusConnection::ExportAllSlots)
                && bus.registerService(QStringLiteral("org.freedesktop.impl.portal.desktop.shade.print"));
    const bool b = bus.registerObject(QStringLiteral("/org/shade/Print"), &queue, QDBusConnection::ExportAllSlots)
                && bus.registerService(QStringLiteral("org.shade.Print"));
    if (!a && !b) {
        qWarning("shade-print --service: the bus names are taken (%s)", qPrintable(bus.lastError().message()));
        return 1;
    }
    return app.exec();
}

#include "service.moc"
