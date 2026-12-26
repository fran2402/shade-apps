import QtQuick
import Shade

// A row of a player menu: the name on the left, its control (the children) on the right.
Item {
    id: row
    property string text
    default property alias control: slot.data
    width: parent ? parent.width : 0
    height: Theme.px(36)
    Txt {
        anchors.verticalCenter: parent.verticalCenter
        x: Theme.s2
        text: row.text
        color: Theme.textMuted
        font.weight: Theme.wStrong
    }
    Row {
        id: slot
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s1
    }
}
