import QtQuick
import Shade

// Where files will be, while there are none: what can come here, and what to do about it.
Rectangle {
    id: h
    property string icon: "folder-open"
    property string text
    default property alias buttons: row.data
    width: parent ? parent.width : 0
    height: col.height + 2 * Theme.px(40)
    radius: Theme.rounding
    color: Qt.rgba(1, 1, 1, 0.025)
    border.width: 1; border.color: Theme.hair
    Column {
        id: col
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.px(40), Theme.px(460))
        spacing: Theme.s4
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: h.icon; size: Theme.px(30); color: Theme.primary }
        Txt { width: parent.width; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; text: h.text; color: Theme.textMuted }
        Row { id: row; anchors.horizontalCenter: parent.horizontalCenter; spacing: Theme.s2 }
    }
}
