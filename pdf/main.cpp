#include "pageprovider.h"
#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-pdf", "shade-pdf");

    QCommandLineParser args;
    args.addPositionalArgument(QStringLiteral("file"), QStringLiteral("Document to open"));
    args.addHelpOption();
    args.process(app);
    const QString file = args.positionalArguments().value(0);

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("page"), new PageProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("startFile"),
                                             file.isEmpty() ? QString() : QFileInfo(file).absoluteFilePath());
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadePdf/Main.qml")));
    Shade::screenshotHook(engine);
    return app.exec();
}
