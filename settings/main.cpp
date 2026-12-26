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
    args.setApplicationDescription(QStringLiteral("Settings"));
    args.addPositionalArgument(QStringLiteral("page"),
        QStringLiteral("Page to open: wall, glass, type, motion, bars, display, keyboard, mouse, power, notify "
                       "(old names: appearance, lock, idle, workspaces, windows)"));
    args.addHelpOption();
    args.process(app);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("startPage"), args.positionalArguments().value(0));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeSettings/Main.qml")));
    // Development aid: SHADE_SETTINGS_TEST=/path/test.qml loads that file too, in the same engine,
    // so it can `import ShadeSettings`, drive the pages (Ui.win) and check what they write.
    if (qEnvironmentVariableIsSet("SHADE_SETTINGS_TEST"))
        engine.load(QUrl::fromLocalFile(qEnvironmentVariable("SHADE_SETTINGS_TEST")));
    Shade::screenshotHook(engine);
    return app.exec();
}
