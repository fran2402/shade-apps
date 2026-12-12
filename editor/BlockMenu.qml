import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// The block picker: opened by "/" on an empty line or from the style button. Type to filter,
// arrows to move, Enter to insert.
Popup {
    id: menu
    property var handler
    signal picked(string kind)
    width: Theme.px(300)
    padding: Theme.px(6)

    readonly property var all: [
        { kind: "p", icon: "text-t", text: "paragraph", hint: "plain text" },
        { kind: "h1", icon: "text-h-one", text: "heading 1", hint: "# " },
        { kind: "h2", icon: "text-h-two", text: "heading 2", hint: "## " },
        { kind: "h3", icon: "text-h-three", text: "heading 3", hint: "### " },
        { kind: "bullet", icon: "list-bullets", text: "bulleted list", hint: "- " },
        { kind: "number", icon: "list-numbers", text: "numbered list", hint: "1. " },
        { kind: "task", icon: "list-checks", text: "task list", hint: "[ ] " },
        { kind: "quote", icon: "quotes", text: "quote", hint: "> " },
        { kind: "code", icon: "brackets-curly", text: "code block", hint: "``` + Enter" },
        { kind: "table", icon: "table", text: "table", hint: "3 × 3, header row" },
        { kind: "rule", icon: "minus", text: "divider", hint: "---" },
        { kind: "image", icon: "image", text: "image", hint: "from a file" }
    ]
    property string filter: ""
    readonly property var shown: all.filter(o => !filter.length || o.text.indexOf(filter.toLowerCase()) >= 0 || o.kind === filter)

    function openAt(x, y) {
        menu.x = x;
        menu.y = y;
        filter = "";
        list.currentIndex = 0;
        open();
        keys.forceActiveFocus();
    }
    function choose(i) {
        const o = shown[i];
        if (!o) return;
        close();
        picked(o.kind);
    }

    contentItem: Column {
        spacing: Theme.px(4)
        Item {
            width: parent.width
            height: Theme.px(26)
            Txt {
                text: menu.filter.length ? "/" + menu.filter : "INSERT BLOCK"
                color: Theme.textMuted
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
                font.letterSpacing: 1
                anchors.left: parent.left
                anchors.leftMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
            }
            TextInput {
                font.weight: Theme.wBody
                id: keys
                width: 0; height: 0
                opacity: 0
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Down) { list.currentIndex = Math.min(list.count - 1, list.currentIndex + 1); e.accepted = true }
                    else if (e.key === Qt.Key_Up) { list.currentIndex = Math.max(0, list.currentIndex - 1); e.accepted = true }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Tab) { menu.choose(list.currentIndex); e.accepted = true }
                    else if (e.key === Qt.Key_Backspace) { if (menu.filter.length) menu.filter = menu.filter.slice(0, -1); else menu.close(); e.accepted = true }
                    else if (e.key === Qt.Key_Escape) { menu.close(); e.accepted = true }
                    else if (e.text.length === 1 && e.text > " ") { menu.filter += e.text; list.currentIndex = 0; e.accepted = true }
                }
            }
        }
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, Theme.px(380))
            clip: true
            spacing: Theme.px(2)
            model: menu.shown
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: list.width
                height: Theme.px(40)
                radius: Theme.rControl
                color: index === list.currentIndex ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
                Rectangle {
                    id: tile
                    width: Theme.controlSm; height: Theme.controlSm
                    radius: Theme.px(3)
                    color: Theme.inner
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.px(6)
                    anchors.verticalCenter: parent.verticalCenter
                    Icon { anchors.centerIn: parent; name: modelData.icon; size: Theme.px(15); color: Theme.primary }
                }
                Column {
                    anchors.left: tile.right
                    anchors.leftMargin: Theme.px(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Txt { text: modelData.text; color: Theme.textPrimary; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                    Txt { text: modelData.hint; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: Theme.wBody }
                }
                MouseArea {
                    id: hov
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = index
                    onClicked: menu.choose(index)
                }
            }
        }
        Txt {
            visible: list.count === 0
            text: "no block called “" + menu.filter + "”"
            color: Theme.textFaint
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsCaption
            leftPadding: Theme.s2
        }
    }
}
