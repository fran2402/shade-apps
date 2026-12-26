import QtQuick
import Shade

// The segmented choice inside a row: buttons on a dark strip, the chosen one lighter.
// options: strings, or { n, v, icon }. `fill` stretches the buttons over the given width.
Rectangle {
    id: g
    property var options: []
    property var current
    property bool fill: false
    signal picked(var value)
    function val(o) { return typeof o === "object" ? (o.v !== undefined ? o.v : o.n) : o }
    implicitWidth: row.implicitWidth + Theme.px(4)
    implicitHeight: Theme.px(32)
    height: implicitHeight
    radius: Theme.rControl
    color: Qt.rgba(0, 0, 0, 0.18)
    Row {
        id: row
        x: Theme.px(2); y: Theme.px(2)
        spacing: Theme.px(2)
        Repeater {
            model: g.options
            Rectangle {
                id: b
                required property var modelData
                readonly property bool on: g.val(modelData) === g.current
                readonly property string label: typeof modelData === "object" ? modelData.n : modelData
                readonly property string ic: typeof modelData === "object" && modelData.icon ? modelData.icon : ""
                width: g.fill ? (g.width - Theme.px(4) - row.spacing * (g.options.length - 1)) / g.options.length : lr.implicitWidth + Theme.px(20)
                height: Theme.px(28)
                radius: Theme.px(3)
                color: on ? Theme.selBg : ma.containsMouse ? Theme.inner : "transparent"
                Row {
                    id: lr
                    anchors.centerIn: parent
                    spacing: Theme.px(6)
                    Icon { name: b.ic; visible: b.ic.length > 0; size: Theme.px(13); color: b.on ? Theme.textPrimary : Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: Theme.cap(b.label); color: b.on ? Theme.textPrimary : Theme.textMuted; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: g.picked(g.val(b.modelData)) }
            }
        }
    }
}
