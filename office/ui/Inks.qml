import QtQuick
import Shade

// Colors to choose from and a box to type another. `current`: "#rrggbb", or "" for none / automatic
// (offered first when `none` names it), "?" when it isn't known or isn't one color: nothing is marked. picked("#rrggbb" or "").
Column {
    id: k
    property var colors: ["#4f5a12", "#1f7a62", "#23758f", "#4a5596", "#8f3f70", "#b8461b", "#7d4c1a", "#1f1f1b"]
    property string current: "?"
    property string none
    property bool custom: true               // whether any other color can be typed
    property var shown: (c) => c             // how the document shows a color, where that isn't the color itself
    signal picked(string color)
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    readonly property var all: (none.length ? [""] : []).concat(colors)
    readonly property bool known: all.some(c => String(c).toLowerCase() === current.toLowerCase())
    Grid {
        id: g
        width: parent.width
        readonly property int entry: Math.max(0, k.all.findIndex(c => String(c).toLowerCase() === k.current.toLowerCase()))
        columns: k.all.length > 9 ? Math.ceil(k.all.length / 2) : Math.max(1, k.all.length)
        spacing: Theme.px(4)
        Repeater {
            id: swatches
            model: k.all
            delegate: Rectangle {
                id: s
                required property var modelData
                required property int index
                readonly property bool on: String(modelData).toLowerCase() === k.current.toLowerCase()
                width: Math.floor((g.width - g.spacing * (g.columns - 1)) / g.columns)
                height: Math.min(width, Theme.px(24))
                radius: Theme.rControl
                color: "transparent"
                border.width: on ? Theme.selOutline : area.containsMouse ? 1 : 0
                border.color: on ? Theme.primary : Theme.textFaint
                Accessible.role: Accessible.Button
                Accessible.name: modelData.length ? modelData : Theme.cap(k.none)
                Accessible.onPressAction: k.picked(modelData)
                Rectangle { anchors.fill: parent; anchors.margins: s.on ? Theme.selOutline + 1 : 1; radius: Theme.px(2); color: s.modelData.length ? k.shown(s.modelData) : Theme.inner; border.width: 1; border.color: Theme.hair }
                Icon { visible: !s.modelData.length; anchors.centerIn: parent; name: "x"; size: Theme.px(11); color: Theme.textMuted }
                MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: k.picked(s.modelData) }
                KeyTarget {
                    stop: s.index === g.entry
                    step: (dx, dy) => { const n = s.index + dx + dy * g.columns; if (n < 0 || n >= k.all.length) return false; swatches.itemAt(n).aim(); return true }
                    id: keys
                    onGo: k.picked(s.modelData)
                }
                function aim() { keys.forceActiveFocus() }
                Tip { target: area; text: s.modelData.length ? s.modelData : Theme.cap(k.none) }
            }
        }
    }
    Item {
        visible: k.custom
        width: parent.width
        height: Theme.px(24)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: "Custom color"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Rectangle { visible: !k.known && k.current.charAt(0) === "#"; anchors.right: hex.left; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(16); height: width; radius: Theme.px(2); color: k.current.length ? k.shown(k.current) : "transparent"; border.width: 1; border.color: Theme.hair }
        ValueBox {
            id: hex
            anchors.right: parent.right
            width: Math.max(Theme.px(84), said.implicitWidth + Theme.px(20))
            Txt { id: said; visible: false; text: hex.text; font.pixelSize: Theme.fsSmall }
            size: Theme.fsSmall
            name: "custom color"
            text: k.current.charAt(0) === "#" ? k.current : !k.current.length && k.none.length ? Theme.cap(k.none) : "–"
            onTyped: (n, t) => { const m = t.match(/^#?([0-9a-f]{6})$/i), h = t.match(/^#?([0-9a-f]{3})$/i); if (m) k.picked("#" + m[1].toLowerCase()); else if (h) k.picked("#" + h[1].toLowerCase().replace(/./g, "$&$&")) }
        }
    }
}
