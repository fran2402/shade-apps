import QtQuick
import Shade

// A thin progress track (sizes, levels).
Rectangle {
    property real frac: 0
    property color fill: Theme.tertiary
    implicitWidth: Theme.px(120)
    implicitHeight: Theme.px(6)
    radius: Theme.px(3)
    color: Theme.line
    Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.frac)); height: parent.height; radius: parent.radius; color: parent.fill }
}
