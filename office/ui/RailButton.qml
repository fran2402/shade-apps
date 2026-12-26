import QtQuick
import Shade

// One of the tools down the window's left edge. The one that is out has the accent beside it.
Item {
    id: b
    property string icon
    property string tip
    property bool on: false
    property bool atRight: false            // stands at the window's right edge: the accent and the tip on the other side
    property bool marked: false             // something waits here: unsaved work, a recovered document
    signal clicked()
    width: Theme.px(46)
    height: Theme.px(32)
    opacity: enabled ? 1 : 0.35
    Accessible.role: Accessible.Button
    Accessible.name: Theme.cap(tip)
    Accessible.onPressAction: clicked()

    Rectangle {
        anchors.centerIn: parent
        width: Theme.px(32); height: Math.min(Theme.px(30), b.height - Theme.px(1))
        radius: Theme.rControl
        color: b.on ? Theme.selBg : area.containsMouse ? Theme.inner : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.motionMs } }
    }
    Rectangle { visible: b.on; x: b.atRight ? b.width - width - Theme.px(3) : Theme.px(3); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(2); height: Theme.px(14); radius: 1; color: Theme.primary }
    Icon { id: ic; anchors.centerIn: parent; name: b.icon; size: Theme.px(17); color: b.on ? Theme.primary : area.containsMouse ? Theme.textPrimary : Theme.textBody }
    Rectangle { visible: b.marked; anchors.left: ic.right; anchors.bottom: ic.top; anchors.margins: -Theme.px(4); width: Theme.px(6); height: width; radius: width / 2; color: Theme.primary }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    KeyTarget { anchors.margins: Theme.px(1); onGo: b.clicked() }
    Tip { target: area; text: Theme.cap(b.tip); x: b.atRight ? -width : b.width; y: (b.height - height) / 2 }
}
