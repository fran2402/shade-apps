import QtQuick
import Shade

// A context menu on the shared Popup: rows of { text, icon, keys, danger, enabled, run, raw (a name: as given) }, and
// { separator: true }. openAt(x, y, items) in window coordinates.
Popup {
    id: menu
    property var items: []
    padding: Theme.px(4)
    width: Theme.px(230)

    function openAt(x, y, list) {
        items = list;
        menu.x = x;
        menu.y = y;
        open();
    }

    contentItem: Column {
        spacing: Theme.px(1)
        Repeater {
            model: menu.items
            delegate: Item {
                required property var modelData
                readonly property bool sep: !!modelData.separator
                readonly property bool on: modelData.enabled === undefined || modelData.enabled
                width: menu.width - menu.padding * 2
                height: sep ? Theme.px(9) : Theme.controlSm
                Rectangle {
                    visible: sep
                    anchors.centerIn: parent
                    width: parent.width - Theme.px(8)
                    height: 1
                    color: Theme.divider
                }
                Rectangle {
                    visible: !sep
                    anchors.fill: parent
                    radius: Theme.rControl
                    color: rowArea.containsMouse && on ? Theme.hoverBg : "transparent"
                    opacity: on ? 1 : 0.45
                    Icon {
                        id: ic
                        name: modelData.icon || ""
                        size: Theme.px(14)
                        color: modelData.danger ? Theme.red : Theme.textMuted
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: modelData.raw ? modelData.text : Theme.cap(modelData.text)
                        color: modelData.danger ? Theme.red : Theme.textPrimary
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsBody
                        elide: Text.ElideRight
                        anchors.left: ic.right
                        anchors.leftMargin: Theme.s2
                        anchors.right: keys.left
                        anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        id: keys
                        text: modelData.keys || ""
                        color: Theme.textFaint
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsCaption
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: on
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { menu.close(); if (modelData.run) modelData.run() }
                    }
                }
            }
        }
    }
}
