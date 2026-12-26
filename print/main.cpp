#include "ask.h"
#include "cups.h"
#include "pages.h"
#include "service.h"
#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QStandardPaths>
#include <QUrl>
#include <QtQml/qqmlextensionplugin.h>
#include <cups/cups.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

// shade-print                the printers: what they are doing, adding one, how each prints
// shade-print FILE           the print dialog for a document
// shade-print --service      the print dialog of the other apps (service.cpp)
// shade-print --ask          one such dialog, the question as JSON on stdin

// "copies=2 sides=two-sided-long-edge …" as a CUPS job carries it
static QVariantMap jobOptions(const QString &text)
{
    cups_option_t *o = nullptr;
    const int n = cupsParseOptions(text.toUtf8().constData(), 0, &o);
    QVariantMap m;
    for (int i = 0; i < n; ++i)
        m.insert(QString::fromUtf8(o[i].name), QString::fromUtf8(o[i].value));
    cupsFreeOptions(n, o);
    return m;
}

int main(int argc, char *argv[])
{
    for (int i = 1; i < argc; ++i)
        if (qstrcmp(argv[i], "--service") == 0)
            return Service::run(argc, argv);

    QGuiApplication app(argc, argv);
    Shade::init(app, "shade-print", "shade-print");

    QCommandLineParser args;
    args.addPositionalArgument(QStringLiteral("file"), QStringLiteral("Document to print (without one: the printers)"));
    const QCommandLineOption title(QStringLiteral("title"), QStringLiteral("What to call the document"), QStringLiteral("text"));
    const QCommandLineOption asked(QStringLiteral("ask"), QStringLiteral("Ask what stdin says (JSON), for the service"));
    const QCommandLineOption temporary(QStringLiteral("temporary"), QStringLiteral("Remove the file afterwards"));
    args.addOptions({title, asked, temporary});
    args.addHelpOption();
    args.process(app);

    Ask ask;
    if (args.isSet(asked)) {
        QFile in;
        (void)in.open(stdin, QIODevice::ReadOnly);
        const QVariantMap q = QJsonDocument::fromJson(in.readAll()).object().toVariantMap();
        ask.prepare = q.value(QStringLiteral("prepare")).toBool();
        ask.file = q.value(QStringLiteral("file")).toString();
        ask.temporary = q.value(QStringLiteral("temporary")).toBool();
        ask.title = q.value(QStringLiteral("title")).toString();
        ask.app = q.value(QStringLiteral("app")).toString();
        ask.settings = q.value(QStringLiteral("settings")).toMap();
        ask.pageSetup = q.value(QStringLiteral("pageSetup")).toMap();
        ask.options = q.value(QStringLiteral("options")).toMap();
        if (const QString o = q.value(QStringLiteral("jobOptions")).toString(); !o.isEmpty())
            ask.options.insert(QStringLiteral("job"), jobOptions(o));
        if (!ask.active())
            return 2;
    } else if (QString f = args.positionalArguments().value(0); !f.isEmpty()) {
        if (f.startsWith(QLatin1String("file:")))
            f = QUrl(f).toLocalFile();
        const QFileInfo i(f);
        if (!i.isReadable() || !i.isFile()) {
            std::fprintf(stderr, "shade-print: can't read %s\n", qPrintable(f));
            return 2;
        }
        ask.file = i.absoluteFilePath();
        ask.title = args.isSet(title) ? args.value(title) : i.fileName();
        ask.temporary = args.isSet(temporary);
    }
    if (ask.active())
        QGuiApplication::setDesktopFileName(QStringLiteral("shade-print-dialog"));    // the compositor floats it

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("leaf"), new LeafProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("ask"), &ask);
    engine.rootContext()->setContextProperty(QStringLiteral("setupScript"),
        QFileInfo(QCoreApplication::applicationDirPath() + QStringLiteral("/../share/shade-print/setup.py")).absoluteFilePath());
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(2); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(ask.active() ? QStringLiteral("qrc:/ShadePrint/Dialog.qml") : QStringLiteral("qrc:/ShadePrint/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 2;
    Shade::screenshotHook(engine);
    return app.exec();
}
