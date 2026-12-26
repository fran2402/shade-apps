import QtQuick
import Shade

// One line of a player menu. A choice: a check in the lead column when it's the one, the name, a
// detail on the right. An action (`icon` set): the icon in the lead column, the name quieter.
// A translation (`flag` set): its language's flag leads. The name comes first: the detail gets
// what room is left, cut from its start, and steps aside when that's too little to read.
Rectangle {
    id: pk
    property bool on: false
    property string label
    property string detail
    property string icon
    property bool ai: false                 // made by a local model: the icon in orchid
    property bool removable: false          // a trash button at the end (removed())
    property string flag                    // a country code: its flag leads (Flag)
    signal picked()
    signal removed()
    width: parent ? parent.width : 0
    height: Theme.px(32)
    radius: Theme.rControl
    color: on ? Theme.selBg : pm.containsMouse ? Theme.hoverBg : "transparent"
    Icon {
        id: lead
        x: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        visible: (pk.on || pk.icon.length > 0) && !pk.flag.length
        name: pk.icon.length ? pk.icon : "check"
        size: Theme.px(15)
        color: pk.on ? Theme.primary : pk.ai ? Theme.ai : Theme.textMuted
    }
    Flag { visible: pk.flag.length > 0; cc: pk.flag; size: Theme.px(15); x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
    // between the lead column and the trash button
    readonly property real room: (rm.visible ? rm.x : width) - Theme.s2 * 2 - Theme.px(15) - Theme.s2 * 2
    Txt {
        id: lb
        anchors.left: parent.left; anchors.leftMargin: Theme.s2 + Theme.px(15) + Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, pk.room - (dt.visible ? dt.width + Theme.s3 : 0))
        text: pk.label; elide: Text.ElideRight
        color: pk.icon.length && !pk.on ? Theme.textBody : Theme.textPrimary
        font.weight: pk.on ? Theme.wStrong : Theme.wBody
    }
    Txt {
        id: dt
        anchors.right: rm.visible ? rm.left : parent.right; anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        readonly property real spare: pk.room - lb.implicitWidth - Theme.s3
        visible: text.length > 0 && spare >= Theme.px(48)
        width: Math.min(implicitWidth, spare)
        text: pk.detail; elide: Text.ElideLeft
        color: Theme.textFaint; font.pixelSize: Theme.fsCaption
    }
    MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pk.picked() }
    Item {
        id: rm
        visible: pk.removable
        anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(24); height: Theme.px(24)
        Rectangle { anchors.fill: parent; radius: Theme.rControl; color: rmm.containsMouse ? Theme.hoverBg : "transparent" }
        Icon { anchors.centerIn: parent; name: "trash"; size: Theme.px(13); color: rmm.containsMouse ? Theme.red : Theme.textFaint }
        MouseArea { id: rmm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pk.removed() }
        Tip { target: rmm; text: "move this subtitle file to the trash" }
    }
}
