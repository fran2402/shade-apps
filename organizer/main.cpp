#include "shade.h"

#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusReply>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QUrl>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

static const char *Service = "org.shade.Organizer";

// One window: a second start hands its request to the first (Handle) and leaves.
class Remote : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.shade.Organizer")
public:
    QObject *window = nullptr;
public slots:
    Q_SCRIPTABLE void Handle(const QVariantMap &request)
    {
        if (window)
            QMetaObject::invokeMethod(window, "handle", Q_ARG(QVariant, QVariant(request)));
    }
};

int main(int argc, char *argv[])
{
    // Chromium composites the mail pages in software: through the GPU, a page's frame now and then
    // never reached Qt Quick and the message stayed a black box (text mail is tiny; nothing is lost)
    if (!qEnvironmentVariableIsSet("QTWEBENGINE_CHROMIUM_FLAGS"))
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS", "--disable-gpu-compositing");
    QtWebEngineQuick::initialize();          // the reader shows mail through Chromium: before the app
    // OpenGL, not Vulkan: on Vulkan, Chromium draws a transparent page (plain-text mail) black
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-organizer", "shade-organizer");

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("Organizer: mail, calendar and tasks on one page"));
    args.addPositionalArgument(QStringLiteral("target"), QStringLiteral("A mailto: link to write to, or an .ics file / webcal: link for the calendar"),
                               QStringLiteral("[mailto:…|file.ics]"));
    QCommandLineOption mail(QStringLiteral("mail"), QStringLiteral("Show the mail"));
    QCommandLineOption calendar(QStringLiteral("calendar"), QStringLiteral("Show the calendar"));
    QCommandLineOption message(QStringLiteral("message"), QStringLiteral("Open this message of an inbox"), QStringLiteral("account:uid"));
    args.addOptions({mail, calendar, message});
    args.addHelpOption();
    args.process(app);

    QVariantMap request;
    if (args.isSet(mail))
        request[QStringLiteral("view")] = QStringLiteral("mail");
    if (args.isSet(calendar))
        request[QStringLiteral("view")] = QStringLiteral("calendar");
    if (args.isSet(message))
        request[QStringLiteral("message")] = args.value(message);
    QString target = args.positionalArguments().value(0);
    if (!target.isEmpty() && !target.contains(QLatin1Char(':')) && QFileInfo::exists(target))
        target = QFileInfo(target).absoluteFilePath();
    if (!target.isEmpty())
        request[QStringLiteral("target")] = target;

    QDBusConnection bus = QDBusConnection::sessionBus();
    const bool dev = !qEnvironmentVariableIsEmpty("SHADE_SHOT");      // screenshots run beside the real one
    if (!dev && bus.isConnected() && !bus.registerService(QString::fromLatin1(Service))) {
        QDBusInterface first(QString::fromLatin1(Service), QStringLiteral("/"), QString::fromLatin1(Service), bus);
        QDBusReply<void> r = first.call(QStringLiteral("Handle"), request);
        if (r.isValid())
            return 0;
        // the name is held but nobody answers: carry on as a window of our own
    }

    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeOrganizer/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;

    Remote remote;
    remote.window = engine.rootObjects().first();
    bus.registerObject(QStringLiteral("/"), &remote, QDBusConnection::ExportScriptableSlots);
    if (!request.isEmpty())
        QMetaObject::invokeMethod(remote.window, "handle", Qt::QueuedConnection, Q_ARG(QVariant, QVariant(request)));

    Shade::screenshotHook(engine);
    return app.exec();
}

#include "main.moc"
