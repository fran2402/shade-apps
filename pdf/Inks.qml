import QtQuick
import Shade

// The colors to annotate with.
Row {
    id: inks
    property color ink
    signal picked(color color, int index)
    spacing: Theme.px(4)
    Repeater {
        model: [Theme.yellow, Theme.green, Theme.primary, Theme.tertiary, Theme.red]
        delegate: Rectangle {
            required property color modelData
            required property int index
            readonly property bool on: Qt.colorEqual(modelData, inks.ink)
            width: Theme.controlSm; height: Theme.controlSm
            radius: Theme.rControl
            color: on ? Theme.selBg : area.containsMouse ? Theme.hoverBg : Theme.inner
            border.width: on ? Theme.selOutline : 0
            border.color: Theme.primary
            Rectangle { anchors.centerIn: parent; width: Theme.px(14); height: Theme.px(14); radius: Theme.px(2); color: modelData }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: inks.picked(modelData, index) }
        }
    }
}
