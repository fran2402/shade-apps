import QtQuick
import Shade

// An on / off chip with an icon (bar modules, account services).
Rectangle {
    id: c
    property string icon
    property string text
    property bool on: true
    property bool interactive: true
    signal toggled(bool on)
    implicitWidth: row.implicitWidth + Theme.px(20)
    implicitHeight: Theme.px(30)
    radius: Theme.px(3)
    color: on ? Theme.selBg : area.containsMouse && interactive ? Theme.inner : "transparent"
    border.width: 1
    border.color: on ? Theme.primary : Theme.line
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.px(6)
        Icon { visible: c.icon.length > 0; name: c.icon; size: Theme.px(14); color: c.on ? Theme.textPrimary : Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
        Txt { text: Theme.cap(c.text); color: c.on ? Theme.textPrimary : Theme.textFaint; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { id: area; anchors.fill: parent; enabled: c.interactive; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { c.on = !c.on; c.toggled(c.on) } }
}
