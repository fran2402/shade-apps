import QtQuick
import Shade

// A name with a switch at its right.
Item {
    id: r
    property string name
    property bool on: false
    signal toggled(bool on)
    implicitHeight: Theme.px(32)
    opacity: enabled ? 1 : 0.4
    Txt {
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(6)
        anchors.right: sw.left
        anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        text: Theme.cap(r.name)
        elide: Text.ElideRight
        color: r.on ? Theme.textPrimary : Theme.textMuted
        font.weight: Theme.wStrong
    }
    Toggle { id: sw; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; onToggled: (v) => r.toggled(v) }
    Binding { target: sw; property: "on"; value: r.on }        // (the switch flips itself when clicked)
}
