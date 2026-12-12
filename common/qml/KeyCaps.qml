import QtQuick
import Shade

// A shortcut as keycaps: ["super", "shift", "S"].
Row {
    property var keys: []
    spacing: Theme.px(4)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    Repeater {
        model: parent.keys
        delegate: Row {
            required property string modelData
            required property int index
            spacing: Theme.px(4)
            Txt { visible: index > 0; text: "+"; color: Theme.tick; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            Rectangle {
                width: Math.max(Theme.px(24), cap.implicitWidth + Theme.px(14))
                height: Theme.px(24)
                radius: Theme.px(3)
                color: Qt.rgba(1, 1, 1, 0.08)
                border.width: 1
                border.color: Theme.line
                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 1; color: Theme.line }
                Txt { id: cap; anchors.centerIn: parent; text: modelData; color: Theme.textPrimary; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            }
        }
    }
}
