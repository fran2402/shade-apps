import QtQuick
import Shade

// One choice in a menu: a radio dot, the name, a detail on the right.
Rectangle {
    id: pk
    property bool on: false
    property string label
    property string detail
    property string icon            // an action, not a choice: the icon instead of the dot
    signal picked()
    width: parent.width
    height: Theme.px(34)
    radius: Theme.rControl
    color: on ? Theme.selBg : pm.containsMouse ? Theme.hoverBg : "transparent"
    Icon {
        visible: pk.icon.length > 0
        anchors.centerIn: dot
        name: pk.icon; size: Theme.px(14); color: Theme.textMuted
    }
    Rectangle {
        id: dot
        visible: pk.icon.length === 0
        x: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(12); height: width; radius: width / 2
        color: pk.on ? Theme.primary : "transparent"
        border.width: Theme.px(2); border.color: pk.on ? Theme.primary : Theme.tick
    }
    Text {
        anchors.left: dot.right; anchors.leftMargin: Theme.s2
        anchors.right: dt.left; anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        text: pk.label; elide: Text.ElideRight
        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: pk.on ? Theme.wHeavy : Theme.wStrong
    }
    Text {
        id: dt
        anchors.right: parent.right; anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, pk.width * 0.45)
        text: pk.detail; elide: Text.ElideLeft
        color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
    }
    MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pk.picked() }
}
