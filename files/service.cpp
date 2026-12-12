// `shade-files --service`: the D-Bus side, started by the bus when something asks for it.
//  · org.freedesktop.FileManager1: apps' "show in folder" / "open containing folder"
//  · org.freedesktop.impl.portal.FileChooser (as org.freedesktop.impl.portal.desktop.shade):
//    the open / save dialogs of apps that go through xdg-desktop-portal, answered by a
//    `shade-files --choose …` window (chooser.h).
// It quits after a while with nothing to do; the bus starts it again when needed.
#include "service.h"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QProcess>
#include <QTimer>
#include <QUrl>

static QTimer *idle;
static int busy = 0;                  // choosers open: no quitting under them

static void touch()
{
    idle->start();
}

static void launch(const QStringList &args, const QString &startupId)
{
    QProcess p;
    p.setProgram(QCoreApplication::applicationFilePath());
    p.setArguments(args);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    if (!startupId.isEmpty())
        env.insert(QStringLiteral("XDG_ACTIVATION_TOKEN"), startupId);   // so the window gets the focus
    p.setProcessEnvironment(env);
    p.startDetached();
}

static QString localPath(const QString &uri)
{
    const QUrl u(uri);
    return u.isLocalFile() ? u.toLocalFile() : u.scheme().isEmpty() ? uri : QString();
}

class FileManager1 : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.FileManager1")
public slots:
    void ShowFolders(const QStringList &uris, const QString &startupId)
    {
        touch();
        for (const QString &u : uris)
            if (const QString p = localPath(u); !p.isEmpty())
                launch({p}, startupId);
    }
    // a file: its folder, with it selected (shade-files does that for a file it's given)
    void ShowItems(const QStringList &uris, const QString &startupId)
    {
        touch();
        QStringList seen;
        for (const QString &u : uris) {
            const QString p = localPath(u);
            if (p.isEmpty() || seen.contains(QFileInfo(p).absolutePath()))
                continue;
            seen << QFileInfo(p).absolutePath();
            launch({p}, startupId);
        }
    }
    void ShowItemProperties(const QStringList &uris, const QString &startupId) { ShowItems(uris, startupId); }
};

// a(sa(us)): [(name, [(0 glob | 1 mime type, pattern)])] → [{name, globs}]
static QVariantMap readFilter(const QDBusArgument &arg)
{
    static const QMimeDatabase db;
    QString name;
    QStringList globs;
    arg.beginStructure();
    arg >> name;
    arg.beginArray();
    while (!arg.atEnd()) {
        uint kind = 0;
        QString pattern;
        arg.beginStructure();
        arg >> kind >> pattern;
        arg.endStructure();
        if (kind == 0)
            globs << pattern;
        else
            globs << db.mimeTypeForName(pattern).globPatterns();
    }
    arg.endArray();
    arg.endStructure();
    return {{QStringLiteral("name"), name}, {QStringLiteral("globs"), globs}};
}

static QVariantList readFilters(const QVariant &v)
{
    QVariantList out;
    if (!v.canConvert<QDBusArgument>())
        return out;
    const QDBusArgument arg = v.value<QDBusArgument>();
    arg.beginArray();
    while (!arg.atEnd())
        out << readFilter(arg);
    arg.endArray();
    return out;
}

static QString bytesPath(const QVariant &v)          // "ay", NUL-terminated
{
    QByteArray b;
    if (v.canConvert<QDBusArgument>())
        v.value<QDBusArgument>() >> b;
    else
        b = v.toByteArray();
    while (b.endsWith('\0'))
        b.chop(1);
    return QFile::decodeName(b);
}

class FileChooser : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.impl.portal.FileChooser")
public slots:
    uint OpenFile(const QDBusObjectPath &, const QString &, const QString &, const QString &title,
                  const QVariantMap &options, QVariantMap &)
    {
        const bool dir = options.value(QStringLiteral("directory")).toBool();
        QStringList args{QStringLiteral("--choose"), dir ? QStringLiteral("folder") : QStringLiteral("open")};
        if (options.value(QStringLiteral("multiple")).toBool())
            args << QStringLiteral("--multiple");
        common(args, title, options);
        if (const QString f = bytesPath(options.value(QStringLiteral("current_folder"))); !f.isEmpty())
            args << f;
        ask(args, {});
        return 0;
    }
    uint SaveFile(const QDBusObjectPath &, const QString &, const QString &, const QString &title,
                  const QVariantMap &options, QVariantMap &)
    {
        QStringList args{QStringLiteral("--choose"), QStringLiteral("save")};
        common(args, title, options);
        QString name = options.value(QStringLiteral("current_name")).toString();
        const QString file = bytesPath(options.value(QStringLiteral("current_file")));
        if (!file.isEmpty())
            name = QFileInfo(file).fileName();
        if (!name.isEmpty())
            args << QStringLiteral("--name") << name;
        if (const QString f = file.isEmpty() ? bytesPath(options.value(QStringLiteral("current_folder"))) : QFileInfo(file).absolutePath();
            !f.isEmpty())
            args << f;
        ask(args, {});
        return 0;
    }
    // several files at once: a folder for them, each keeps its name
    uint SaveFiles(const QDBusObjectPath &, const QString &, const QString &, const QString &title,
                   const QVariantMap &options, QVariantMap &)
    {
        QStringList args{QStringLiteral("--choose"), QStringLiteral("folder")};
        common(args, title, options);
        QStringList names;
        const QVariant files = options.value(QStringLiteral("files"));
        if (files.canConvert<QDBusArgument>()) {
            const QDBusArgument arg = files.value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                QByteArray b;
                arg >> b;
                while (b.endsWith('\0'))
                    b.chop(1);
                names << QFile::decodeName(b);
            }
            arg.endArray();
        }
        if (const QString f = bytesPath(options.value(QStringLiteral("current_folder"))); !f.isEmpty())
            args << f;
        ask(args, names);
        return 0;
    }

private:
    static void common(QStringList &args, const QString &title, const QVariantMap &options)
    {
        if (!title.isEmpty())
            args << QStringLiteral("--title") << title;
        if (const QString a = options.value(QStringLiteral("accept_label")).toString().remove(QLatin1Char('_')); !a.isEmpty())
            args << QStringLiteral("--accept") << a;
        const QVariantList filters = readFilters(options.value(QStringLiteral("filters")));
        if (!filters.isEmpty()) {
            args << QStringLiteral("--filters") << QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(filters)).toJson(QJsonDocument::Compact));
            const QVariant cur = options.value(QStringLiteral("current_filter"));
            if (cur.canConvert<QDBusArgument>()) {
                const QString name = readFilter(cur.value<QDBusArgument>()).value(QStringLiteral("name")).toString();
                for (int i = 0; i < filters.size(); ++i)
                    if (filters[i].toMap().value(QStringLiteral("name")).toString() == name)
                        args << QStringLiteral("--filter") << QString::number(i);
            }
        }
    }

    // the window's answer → the reply (0 chosen · 1 cancelled · 2 it went wrong)
    void ask(const QStringList &args, const QStringList &namesInFolder)
    {
        setDelayedReply(true);
        const QDBusMessage call = message();
        auto *p = new QProcess(this);
        p->setProgram(QCoreApplication::applicationFilePath());
        p->setArguments(args);
        p->setStandardInputFile(QProcess::nullDevice());
        p->setProcessChannelMode(QProcess::SeparateChannels);
        ++busy;
        idle->stop();
        auto reply = [call, p](uint code, const QStringList &uris) {
            QVariantMap results;
            if (code == 0)
                results.insert(QStringLiteral("uris"), uris);
            QDBusConnection::sessionBus().send(call.createReply(QVariantList{QVariant::fromValue(code), results}));
            p->deleteLater();
            if (--busy == 0)
                touch();
        };
        connect(p, &QProcess::finished, this, [p, reply, namesInFolder](int code, QProcess::ExitStatus status) {
            if (status != QProcess::NormalExit || code != 0) {
                reply(status == QProcess::NormalExit && code == 1 ? 1 : 2, {});
                return;
            }
            const QJsonObject o = QJsonDocument::fromJson(p->readAllStandardOutput().trimmed()).object();
            QStringList uris;
            for (const QJsonValue &v : o.value(QStringLiteral("paths")).toArray()) {
                if (namesInFolder.isEmpty())
                    uris << QUrl::fromLocalFile(v.toString()).toString(QUrl::FullyEncoded);
                else
                    for (const QString &n : namesInFolder)
                        uris << QUrl::fromLocalFile(QDir(v.toString()).filePath(n)).toString(QUrl::FullyEncoded);
            }
            reply(uris.isEmpty() ? 1 : 0, uris);
        });
        connect(p, &QProcess::errorOccurred, this, [reply](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart)
                reply(2, {});
        });
        p->start();
    }
};

int Service::run(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("shade"));
    app.setApplicationName(QStringLiteral("shade-files"));
    idle = new QTimer(&app);
    idle->setSingleShot(true);
    idle->setInterval(10 * 60 * 1000);
    QObject::connect(idle, &QTimer::timeout, &app, [] { if (busy == 0) QCoreApplication::quit(); });
    touch();

    QDBusConnection bus = QDBusConnection::sessionBus();
    FileManager1 fm;
    FileChooser chooser;
    bool any = false;
    if (bus.registerObject(QStringLiteral("/org/freedesktop/FileManager1"), &fm, QDBusConnection::ExportAllSlots)
        && bus.registerService(QStringLiteral("org.freedesktop.FileManager1")))
        any = true;
    if (bus.registerObject(QStringLiteral("/org/freedesktop/portal/desktop"), &chooser, QDBusConnection::ExportAllSlots)
        && bus.registerService(QStringLiteral("org.freedesktop.impl.portal.desktop.shade")))
        any = true;
    if (!any) {
        qWarning("shade-files --service: the bus names are taken (%s)", qPrintable(bus.lastError().message()));
        return 1;
    }
    return app.exec();
}

#include "service.moc"
