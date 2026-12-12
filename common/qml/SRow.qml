import QtQuick
import Shade

// A settings row: icon, label, an optional line under it, and the control on the right.
Rectangle {
    id: r
    property string icon
    property string text
    property string sub
    property color iconColor: Theme.textMuted
    property bool clickable: false
    property bool selected: false
    // a colored tile instead of the plain icon (apps, devices, accounts)
    property bool tile: false
    property color tint: Theme.primary
    property string letters
    default property alias trailing: tail.data
    signal clicked()

    width: parent ? parent.width : 0
    implicitHeight: Math.max(Theme.px(48), texts.implicitHeight + Theme.px(16))
    radius: Theme.rControl
    color: selected ? Theme.selBg : clickable && area.containsMouse ? Theme.hoverBg : Theme.inner
    border.width: selected ? Theme.selOutline : 0
    border.color: Theme.primary
    Behavior on color { ColorAnimation { duration: Theme.motionMs } }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: r.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: r.clicked()
    }
    Tile {
        id: tl
        visible: r.tile
        icon: r.icon
        letters: r.letters
        tint: r.tint
        size: Theme.px(28)
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
    }
    Icon {
        id: ic
        visible: !r.tile && r.icon.length > 0
        name: r.icon
        size: Theme.px(16)
        color: r.iconColor
        anchors.left: parent.left
        anchors.leftMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
    }
    Column {
        id: texts
        anchors.left: r.tile ? tl.right : ic.visible ? ic.right : parent.left
        anchors.leftMargin: Theme.s3
        anchors.right: tail.left
        anchors.rightMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(3)
        Txt {
            width: parent.width
            text: r.text
            elide: Text.ElideRight
            color: Theme.textPrimary
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wStrong
        }
        Txt {
            visible: r.sub.length > 0
            width: parent.width
            text: r.sub
            elide: Text.ElideRight
            color: Theme.textFaint
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsCaption
        }
    }
    Row {
        id: tail
        anchors.right: parent.right
        anchors.rightMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
    }
}
