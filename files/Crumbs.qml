import QtQuick
import Shade

// The path as a row of folders in a well (home as its name, with a house); the git branch of a
// repository at the end. A click on a folder goes there; Ctrl+L or a click on the empty well
// turns it into a field to type a path in.
Rectangle {
    id: root
    property var folder                    // the FolderModel
    property bool editing: false
    property string listIcon: "tag"
    signal go(string path)

    implicitHeight: Theme.controlSm + Theme.px(4)
    radius: Theme.rControl
    color: Theme.inner
    border.width: editing ? 1 : 0
    border.color: Theme.primary

    function edit() {
        editing = true;
        field.text = Fmt.tilde(folder.path);
        field.forceActiveFocus();
        field.selectAll();
    }

    // [{ name, path, icon }] from / (or ~) down to the folder
    readonly property var parts: {
        const p = folder ? folder.path : "";
        if (!p.length) return [];
        const out = [];
        // it starts at the deepest root that holds it: a phone, Nextcloud, a drive, home, else /
        const start = Fmt.rootOf(p);
        let base = "", rest = p;
        if (start) {
            base = start.path;
            out.push({ name: start.name, path: start.path, icon: start.icon });
            rest = p.slice(start.path.length);
        } else {
            out.push({ name: "/", path: "/", icon: "hard-drives" });
        }
        for (const s of rest.split("/").filter(x => x.length)) {
            base += "/" + s;
            out.push({ name: s, path: base, icon: "folder-simple" });
        }
        return out;
    }

    MouseArea {                            // the well's empty part: type a path
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: root.edit()
    }

    Item {
        id: lane
        visible: !root.editing
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(6)
        anchors.right: chip.visible ? chip.left : parent.right
        anchors.rightMargin: Theme.px(6)
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        clip: true
        Row {
            id: row
            // a long path keeps its end in view
            x: Math.min(0, lane.width - width)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Repeater {
                model: root.folder && root.folder.mode === "list" ? [{ name: root.folder.title, path: "", icon: root.listIcon }] : root.parts
                delegate: Row {
                    required property var modelData
                    required property int index
                    spacing: Theme.px(2)
                    anchors.verticalCenter: parent.verticalCenter
                    Icon {
                        visible: index > 0
                        name: "caret-right"
                        size: Theme.px(10)
                        color: Theme.textFaint
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        readonly property bool last: index === (root.folder.mode === "list" ? 0 : root.parts.length - 1)
                        width: seg.implicitWidth + Theme.px(14)
                        height: Theme.controlSm - Theme.px(4)
                        radius: Theme.px(3)
                        color: segArea.containsMouse ? Theme.hoverBg : "transparent"
                        Row {
                            id: seg
                            anchors.centerIn: parent
                            spacing: Theme.px(6)
                            Icon { name: modelData.icon; size: Theme.px(13); color: parent.parent.last ? Theme.textPrimary : Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                            Txt {
                                text: modelData.name
                                color: parent.parent.last ? Theme.textPrimary : Theme.textMuted
                                font.pixelSize: Theme.fsBody
                                font.weight: parent.parent.last ? Theme.wStrong : Theme.wBody
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea {
                            id: segArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (modelData.path.length) root.go(modelData.path)
                        }
                    }
                }
            }
            Rectangle {                    // a search shows what it looks for
                visible: root.folder && root.folder.mode === "search"
                anchors.verticalCenter: parent.verticalCenter
                width: q.implicitWidth + Theme.px(14)
                height: Theme.px(20)
                radius: Theme.px(3)
                color: Theme.soft(Theme.primary, 0.14)
                Txt {
                    id: q
                    anchors.centerIn: parent
                    text: root.folder ? "Search: " + root.folder.query + (root.folder.searching ? " …" : " · " + root.folder.count) : ""
                    color: Theme.primary
                    font.pixelSize: Theme.fsCaption
                    font.weight: Theme.wStrong
                }
            }
        }
    }

    // the repository: branch and how many files changed
    Rectangle {
        id: chip
        visible: !root.editing && root.folder && root.folder.branch.length > 0 && root.folder.mode !== "list"
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(6)
        anchors.verticalCenter: parent.verticalCenter
        width: chipRow.implicitWidth + Theme.px(14)
        height: Theme.px(20)
        radius: Theme.px(3)
        color: Theme.soft(Theme.yellow, 0.14)
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: Theme.px(5)
            Icon { name: "git-branch"; size: Theme.px(11); color: Theme.yellow; anchors.verticalCenter: parent.verticalCenter }
            Txt {
                text: root.folder ? root.folder.branch + (root.folder.gitChanges ? " · " + root.folder.gitChanges + " modified" : " · clean") : ""
                color: Theme.yellow
                font.pixelSize: Theme.fsCaption
                font.weight: Theme.wStrong
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    TextInput {
        id: field
        visible: root.editing
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(10)
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.textPrimary
        selectionColor: Theme.soft(Theme.primary, 0.35)
        selectedTextColor: Theme.textPrimary
        font.family: Theme.font
        font.styleName: ""
        font.weight: Theme.wBody
        font.pixelSize: Theme.fsBody
        clip: true
        onAccepted: { root.editing = false; root.go(text.trim()) }
        onActiveFocusChanged: if (!activeFocus) root.editing = false
        Keys.onEscapePressed: root.editing = false
    }
}
