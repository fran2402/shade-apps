#include "chooser.h"
#include "service.h"
#include "shade.h"
#include "thumbs.h"

#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

int main(int argc, char *argv[])
{
    for (int i = 1; i < argc; ++i)
        if (qstrcmp(argv[i], "--service") == 0)
            return Service::run(argc, argv);
    bool choosing = false;
    for (int i = 1; i < argc; ++i)
        choosing |= qstrcmp(argv[i], "--choose") == 0;

    QGuiApplication app(argc, argv);
    // a chooser has its own app id: the compositor can float it like a dialog
    Shade::init(app, "shade-files", choosing ? "shade-files-chooser" : "shade-files");

    QCommandLineParser args;
    args.addPositionalArgument(QStringLiteral("folder"), QStringLiteral("Folder to open (a file: its folder, with it selected)"));
    args.addHelpOption();
    const QCommandLineOption service(QStringLiteral("service"), QStringLiteral("Serve FileManager1 and the file chooser portal on D-Bus"));
    const QCommandLineOption choose(QStringLiteral("choose"), QStringLiteral("Be a file chooser: open, folder or save. Prints {\"paths\": [...]} on stdout"), QStringLiteral("what"));
    const QCommandLineOption multiple(QStringLiteral("multiple"), QStringLiteral("Choosing: more than one file"));
    const QCommandLineOption title(QStringLiteral("title"), QStringLiteral("Choosing: the window's title"), QStringLiteral("text"));
    const QCommandLineOption accept(QStringLiteral("accept"), QStringLiteral("Choosing: the button's word"), QStringLiteral("text"));
    const QCommandLineOption name(QStringLiteral("name"), QStringLiteral("Saving: the suggested name"), QStringLiteral("name"));
    const QCommandLineOption filters(QStringLiteral("filters"), QStringLiteral("Choosing: [{\"name\", \"globs\": [...]}]"), QStringLiteral("json"));
    const QCommandLineOption filter(QStringLiteral("filter"), QStringLiteral("Choosing: the filter to start with"), QStringLiteral("index"));
    args.addOptions({service, choose, multiple, title, accept, name, filters, filter});
    args.process(app);

    Chooser chooser;
    if (args.isSet(choose)) {
        chooser.m_mode = args.value(choose);
        if (chooser.m_mode != QLatin1String("open") && chooser.m_mode != QLatin1String("folder") && chooser.m_mode != QLatin1String("save"))
            chooser.m_mode = QStringLiteral("open");
        chooser.m_multiple = args.isSet(multiple);
        chooser.m_title = args.value(title);
        chooser.m_accept = args.value(accept);
        chooser.m_name = args.value(name);
        chooser.m_filters = QJsonDocument::fromJson(args.value(filters).toUtf8()).array().toVariantList();
        chooser.m_filter = qBound(0, args.value(filter).toInt(), qMax(0, int(chooser.m_filters.size()) - 1));
    }
    QString start = args.positionalArguments().value(0);
    if (start.startsWith(QLatin1String("file:")))
        start = QUrl(start).toLocalFile();

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("thumb"), new ThumbProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("startPath"),
                                             start.isEmpty() ? QString() : QFileInfo(start).absoluteFilePath());
    engine.rootContext()->setContextProperty(QStringLiteral("homePath"), QDir::homePath());
    engine.rootContext()->setContextProperty(QStringLiteral("chooser"), &chooser);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeFiles/Main.qml")));
    Shade::screenshotHook(engine);
    return app.exec();
}
