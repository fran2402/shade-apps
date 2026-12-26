import QtQuick
import Shade

// A line over the text about the file that wants a decision, or can wait: it stays until answered.
Rectangle {
    id: n
    property string text
    property string icon: "info"
    property color ink: Theme.primary
    default property alias actions: tail.data

    implicitHeight: Theme.px(40)
    radius: Theme.rounding
    color: Theme.soft(ink, 0.12)
    Accessible.role: Accessible.AlertMessage
    Accessible.name: text
    Icon {
        id: ic
        name: n.icon
        size: Theme.px(16)
        color: n.ink
        anchors.left: parent.left
        anchors.leftMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
    }
    Txt {
        text: n.text
        elide: Text.ElideRight
        anchors.left: ic.right
        anchors.leftMargin: Theme.s2
        anchors.right: tail.left
        anchors.rightMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
    }
    Row {
        id: tail
        spacing: Theme.px(6)
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(6)
        anchors.verticalCenter: parent.verticalCenter
    }
}
