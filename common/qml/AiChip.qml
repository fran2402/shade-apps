import QtQuick
import Shade

// A suggestion: orchid edge and tint until you take it (then it is yours and looks like the
// app's own; nothing has happened before that). `sub` is the quiet detail after the name
// ("Fri 11 Dec · 14:00"); `dismissable` adds an × that makes it go away.
Rectangle {
    id: c
    property string icon
    property string text
    property string sub
    property bool dismissable: false
    property bool compact: false
    property bool raw: false            // a tag: the text as given
    signal accepted()
    signal dismissed()
    implicitWidth: row.implicitWidth + Theme.px(compact ? 16 : 20)
    implicitHeight: compact ? Theme.px(26) : Theme.px(28)
    radius: Theme.rControl
    color: area.containsMouse ? Theme.aiChip : Theme.aiFill
    border.width: 1
    border.color: Theme.aiEdge
    Behavior on color { ColorAnimation { duration: Theme.motionMs } }
    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: Theme.px(compact ? 8 : 10)
        spacing: Theme.px(6)
        Icon { visible: c.icon.length > 0; name: c.icon; size: Theme.px(13); color: Theme.ai; anchors.verticalCenter: parent.verticalCenter }
        Txt { text: c.raw ? c.text : Theme.cap(c.text); color: Theme.textPrimary; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
        Txt { visible: c.sub.length > 0; text: c.sub; color: Theme.textFaint; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        Item {
            visible: c.dismissable
            width: Theme.px(16); height: Theme.px(16)
            anchors.verticalCenter: parent.verticalCenter
            Icon { anchors.centerIn: parent; name: "x"; size: Theme.px(11); color: xa.containsMouse ? Theme.textPrimary : Theme.textFaint }
            MouseArea { id: xa; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.dismissed() }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.rightMargin: c.dismissable ? Theme.px(24) : 0
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: c.accepted()
    }
}
