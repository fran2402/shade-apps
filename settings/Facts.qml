import QtQuick
import Shade

// Facts as key / value lines with a copy button. model: [[key, value], …]
Rectangle {
    id: f
    property var model: []
    width: parent ? parent.width : 0
    height: col.implicitHeight + Theme.px(12)
    radius: Theme.rControl
    color: Theme.inner
    Column {
        id: col
        x: Theme.s3; y: Theme.px(6); width: f.width - Theme.s3 * 2
        Repeater {
            model: f.model
            Item {
                required property var modelData
                width: col.width; height: Theme.px(28)
                Txt { text: modelData[0]; width: Theme.px(130); font.pixelSize: Theme.fs(11); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                Txt { x: Theme.px(130); width: parent.width - x - Theme.px(28); text: modelData[1]; elide: Text.ElideRight; color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: "copy"; size: Theme.px(12); color: Theme.tick
                    MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(6); cursorShape: Qt.PointingHandCursor; onClicked: { Sys.copy(String(modelData[1])); Ui.toast("copied") } } }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.soft(Theme.textPrimary, 0.04) }
            }
        }
    }
}
