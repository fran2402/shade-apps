import QtQuick
import Shade
import ShadeOffice

// The open documents, side by side in the title bar.
Row {
    id: t
    required property var app
    property real most: Theme.px(400)
    readonly property var list: app.docs
    spacing: Theme.px(2)
    Repeater {
        model: t.list.length
        delegate: Rectangle {
            id: tab
            required property int index
            readonly property var engine: t.list[index] ? t.list[index].engine : null
            readonly property var doc: engine && engine.state.doc ? engine.state.doc : ({ open: false })
            readonly property bool on: index === t.app.tab
            width: Math.max(Theme.px(56), Math.min(Theme.px(220), t.most / Math.max(1, t.list.length) - t.spacing, name.implicitWidth + Theme.px(44)))
            height: Theme.controlSm + Theme.px(2)
            radius: Theme.rControl
            color: on ? Theme.selBg : area.containsMouse ? Theme.hoverBg : "transparent"
            Accessible.role: Accessible.PageTab
            Accessible.name: name.text
            Accessible.selected: on
            Txt { id: name; anchors.left: parent.left; anchors.leftMargin: Theme.px(10); anchors.right: shut.left; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: (tab.doc.dirty ? "• " : "") + (tab.doc.name || "Untitled"); font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; color: tab.on ? Theme.textPrimary : Theme.textBody }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.MiddleButton; onClicked: (m) => m.button === Qt.MiddleButton ? t.app.closeTab(tab.index) : t.app.goTab(tab.index) }
            KeyTarget { onGo: t.app.goTab(tab.index) }
            Tip { target: area; text: tab.doc.path || (name.truncated ? name.text : "") }
            SmallButton { id: shut; anchors.right: parent.right; anchors.rightMargin: Theme.px(3); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(22); height: Theme.px(22); icon: "x"; tip: "Close (Ctrl+W)"; onClicked: t.app.closeTab(tab.index) }
        }
    }
}
