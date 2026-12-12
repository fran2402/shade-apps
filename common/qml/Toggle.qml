import QtQuick
import Shade

// The on / off switch: a 1 px frame that fills with the accent, the knob slides over.
Rectangle {
    id: t
    property bool on: false
    property string tip
    signal toggled(bool on)
    implicitWidth: Theme.px(38)
    implicitHeight: Theme.px(22)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    radius: Theme.rControl
    color: on ? Theme.primary : area.containsMouse ? Theme.inner : "transparent"
    border.width: 1
    border.color: on ? Theme.primary : Theme.line
    opacity: enabled ? 1 : 0.4
    Behavior on color { ColorAnimation { duration: Theme.motionMs } }
    Rectangle {
        width: Theme.px(14)
        height: width
        radius: Theme.px(2)
        y: (t.height - height) / 2
        x: t.on ? t.width - width - Theme.px(4) : Theme.px(4)
        color: t.on ? Theme.primaryInk : Theme.textFaint
        Behavior on x { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -Theme.px(4)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { t.on = !t.on; t.toggled(t.on) }
    }
    Tip { target: area; text: t.tip }
}
