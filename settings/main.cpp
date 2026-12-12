#include "shade.h"

#include <QCommandLineParser>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-settings", "shade-settings");

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("shade settings"));
    args.addPositionalArgument(QStringLiteral("page"),
        QStringLiteral("Page to open: appearance, lock, notify, accounts, display, workspaces, keyboard, mouse, "
                       "network, sound, phone, power, apps, storage, updates, about"));
    args.addHelpOption();
    args.process(app);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("startPage"), args.positionalArguments().value(0));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeSettings/Main.qml")));
    Shade::screenshotHook(engine);
    return app.exec();
}
