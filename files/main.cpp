#include "chooser.h"
#include "shade.h"
#include "thumbs.h"

#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSocketNotifier>
#include <QTimer>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>
#include <unistd.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

// shade-files-window: one window, a process of its own. Run by the service (service.cpp) as
// `--spare`: it builds the window, then waits for one line on stdin, {"args": […], "token": "…"}:
// the command line it turns out to have, and the activation token.

// the command line → what the chooser is asked for (if it is one), and the folder to open
static QString readArgs(const QStringList &arguments, Chooser &chooser)
{
    QCommandLineParser args;
    args.addPositionalArgument(QStringLiteral("folder"), QStringLiteral("Folder to open (a file: its folder, with it selected)"));
    args.addHelpOption();
    const QCommandLineOption choose(QStringLiteral("choose"), QStringLiteral("Be a file chooser: open, folder or save. Prints {\"paths\": [...]} on stdout"), QStringLiteral("what"));
    const QCommandLineOption multiple(QStringLiteral("multiple"), QStringLiteral("Choosing: more than one file"));
    const QCommandLineOption title(QStringLiteral("title"), QStringLiteral("Choosing: the window's title"), QStringLiteral("text"));
    const QCommandLineOption accept(QStringLiteral("accept"), QStringLiteral("Choosing: the button's word"), QStringLiteral("text"));
    const QCommandLineOption name(QStringLiteral("name"), QStringLiteral("Saving: the suggested name"), QStringLiteral("name"));
    const QCommandLineOption filters(QStringLiteral("filters"), QStringLiteral("Choosing: [{\"name\", \"globs\": [...]}]"), QStringLiteral("json"));
    const QCommandLineOption filter(QStringLiteral("filter"), QStringLiteral("Choosing: the filter to start with"), QStringLiteral("index"));
    args.addOptions({choose, multiple, title, accept, name, filters, filter});
    args.process(arguments);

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
        // its own app id: the compositor can float it like a dialog
        QGuiApplication::setDesktopFileName(QStringLiteral("shade-files-chooser"));
        emit chooser.asked();
        emit chooser.filterChanged();
    }
    QString start = args.positionalArguments().value(0);
    if (start.startsWith(QLatin1String("file:")))
        start = QUrl(start).toLocalFile();
    return start.isEmpty() ? QString() : QDir::cleanPath(QFileInfo(start).absoluteFilePath());
}

int main(int argc, char *argv[])
{
    const bool spare = argc == 2 && qstrcmp(argv[1], "--spare") == 0;
    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-files", "shade-files");

    Chooser chooser;
    const QString start = spare ? QString() : readArgs(app.arguments(), chooser);

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("thumb"), new ThumbProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("homePath"), QDir::homePath());
    engine.rootContext()->setContextProperty(QStringLiteral("chooser"), &chooser);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeFiles/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    QObject *window = engine.rootObjects().constFirst();
    auto begin = [window](const QString &path) { QMetaObject::invokeMethod(window, "begin", Q_ARG(QVariant, path)); };

    QSocketNotifier request(STDIN_FILENO, QSocketNotifier::Read);
    request.setEnabled(spare);
    QByteArray line;
    QObject::connect(&request, &QSocketNotifier::activated, &app, [&] {
        char buf[4096];
        const ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
        if (n <= 0) {                                 // not needed any more
            QCoreApplication::quit();
            return;
        }
        line.append(buf, n);
        if (!line.endsWith('\n'))
            return;
        request.setEnabled(false);
        const QJsonObject o = QJsonDocument::fromJson(line).object();
        if (const QString token = o.value(QStringLiteral("token")).toString(); !token.isEmpty())
            qputenv("XDG_ACTIVATION_TOKEN", token.toUtf8());        // so the window gets the focus
        const QString path = readArgs(QStringList{app.arguments().constFirst()} + o.value(QStringLiteral("args")).toVariant().toStringList(), chooser);
        // stdout is the service's, for a chooser's answer: apps started from here mustn't write to it
        if (chooser.m_mode.isEmpty())
            dup2(STDERR_FILENO, STDOUT_FILENO);
        begin(path);
    });

    if (spare) {
        QMetaObject::invokeMethod(window, "prepare");
        // draw it once, unseen: the graphics driver, fonts, icons and layout are then ready too
        QTimer::singleShot(300, window, [window, &request] {
            if (request.isEnabled())
                qobject_cast<QQuickWindow *>(window)->grabWindow();
        });
    } else
        begin(start);
    Shade::screenshotHook(engine);
    return app.exec();
}
