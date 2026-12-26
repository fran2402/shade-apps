import QtQuick
import Shade

// An icon at the end of a line or a section: no box until the mouse is on it.
Item {
    id: b
    property string icon
    property string tip
    property bool on: false
    signal clicked()
    width: Theme.px(24); height: Theme.px(24)
    opacity: enabled ? 1 : 0.35
    Accessible.role: Accessible.Button
    Accessible.name: Theme.cap(tip)
    Accessible.onPressAction: clicked()
    Rectangle { anchors.fill: parent; radius: Theme.rControl; color: b.on ? Theme.selBg : area.containsMouse ? Theme.hoverBg : "transparent" }
    Icon { anchors.centerIn: parent; name: b.icon; size: Theme.px(14); color: b.on ? Theme.primary : Theme.textPrimary }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    KeyTarget { onGo: b.clicked() }
    Tip { target: area; text: Theme.cap(b.tip) }
}
