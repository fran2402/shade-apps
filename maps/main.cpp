#include "net.h"
#include "shade.h"
#include "webprofile.h"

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
#include <QUrlQuery>
#include <QVariantMap>
#include <QQuickWindow>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)

// "45.81,15.98", geo:45.81,15.98?z=14 or geo:0,0?q=45.81,15.98(Name) → { lat, lon, zoom, name }
static QVariantMap parsePlace(const QString &text, QString *query)
{
    QString t = text.trimmed();
    QString name;
    int zoom = 0;
    if (t.startsWith(QLatin1String("geo:"))) {
        const int q = t.indexOf(QLatin1Char('?'));
        if (q >= 0) {
            const QUrlQuery params(t.mid(q + 1));
            zoom = params.queryItemValue(QStringLiteral("z")).toInt();
            const QString qv = params.queryItemValue(QStringLiteral("q"), QUrl::FullyDecoded);
            t = t.left(q);
            if (!qv.isEmpty()) {
                static const QRegularExpression named(QStringLiteral("^\\s*(-?[\\d.]+)\\s*,\\s*(-?[\\d.]+)\\s*(?:\\((.*)\\))?"));
                const auto m = named.match(qv);
                if (m.hasMatch()) { t = m.captured(1) + QLatin1Char(',') + m.captured(2); name = m.captured(3); }
                else if (t == QLatin1String("geo:0,0")) { *query = qv; return {}; }
            }
        }
        t = t.mid(4);
    }
    static const QRegularExpression re(QStringLiteral("^(-?\\d+(?:\\.\\d+)?)\\s*,\\s*(-?\\d+(?:\\.\\d+)?)"));
    const auto m = re.match(t);
    if (!m.hasMatch()) { *query = text.trimmed(); return {}; }
    const double lat = m.captured(1).toDouble(), lon = m.captured(2).toDouble();
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) { *query = text.trimmed(); return {}; }
    QVariantMap p { { QStringLiteral("lat"), lat }, { QStringLiteral("lon"), lon },
                    { QStringLiteral("name"), name.isEmpty() ? QStringLiteral("%1, %2").arg(lat, 0, 'f', 5).arg(lon, 0, 'f', 5) : name } };
    if (zoom > 0)
        p.insert(QStringLiteral("zoom"), zoom);
    return p;
}

int main(int argc, char *argv[])
{
    QtWebEngineQuick::initialize();          // the map is MapLibre in Chromium: before the app
    // OpenGL, not Vulkan: on Vulkan, Chromium's surface comes out black
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QGuiApplication app(argc, argv);
    app.setApplicationVersion(QStringLiteral("0.1"));
    Shade::init(app, "shade-maps", "shade-maps");
    Shade::webProfile("shade-maps");     // a disk cache for the map's tiles, fonts and style

    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("shade maps: a vector map of OpenStreetMap with layers, search, places and directions"));
    args.addPositionalArgument(QStringLiteral("place"), QStringLiteral("lat,lon, a geo: URI, or something to search for"), QStringLiteral("[place]"));
    args.addHelpOption();
    args.process(app);

    QString query;
    const QString arg = args.positionalArguments().join(QLatin1Char(' '));
    const QVariantMap start = arg.isEmpty() ? QVariantMap() : parsePlace(arg, &query);

    QVariantMap home;
    QFile f(QDir::homePath() + QStringLiteral("/.cache/shade/place.json"));
    if (f.open(QIODevice::ReadOnly))
        home = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();

    QQmlApplicationEngine engine;
    Shade::network(engine, "shade-maps");
    engine.rootContext()->setContextProperty(QStringLiteral("homePlace"), home);
    engine.rootContext()->setContextProperty(QStringLiteral("startPlace"), start);
    engine.rootContext()->setContextProperty(QStringLiteral("startQuery"), query);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/ShadeMaps/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    Shade::screenshotHook(engine);
    return app.exec();
}
