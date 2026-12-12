import QtQuick
import Shade

// A small key / value cell (a grid of them under a hero).
Rectangle {
    property string key
    property string value
    property color valueColor: Theme.textPrimary
    implicitHeight: col.implicitHeight + Theme.px(14)
    radius: Theme.px(3)
    color: Qt.rgba(0, 0, 0, 0.18)
    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.px(10)
        anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(3)
        Txt { text: parent.parent.key.toUpperCase(); color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsMicro; font.letterSpacing: Theme.fsMicro * 0.1 }
        Txt { width: parent.width; text: parent.parent.value; elide: Text.ElideRight; color: parent.parent.valueColor; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
    }
}
