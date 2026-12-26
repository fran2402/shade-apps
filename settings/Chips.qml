import QtQuick
import Shade

// A line of on / off chips, with an optional name above. model: [{ n, icon, on }]
Column {
    id: c
    property string title
    property var model: []
    signal flipped(int index, bool on)
    width: parent ? parent.width : 0
    spacing: Theme.px(8)
    Txt { visible: c.title.length > 0; text: c.title; color: Theme.textPrimary; font.weight: Theme.wStrong }
    Flow {
        width: c.width
        spacing: Theme.px(6)
        Repeater {
            model: c.model
            Rectangle {
                id: ch
                required property var modelData
                required property int index
                width: cr.implicitWidth + Theme.px(24); height: Theme.px(30); radius: Theme.rControl
                color: modelData.on ? Theme.selBg : "transparent"
                border.width: 1; border.color: modelData.on ? Theme.primary : Theme.line
                Row { id: cr; anchors.centerIn: parent; spacing: Theme.px(6)
                    Icon { name: ch.modelData.icon || ""; visible: !!ch.modelData.icon; size: Theme.px(14); color: ch.modelData.on ? Theme.textPrimary : Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: Theme.cap(ch.modelData.n); font.weight: Theme.wStrong; color: ch.modelData.on ? Theme.textPrimary : Theme.textMuted; anchors.verticalCenter: parent.verticalCenter } }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: c.flipped(ch.index, !ch.modelData.on) }
            }
        }
    }
}
