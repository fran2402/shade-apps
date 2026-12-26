#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-edit", "shade-edit");

    QCommandLineParser args;
    args.addPositionalArgument(QStringLiteral("files"), QStringLiteral("Text files to open, each in its own window"), QStringLiteral("[files…]"));
    const QCommandLineOption blank(QStringLiteral("new"), QStringLiteral("An empty window, without the unsaved text of the last one"));
    const QCommandLineOption draft(QStringLiteral("draft"), QStringLiteral("Unsaved text to bring back"), QStringLiteral("id"));
    args.addOptions({blank, draft});
    args.addHelpOption();
    args.process(app);

    const QStringList files = args.positionalArguments();
    for (const QString &other : files.mid(1))
        QProcess::startDetached(QCoreApplication::applicationFilePath(), {QStringLiteral("--"), QFileInfo(other).absoluteFilePath()});

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("startFile"),
        files.isEmpty() ? QUrl() : QUrl::fromLocalFile(QFileInfo(files.first()).absoluteFilePath()));
    engine.rootContext()->setContextProperty(QStringLiteral("startBlank"), args.isSet(blank));
    engine.rootContext()->setContextProperty(QStringLiteral("startDraft"), args.value(draft));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeEdit/Main.qml")));
    Shade::screenshotHook(engine);
    return app.exec();
}
