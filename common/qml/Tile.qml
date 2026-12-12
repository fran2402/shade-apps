import QtQuick
import Shade

// A small colored square with an icon or two letters: apps, accounts, devices.
Rectangle {
    property string icon
    property string letters
    property color tint: Theme.primary
    property color ink: Theme.primaryInk
    property real size: Theme.px(30)
    implicitWidth: size
    implicitHeight: size
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    radius: Theme.px(3)
    color: tint
    Icon { visible: parent.icon.length > 0; anchors.centerIn: parent; name: parent.icon; size: Math.round(parent.size * 0.55); color: parent.ink }
    Txt {
        visible: !parent.icon.length
        anchors.centerIn: parent
        text: parent.letters
        color: parent.ink
        font.pixelSize: Math.round(parent.size * 0.36)
        font.weight: Theme.wHeavy
    }
}
