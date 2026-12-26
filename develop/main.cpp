#include "develop.h"
#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-develop", "shade-develop");

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("Develop: edit raw photos without changing the originals"));
    args.addPositionalArgument(QStringLiteral("path"), QStringLiteral("A photo (its folder opens, at it) or a folder"), QStringLiteral("[path]"));
    args.addHelpOption();
    args.process(app);

    QString start = args.positionalArguments().value(0);
    if (start.startsWith(QLatin1String("file:")))
        start = QUrl(start).toLocalFile();
    else if (!start.isEmpty())
        start = QFileInfo(start).absoluteFilePath();

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("developthumb"), new Thumbs);
    engine.addImageProvider(QStringLiteral("developpreset"), new Glimpses);
    engine.rootContext()->setContextProperty(QStringLiteral("startPath"), start);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeDevelop/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
