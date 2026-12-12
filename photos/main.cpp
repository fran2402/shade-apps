#include "editor.h"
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
    Shade::init(app, "shade-photos", "shade-photos");

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("shade photos: look through a folder of pictures, and edit them"));
    args.addPositionalArgument(QStringLiteral("path"), QStringLiteral("A picture (its folder opens, at it) or a folder"), QStringLiteral("[path]"));
    args.addHelpOption();
    args.process(app);

    QString start = args.positionalArguments().value(0);
    if (start.startsWith(QLatin1String("file:")))
        start = QUrl(start).toLocalFile();
    else if (!start.isEmpty())
        start = QFileInfo(start).absoluteFilePath();

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("shadeedit"), new EditImages);
    engine.rootContext()->setContextProperty(QStringLiteral("startPath"), start);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadePhotos/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
