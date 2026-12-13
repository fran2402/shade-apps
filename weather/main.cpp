#include "net.h"
#include "shade.h"
#include "webprofile.h"
#include "tileproxy.h"

#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QRegularExpression>
#include <QUrl>
#include <QVariantMap>
#include <QQuickWindow>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

// "45.81,15.98" or geo:45.81,15.98 → { lat, lon }
static QVariantMap parsePlace(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("^(?:geo:)?\\s*(-?\\d+(?:\\.\\d+)?)\\s*,\\s*(-?\\d+(?:\\.\\d+)?)"));
    const auto m = re.match(text.trimmed());
    if (!m.hasMatch())
        return {};
    const double lat = m.captured(1).toDouble(), lon = m.captured(2).toDouble();
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180)
        return {};
    return { { QStringLiteral("lat"), lat }, { QStringLiteral("lon"), lon },
             { QStringLiteral("name"), QStringLiteral("%1, %2").arg(lat, 0, 'f', 3).arg(lon, 0, 'f', 3) } };
}

int main(int argc, char *argv[])
{
    TileProxy::registerScheme();
    QtWebEngineQuick::initialize();          // the weather map is MapLibre in Chromium: before the app
    // OpenGL, not Vulkan: on Vulkan, Chromium's surface comes out black
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QGuiApplication app(argc, argv);
    app.setApplicationVersion(QStringLiteral("0.1"));
    Shade::init(app, "shade-weather", "shade-weather");
    Shade::webProfile("shade-weather");     // a disk cache for the map's tiles, fonts and style

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("shade weather: the forecast, the radar and the sky in detail"));
    args.addPositionalArgument(QStringLiteral("place"), QStringLiteral("lat,lon, a geo: URI or a place name to look up"), QStringLiteral("[place]"));
    args.addHelpOption();
    args.process(app);

    const QString arg = args.positionalArguments().join(QLatin1Char(' '));
    QVariantMap start = parsePlace(arg);
    const QString query = start.isEmpty() ? arg : QString();

    // the shell's weather keeps where you are in ~/.cache/shade/place.json
    QVariantMap home;
    QFile f(QDir::homePath() + QStringLiteral("/.cache/shade/place.json"));
    if (f.open(QIODevice::ReadOnly))
        home = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();

    TileProxy::install();
    QQmlApplicationEngine engine;
    Shade::network(engine, "shade-weather");
    engine.rootContext()->setContextProperty(QStringLiteral("homePlace"), home);
    engine.rootContext()->setContextProperty(QStringLiteral("startPlace"), start);
    engine.rootContext()->setContextProperty(QStringLiteral("startQuery"), query);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeWeather/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
