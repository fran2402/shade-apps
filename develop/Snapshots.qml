import QtQuick
import Shade
import ShadeDevelop

// The photo's edits as they were at some moment, to go back to. (Versions, to the engine.)
Fold {
    id: s
    property int deleting: -1
    property int naming: -1                 // the row whose name is being written
    key: "side-snapshots"; icon: "camera"; text: "snapshots"; startOpen: true
    function when(t) {
        const d = new Date(t), now = new Date();
        if (isNaN(d.getTime())) return "";
        return Qt.formatDateTime(d, d.toDateString() === now.toDateString() ? "hh:mm" : d.getFullYear() === now.getFullYear() ? "d MMM" : "d MMM yyyy");
    }
    Connections { target: s.develop; function onSourceChanged() { s.naming = -1; s.deleting = -1 } }
    body: Column {
        spacing: Theme.px(4)
        Column {
            width: s.width
            Repeater {
                model: s.develop.versions
                delegate: Rectangle {
                    id: v
                    required property var modelData
                    required property int index
                    readonly property bool sure: s.deleting === index
                    readonly property bool writing: s.naming === index
                    width: s.width
                    height: Theme.px(30)
                    radius: Theme.rControl
                    color: vm.containsMouse || vd.hovered ? Theme.hoverBg : "transparent"
                    Txt { anchors.left: parent.left; anchors.leftMargin: Theme.px(6); anchors.right: vd.visible ? vd.left : time.left; anchors.rightMargin: Theme.s2
                          anchors.verticalCenter: parent.verticalCenter; text: v.modelData.name; elide: Text.ElideRight }
                    Txt { id: time; anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
                          visible: !vd.visible; text: s.when(v.modelData.created); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    MouseArea {
                        id: vm
                        anchors.fill: parent
                        hoverEnabled: true
                        activeFocusOnTab: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: s.develop.run("version.restore", { index: v.index })
                        onDoubleClicked: s.naming = v.index
                        Keys.onReturnPressed: s.develop.run("version.restore", { index: v.index })
                    }
                    Tip { target: vm; text: "click to restore, double-click to rename" }
                    Button {
                        id: vd
                        visible: vm.containsMouse || hovered || v.sure
                        anchors.right: parent.right; anchors.rightMargin: Theme.px(1)
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true; icon: "trash"; text: v.sure ? "delete?" : ""; kind: v.sure ? "danger" : "plain"; tip: v.sure ? "" : "delete snapshot"
                        onClicked: { if (v.sure) { s.deleting = -1; s.develop.run("version.delete", { index: v.index }) } else s.deleting = v.index }
                    }
                    Loader {
                        anchors.fill: parent
                        active: v.writing
                        sourceComponent: Field {
                            text: v.modelData.name
                            Component.onCompleted: { input.forceActiveFocus(); input.selectAll() }
                            onAccepted: { s.naming = -1; if (text.trim().length && text.trim() !== v.modelData.name) s.develop.run("version.rename", { index: v.index, name: text.trim() }) }
                            onEscaped: s.naming = -1
                        }
                    }
                }
            }
        }
        // kept at once under a plain name, with the name ready to be written over
        Button {
            width: s.width
            compact: true
            icon: "plus"; text: "keep"
            tip: "save the current edits as a snapshot"
            onClicked: { s.naming = s.develop.versions.length; s.develop.run("version.create", { name: "Snapshot " + (s.develop.versions.length + 1) }) }
        }
    }
}
