import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// A settings page: its content (usually a Masonry of sections), scrolling. The page's name lives
// in the rail and the window title; "reset" (defaults()) is the rail's button at the bottom. The
// side margins shrink on narrow windows.
Flickable {
    id: page
    property string icon
    property string title
    readonly property bool resettable: resetKeys.length + resetHypr.length > 0
    property var resetKeys: []          // settings.json keys (or prefixes ending in ".") "reset" clears
    property var resetHypr: []          // Hyprland options it unsets
    function defaults() {
        const keys = Object.keys(Cfg.data || {});
        for (const k of keys) if (resetKeys.some(r => r.endsWith(".") ? k.startsWith(r) : k === r)) Cfg.set(k, undefined);
        for (const o of resetHypr) Hypr.unset(o);
        Ui.toast(title.replace("&amp;", "&") + ": back to defaults");
        Ui.win.reloadPage();
    }
    default property alias content: body.data
    readonly property real margin: width < Theme.px(720) ? Theme.px(18) : Theme.px(32)

    contentWidth: width
    contentHeight: body.y + body.implicitHeight + Theme.px(32)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: Scroll {}
    SmoothScroll { flickable: page }

    Column {
        id: body
        x: page.margin
        y: Theme.px(24)
        width: page.width - page.margin * 2
        spacing: Theme.px(24)
    }
}
