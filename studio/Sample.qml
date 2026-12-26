import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// One of the libraries' things as it looks when used, or the color it is, in the theme's colors on a
// ground between its darkest and lightest, where shadows and glows both show. (Reads parent.m, the choice.)
Item {
    id: g
    required property var app
    readonly property color ground: Qt.tint(Theme.solidRaised, Theme.soft(Theme.textMuted, 0.3))
    readonly property var m: parent && parent.m ? parent.m : ({})
    anchors.fill: parent
    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Theme.rControl - 1; color: g.m.hex || g.ground }
    Shot {
        visible: !g.m.hex
        anchors.fill: parent
        office: g.app.engine
        key: g.m.kind && !g.m.hex ? "kit:" + g.m.kind + ":" + (g.m.lib || "") + ":" + g.m.name + ":" + Theme.primary + (g.app.themed ? "t" : "") : ""
        arg: ({ kind: g.m.kind || "", lib: g.m.lib || undefined, name: g.m.name || "", params: g.m.params || {}, tint: g.app.kitTint, ink: String(Theme.textPrimary), accent: String(Theme.primary), w: Math.round(width * Screen.devicePixelRatio), h: Math.round(height * Screen.devicePixelRatio) })
    }
}
