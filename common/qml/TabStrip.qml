import QtQuick
import Shade

// The open tabs of a window: tabs: [{ text, icon, tip, changed }]; a click shows one, × or a middle
// click closes it, + opens another. Hide it while there is only one.
Item {
    id: strip
    property var tabs: []
    property int current: 0
    property string addTip: "New tab"
    property bool dropping: false              // files can be dropped on a tab
    signal picked(int index)
    signal closed(int index)
    signal added()
    signal dropped(int index, var drop)

    implicitHeight: Theme.px(32)
    readonly property real tabWidth: tabs.length ? Math.min(Theme.px(220), (width - plus.width - Theme.px(6)) / tabs.length - row.spacing) : 0

    Row {
        id: row
        spacing: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: strip.tabs
            delegate: Rectangle {
                id: tab
                required property var modelData
                required property int index
                readonly property bool on: index === strip.current
                width: strip.tabWidth
                height: Theme.controlSm
                radius: Theme.rControl
                color: drop.containsDrag || on ? Theme.selBg : area.containsMouse || x_.hovered ? Theme.hoverBg : Theme.inner
                border.width: drop.containsDrag ? Theme.selOutline : 0
                border.color: Theme.primary
                Icon {
                    id: ic
                    name: tab.modelData.icon || "folder-simple"
                    size: Theme.px(13)
                    color: tab.on ? Theme.primary : Theme.textMuted
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.px(10)
                    anchors.verticalCenter: parent.verticalCenter
                }
                Txt {
                    text: (tab.modelData.changed ? "• " : "") + tab.modelData.text
                    elide: Text.ElideMiddle
                    color: tab.on ? Theme.textPrimary : Theme.textMuted
                    font.weight: tab.on ? Theme.wStrong : Theme.wBody
                    anchors.left: ic.right
                    anchors.leftMargin: Theme.s2
                    anchors.right: x_.left
                    anchors.rightMargin: Theme.px(4)
                    anchors.verticalCenter: parent.verticalCenter
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: (m) => m.button === Qt.MiddleButton ? strip.closed(tab.index) : strip.picked(tab.index)
                }
                Tip { target: area; text: tab.modelData.tip || "" }
                IconButton {
                    id: x_
                    compact: true
                    height: Theme.px(20)
                    iconSize: Theme.px(10)
                    icon: "x"
                    tip: "Close tab" + (tab.on ? " (Ctrl+W)" : "")
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.px(4)
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: strip.closed(tab.index)
                }
                DropArea {
                    id: drop
                    anchors.fill: parent
                    enabled: strip.dropping
                    keys: ["text/uri-list"]
                    onDropped: (d) => { strip.dropped(tab.index, d); d.accept(d.proposedAction) }
                }
            }
        }
    }
    IconButton {
        id: plus
        compact: true
        icon: "plus"
        tip: strip.addTip
        x: row.width + Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        onClicked: strip.added()
    }
}
