import QtQuick
import Shade

// A square button on the map's edge: an icon on a solid chip, the accent outline when on.
Rectangle {
    id: b
    property string icon
    property string tip
    property bool on: false
    signal clicked()
    width: Theme.px(38)
    height: Theme.px(38)
    radius: Theme.rControl
    color: area.pressed ? Theme.hoverBg : area.containsMouse ? Qt.lighter(Theme.panelSolid, 1.35) : Theme.panelSolid
    border.width: on ? Theme.selOutline : 1
    border.color: on ? Theme.primary : Theme.line
    Icon { anchors.centerIn: parent; name: b.icon; size: Theme.px(17); color: b.on ? Theme.primary : Theme.textPrimary }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    Tip { target: area; text: b.tip }
}
