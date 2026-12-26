import QtQuick
import Shade

// A few plain buttons in a row. model: [{ n, icon, act, primary }]
Row {
    id: b
    property var model: []
    spacing: Theme.px(8)
    Repeater {
        model: b.model
        Rectangle {
            id: bt
            required property var modelData
            width: br.implicitWidth + Theme.px(24); height: Theme.px(32); radius: Theme.rControl
            color: modelData.primary ? Theme.primary : ma.containsMouse ? Theme.inner : "transparent"
            border.width: 1; border.color: modelData.primary ? Theme.primary : Theme.line
            Row { id: br; anchors.centerIn: parent; spacing: Theme.px(6)
                Icon { name: bt.modelData.icon || ""; visible: !!bt.modelData.icon; size: Theme.px(14); color: bt.modelData.primary ? Theme.primaryInk : Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                Txt { text: Theme.cap(bt.modelData.n); font.weight: Theme.wStrong; color: bt.modelData.primary ? Theme.primaryInk : Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter } }
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (bt.modelData.act) bt.modelData.act() }
        }
    }
}
