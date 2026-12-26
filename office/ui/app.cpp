#include "app.h"
#include "office.h"
#include "shade.h"

#include <QCommandLineParser>
#include <QFileInfo>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>

int runOffice(int argc, char *argv[], const OfficeApp &what)
{
    QGuiApplication app(argc, argv);
    Shade::init(app, what.name, what.name);
    size_t len = 0;
    for (size_t i = 0; what.font; ++i) {
        const unsigned char *f = what.font(i, &len);
        if (!f)
            break;
        QFontDatabase::addApplicationFontFromData(QByteArray::fromRawData(reinterpret_cast<const char *>(f), qsizetype(len)));
    }

    QCommandLineParser args;
    args.setApplicationDescription(QString::fromUtf8(what.about));
    args.addPositionalArgument(QStringLiteral("file"), QStringLiteral("What to open; nothing: a new one"), QStringLiteral("[file]"));
    args.addHelpOption();
    args.process(app);

    QString start = args.positionalArguments().value(0);
    if (start.startsWith(QLatin1String("file:")))
        start = QUrl(start).toLocalFile();
    else if (!start.isEmpty())
        start = QFileInfo(start).absoluteFilePath();

    Office office(what.keys);
    QQmlApplicationEngine engine;       // (goes first: the window lets go of its pictures while the document is there)
    engine.rootContext()->setContextProperty(QStringLiteral("office"), &office);
    QQmlEngine::setContextForObject(&office, engine.rootContext());        // what it answers with is called there
    engine.rootContext()->setContextProperty(QStringLiteral("startPath"), start);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/%1/Main.qml").arg(QLatin1String(what.uri))));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
