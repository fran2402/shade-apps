#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    // libmpv draws with OpenGL into the scene
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-video", "shade-video");

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("Video Player: a player with subtitles, chapters and a queue"));
    args.addPositionalArgument(QStringLiteral("files"), QStringLiteral("Videos or URLs to play; the first plays, the rest are queued"), QStringLiteral("[files…]"));
    args.addHelpOption();
    args.process(app);

    QStringList files;
    for (const QString &a : args.positionalArguments()) {
        if (a.startsWith(QLatin1String("file:")))
            files << QUrl(a).toLocalFile();
        else if (a.contains(QLatin1String("://")))
            files << a;
        else
            files << QFileInfo(a).absoluteFilePath();
    }

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("startFiles"), files);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeVideo/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
