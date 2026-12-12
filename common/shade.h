#pragma once

class QGuiApplication;
class QQmlApplicationEngine;

namespace Shade {
// Call before creating the QML engine: transparent windows (the compositor blurs behind them),
// crisp native text, the Phosphor icon fonts and the Basic controls style.
void init(QGuiApplication &app, const char *appName, const char *desktopName);
// Development aid: with SHADE_SHOT=file.png set, save the window after SHADE_SHOT_MS (2500) and quit.
void screenshotHook(QQmlApplicationEngine &engine);
}
