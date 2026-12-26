#include "shade.h"

#include <QFontDatabase>
#include <QGuiApplication>
#include <QQuickStyle>
#include <QSettings>
#include <QQuickWindow>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlExpression>
#include <QTimer>

void Shade::init(QGuiApplication &app, const char *appName, const char *desktopName)
{
    app.setOrganizationName(QStringLiteral("shade"));
    app.setApplicationName(QString::fromLatin1(appName));
    app.setDesktopFileName(QString::fromLatin1(desktopName));   // = the Wayland app id

    QQuickWindow::setDefaultAlphaBuffer(true);
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    for (const char *f : {":/Shade/fonts/Phosphor-Bold.ttf", ":/Shade/fonts/Phosphor-Fill.ttf",
                          ":/Shade/fonts/Phosphor-Duotone.ttf"})
        QFontDatabase::addApplicationFont(QString::fromLatin1(f));

    // Settings → Appearance can pick another family for every shade app (Store.font)
    const QSettings shared(QStringLiteral("shade"), QStringLiteral("shade-apps"));
    const QString family = shared.value(QStringLiteral("font")).toString();
    const int size = shared.value(QStringLiteral("fontSize"), 12).toInt();
    QFont base(family.isEmpty() ? QStringLiteral("Maple Mono") : family);
    base.setStyleHint(QFont::Monospace);
    base.setPixelSize(size >= 8 && size <= 24 ? size : 12);
    // set, not just left empty: an unset style name is filled in from the platform font, and
    // qt6ct saves "Regular" there, which pins every weight (bold, headings) to Regular
    base.setStyleName(QString());
    base.setWeight(QFont::DemiBold);   // the lightest weight in shade apps (Theme.wBody)
    app.setFont(base);
}

void Shade::screenshotHook(QQmlApplicationEngine &engine)
{
    const QString path = qEnvironmentVariable("SHADE_SHOT");
    if (path.isEmpty())
        return;
    const int ms = qEnvironmentVariableIntValue("SHADE_SHOT_MS");
    // SHADE_SHOT_SIZE=WxH: lay out at that size first (sticks offscreen; a tiling compositor overrides it)
    const QStringList size = qEnvironmentVariable("SHADE_SHOT_SIZE").split(QLatin1Char('x'));
    if (size.size() == 2) {
        const auto roots = engine.rootObjects();
        if (auto *w = roots.isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(roots.first()))
            w->resize(size[0].toInt(), size[1].toInt());
    }
    const int at = ms > 0 ? ms : 2500;
    // SHADE_SHOT_JS="player.paused = true": run in the main window's own scope (its ids reachable)
    // a little before the grab, to put the app in the state to look at
    const QString js = qEnvironmentVariable("SHADE_SHOT_JS");
    // SHADE_SHOT_JS_MS: when to run it (default 800 ms before the grab)
    const int jsAt = qEnvironmentVariableIsSet("SHADE_SHOT_JS_MS") ? qEnvironmentVariableIntValue("SHADE_SHOT_JS_MS") : qMax(0, at - 800);
    if (!js.isEmpty())
        QTimer::singleShot(jsAt, &engine, [&engine, js] {
            const auto roots = engine.rootObjects();
            if (roots.isEmpty())
                return;
            QQmlExpression e(qmlContext(roots.first()), roots.first(), js);
            e.evaluate();
            if (e.hasError())
                qWarning("SHADE_SHOT_JS: %s", qPrintable(e.error().toString()));
        });
    QTimer::singleShot(at, &engine, [&engine, path] {
        const auto roots = engine.rootObjects();
        if (auto *w = roots.isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(roots.first()))
            w->grabWindow().save(path);
        QCoreApplication::quit();
    });
}
