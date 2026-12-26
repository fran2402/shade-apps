// `shade-files --service`: the D-Bus side, started by the bus when something asks for it.
//  · org.shade.Files: `shade-files [folder]` itself (launcher.cpp)
//  · org.freedesktop.FileManager1: apps' "show in folder" / "open containing folder"
//  · org.freedesktop.impl.portal.FileChooser (as org.freedesktop.impl.portal.desktop.shade):
//    the open / save dialogs of apps that go through xdg-desktop-portal, answered by a
//    `--choose …` window (chooser.h).
// Building a window takes most of a second, so the next one always stands ready: a
// `shade-files-window --spare`, built but not shown, told on stdin what to open. It stays for the
// session: the windows are its children, each still a process of its own.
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
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QProcess>
#include <QSettings>
#include <QTimer>
#include <QUrl>
#include <utility>

static QProcess *spare = nullptr;      // the window standing ready

QString Service::windowProgram()
{
    return QCoreApplication::applicationDirPath() + QStringLiteral("/shade-files-window");
}

static QProcess *startWindow()
{
    auto *p = new QProcess;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    // these belong to whatever started the service: a window would open on that workspace
    for (const char *v : {"HL_INITIAL_WORKSPACE_TOKEN", "XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID"})
        env.remove(QString::fromLatin1(v));
    p->setProcessEnvironment(env);
    p->setProgram(Service::windowProgram());
    p->setArguments({QStringLiteral("--spare")});
    p->setProcessChannelMode(QProcess::ForwardedErrorChannel);
    auto gone = [p] {
        if (spare == p)
            spare = nullptr;           // the next request starts another
        p->deleteLater();
    };
    QObject::connect(p, &QProcess::finished, p, gone);
    QObject::connect(p, &QProcess::errorOccurred, p, [gone](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            gone();
    });
    p->start();
    return p;
}

static void stock()
{
    if (!spare)
        spare = startWindow();
}

// a window for these arguments (main.cpp reads them like a command line's)
static QProcess *launch(const QStringList &args, const QString &startupId)
{
    QProcess *p = spare ? std::exchange(spare, nullptr) : startWindow();
    const QJsonObject request{{QStringLiteral("args"), QJsonArray::fromStringList(args)}, {QStringLiteral("token"), startupId}};
    p->write(QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n');
    p->closeWriteChannel();
    QTimer::singleShot(700, qApp, stock);      // once this one has come up
    return p;
}

// the spare was built with the old program, or the old font and scale (Settings → Appearance)
static void watchForStale(QObject *parent)
{
    auto *watch = new QFileSystemWatcher(parent);
    auto *settle = new QTimer(parent);
    settle->setSingleShot(true);
    settle->setInterval(1000);
    auto files = [] {
        return QStringList{Service::windowProgram(), QSettings(QStringLiteral("shade"), QStringLiteral("shade-apps")).fileName()};
    };
    auto look = [watch, files] {               // replaced files have to be watched again
        for (const QString &f : files())
            if (QFileInfo::exists(f) && !watch->files().contains(f))
                watch->addPath(f);
    };
    look();
    QObject::connect(watch, &QFileSystemWatcher::fileChanged, settle, qOverload<>(&QTimer::start));
    QObject::connect(settle, &QTimer::timeout, parent, [look] {
        look();
        if (QProcess *old = std::exchange(spare, nullptr))
            old->closeWriteChannel();          // end of its stdin: it quits
        stock();
    });
}

static QString localPath(const QString &uri)
{
    const QUrl u(uri);
    return u.isLocalFile() ? u.toLocalFile() : u.scheme().isEmpty() ? uri : QString();
}

class Files : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.shade.Files")
public slots:
    // a folder, a file (its folder, with it selected) or "" (the last folder)
    void Open(const QString &path, const QString &startupId)
    {
        launch(path.isEmpty() ? QStringList() : QStringList{path}, startupId);
    }
};

class FileManager1 : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.FileManager1")
public slots:
    void ShowFolders(const QStringList &uris, const QString &startupId)
    {
        for (const QString &u : uris)
            if (const QString p = localPath(u); !p.isEmpty())
                launch({p}, startupId);
    }
    // a file: its folder, with it selected (shade-files does that for a file it's given)
    void ShowItems(const QStringList &uris, const QString &startupId)
    {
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
        QProcess *p = launch(args, {});
        auto reply = [call](uint code, const QStringList &uris) {
            QVariantMap results;
            if (code == 0)
                results.insert(QStringLiteral("uris"), uris);
            QDBusConnection::sessionBus().send(call.createReply(QVariantList{QVariant::fromValue(code), results}));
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
    }
};

int Service::run(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("shade"));
    app.setApplicationName(QStringLiteral("shade-files"));

    QDBusConnection bus = QDBusConnection::sessionBus();
    Files files;
    FileManager1 fm;
    FileChooser chooser;
    bool any = false;
    if (bus.registerObject(QStringLiteral("/org/freedesktop/FileManager1"), &fm, QDBusConnection::ExportAllSlots)
        && bus.registerObject(QStringLiteral("/org/shade/Files"), &files, QDBusConnection::ExportAllSlots)
        && bus.registerService(QStringLiteral("org.freedesktop.FileManager1")))
        any = true;
    if (bus.registerObject(QStringLiteral("/org/freedesktop/portal/desktop"), &chooser, QDBusConnection::ExportAllSlots)
        && bus.registerService(QStringLiteral("org.freedesktop.impl.portal.desktop.shade")))
        any = true;
    if (!any) {
        qWarning("shade-files --service: the bus names are taken (%s)", qPrintable(bus.lastError().message()));
        return 1;
    }
    watchForStale(&app);
    stock();
    return app.exec();
}

#include "service.moc"
