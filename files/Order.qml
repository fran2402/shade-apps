import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// How the folder is sorted (the button in the bar): by what, which way round, folders on top or
// among the files, and whether that is for this folder only. Stays open while choosing.
Popup {
    id: pop
    property var folder                    // the FolderModel
    readonly property bool kept: folder.mode === "folder"      // not for search results and tags
    width: Theme.px(260)
    padding: Theme.px(6)
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutsideParent

    component Line: Rectangle {
        id: line
        property string icon
        property string text
        property string note
        property bool picked: false         // one of several: marked with a check
        property bool tick: false           // on / off by itself: a box
        property bool on: false
        signal clicked()
        width: pop.availableWidth
        height: note.length ? Theme.px(44) : Theme.controlSm
        radius: Theme.rControl
        color: area.containsMouse ? Theme.hoverBg : "transparent"
        Icon {
            id: ic
            name: line.tick ? (line.on ? "check-square" : "square") : line.icon
            weight: line.tick && line.on ? "fill" : "bold"
            size: Theme.px(line.tick ? 16 : 14)
            color: line.picked || line.on ? Theme.primary : Theme.textMuted
            anchors.left: parent.left
            anchors.leftMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
        }
        Column {
            anchors.left: ic.right
            anchors.leftMargin: Theme.s2
            anchors.right: mark.left
            anchors.verticalCenter: parent.verticalCenter
            Txt {
                width: parent.width
                text: Theme.cap(line.text)
                color: Theme.textPrimary
                font.weight: line.picked ? Theme.wStrong : Theme.wBody
                font.pixelSize: Theme.fsBody
                elide: Text.ElideRight
            }
            Txt {
                visible: line.note.length > 0
                width: parent.width
                text: line.note
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
                elide: Text.ElideRight
            }
        }
        Icon {
            id: mark
            visible: line.picked
            name: "check"
            size: Theme.px(12)
            color: Theme.primary
            anchors.right: parent.right
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: line.clicked()
        }
    }
    component Rule: Item {
        width: pop.availableWidth
        height: Theme.px(9)
        Rectangle { anchors.centerIn: parent; width: parent.width - Theme.px(8); height: 1; color: Theme.divider }
    }

    contentItem: Column {
        spacing: Theme.px(1)
        Repeater {
            model: (pop.folder.sortKey === "given" ? [{ key: "given", text: "last opened", icon: "clock-counter-clockwise" }] : []).concat([{ key: "name", text: "name", icon: "text-aa" }, { key: "modified", text: "modified", icon: "clock" },
                    { key: "created", text: "created", icon: "calendar-plus" }, { key: "size", text: "size", icon: "ruler" },
                    { key: "kind", text: "kind", icon: "file-text" }])
                .concat(pop.folder.branch.length || pop.folder.sortKey === "git" ? [{ key: "git", text: "git status", icon: "git-branch" }] : [])
            delegate: Line {
                required property var modelData
                icon: modelData.icon
                text: modelData.text
                picked: pop.folder.sortKey === modelData.key
                onClicked: if (!picked) pop.folder.sortBy(modelData.key, Fmt.bigFirst(modelData.key), pop.folder.foldersFirst)
            }
        }
        Item { width: 1; height: Theme.px(5) }
        Seg {
            width: pop.availableWidth
            height: Theme.controlSm
            fill: true
            raw: true
            model: Fmt.directions(pop.folder.sortKey).map(t => ({ text: t }))
            currentIndex: pop.folder.descending ? 1 : 0
            onActivated: (i) => pop.folder.sortBy(pop.folder.sortKey, i === 1, pop.folder.foldersFirst)
        }
        Rule {}
        Line {
            tick: true
            text: "folders first"
            on: pop.folder.foldersFirst
            onClicked: pop.folder.sortBy(pop.folder.sortKey, pop.folder.descending, !on)
        }
        Line {
            visible: pop.kept
            tick: true
            text: "only this folder"
            note: on ? "Other folders keep the shared order" : "The order applies to all folders"
            on: pop.folder.justHere
            onClicked: pop.folder.justHere = !on
        }
    }
}
