#include "shade.h"

#include "engine.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QLockFile>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QStandardPaths>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

// office/ui, whose panel controls are used here, also holds the way to the office engines: there is none here
extern "C" {
OfficeEngine *so_new(OfficeHear, void *) { return nullptr; }
void so_free(OfficeEngine *) {}
void so_ask(const OfficeEngine *, uint64_t, const char *, const char *) {}
}

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-encode", "shade-encode");
    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("Encoder: a queue that turns videos into other formats, with HandBrake and ffmpeg"));
    args.addPositionalArgument(QStringLiteral("files"), QStringLiteral("Videos, or folders and images of discs, to add to the queue"), QStringLiteral("[files…]"));
    const QCommandLineOption preset(QStringLiteral("preset"), QStringLiteral("Encode with this preset"), QStringLiteral("name"));
    const QCommandLineOption name(QStringLiteral("name"), QStringLiteral("Name of the new file, without its ending"), QStringLiteral("name"));
    const QCommandLineOption folder(QStringLiteral("folder"), QStringLiteral("Folder of the new file"), QStringLiteral("folder"));
    const QCommandLineOption subtitles(QStringLiteral("subtitles"), QStringLiteral("SRT file to add as a subtitle track"), QStringLiteral("file"));
    const QCommandLineOption start(QStringLiteral("start"), QStringLiteral("Start the queue"));
    const QCommandLineOption once(QStringLiteral("once"), QStringLiteral("Delete the source when it is encoded (only what Video Editor rendered)"));
    args.addOptions({preset, name, folder, subtitles, start, once});
    args.addHelpOption();
    args.process(app);
    const auto path = [](const QString &a) { return a.isEmpty() ? a : a.startsWith(QLatin1String("file:")) ? QUrl(a).toLocalFile() : QFileInfo(a).absoluteFilePath(); };
    QStringList files;
    for (const QString &a : args.positionalArguments())
        files << path(a);
    const QVariantMap wish{{QStringLiteral("files"), files}, {QStringLiteral("preset"), args.value(preset)}, {QStringLiteral("name"), args.value(name)},
        {QStringLiteral("folder"), path(args.value(folder))}, {QStringLiteral("subtitles"), path(args.value(subtitles))}, {QStringLiteral("start"), args.isSet(start)}, {QStringLiteral("once"), args.isSet(once)}};

    // one window has the queue: a later start hands its wish to that one and ends
    const QString at = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/shade-encode");
    QLocalServer server;
    {
        QLockFile lock(at + QStringLiteral(".lock"));
        lock.tryLock(5000);
        QLocalSocket other;
        other.connectToServer(at);
        if (other.waitForConnected(1000)) {
            other.write(QJsonDocument(QJsonObject::fromVariantMap(wish)).toJson(QJsonDocument::Compact));
            const bool sent = other.waitForBytesWritten(5000);
            other.disconnectFromServer();
            return sent ? 0 : 1;
        }
        QLocalServer::removeServer(at);
        server.setSocketOptions(QLocalServer::UserAccessOption);
        if (!server.listen(at))
            qWarning("other starts can't reach this window: %s", qPrintable(server.errorString()));
    }

    QQmlApplicationEngine engine;
    // another HandBrakeCLI than the one that is installed
    engine.rootContext()->setContextProperty(QStringLiteral("handBrakeAt"), qEnvironmentVariable("SHADE_HANDBRAKE"));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeEncode/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    QObject *window = engine.rootObjects().constFirst();
    const auto take = [window](const QVariantMap &w) { QMetaObject::invokeMethod(window, "take", Q_ARG(QVariant, QVariant(w))); };
    QObject::connect(&server, &QLocalServer::newConnection, window, [&server, window, take] {
        while (QLocalSocket *s = server.nextPendingConnection()) {
            const auto read = [s, take] {
                const QVariantMap w = QJsonDocument::fromJson(s->readAll()).object().toVariantMap();
                if (!w.isEmpty())
                    take(w);
                s->deleteLater();
            };
            if (s->state() == QLocalSocket::UnconnectedState)
                read();
            else
                QObject::connect(s, &QLocalSocket::disconnected, window, read);
        }
    });
    take(wish);
    Shade::screenshotHook(engine);
    return app.exec();
}
