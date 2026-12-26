import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The files of the session, each with its wave. Dragged onto a track they are placed there; a double-click
// places them at the playhead.
Item {
    id: p
    required property var app
    property string words
    property int playing: 0
    readonly property var shown: Array.from(app.song.sources).filter(s => !words.length || s.name.toLowerCase().indexOf(words.toLowerCase()) >= 0)
    Row {
        id: head
        x: Theme.s3; y: Theme.s1; width: parent.width - 2 * x; spacing: Theme.px(4)
        Field { width: parent.width - Theme.controlSm - parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search media"; onTextChanged: p.words = text; onEscaped: { text = ""; p.app.back(true) } }
        IconButton { compact: true; icon: "plus"; tip: "import audio"; onClicked: p.app.chooseMedia() }
    }
    ListView {
        id: list
        anchors.top: head.bottom; anchors.topMargin: Theme.s2; anchors.bottom: parent.bottom
        x: Theme.s2; width: parent.width - 2 * x
        clip: true; spacing: Theme.px(3)
        model: p.shown.length
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: list }
        C.ScrollBar.vertical: Scroll {}
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var m: p.shown[index] || ({ id: 0, name: "", path: "", channels: 1, frames: 0, rate: 0, used: 0, missing: false })
            width: list.width; height: Theme.px(64)
            radius: Theme.rControl
            color: ra.containsMouse || hov.hovered ? Theme.inner : Theme.soft(Theme.textPrimary, 0.03)
            Accessible.role: Accessible.ListItem; Accessible.name: m.name
            HoverHandler { id: hov }
            Txt { x: Theme.s2; y: Theme.px(6); width: parent.width - 2 * x - (used.visible ? used.width + Theme.s2 : 0); elide: Text.ElideMiddle; text: row.m.name; textFormat: Text.PlainText; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall }
            Txt { id: used; visible: row.m.missing || !row.m.used; anchors.right: parent.right; anchors.rightMargin: Theme.s2; y: Theme.px(7); text: row.m.missing ? "Missing" : "Unused"; color: row.m.missing ? Theme.orange : Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Wave { visible: !row.m.missing; x: Theme.s2; y: Theme.px(23); width: parent.width - 2 * x; height: Theme.px(20); office: p.app.engine; epoch: p.app.doc.epoch; source: row.m.id; from: 0; span: Math.max(1, row.m.frames); color: Theme.soft(Theme.secondary, 0.9) }
            Txt { x: Theme.s2; y: Theme.px(46); text: (row.m.channels === 1 ? "Mono" : row.m.channels === 2 ? "Stereo" : row.m.channels + " channels") + " · " + p.app.fmt(row.m.frames, "decimal", true); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            MouseArea {
                id: ra
                anchors.fill: parent
                hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: p.app.carry ? Qt.DragCopyCursor : Qt.OpenHandCursor
                property real x0; property real y0
                onPressed: (e) => { x0 = e.x; y0 = e.y }
                onPositionChanged: (e) => { if (!(pressedButtons & Qt.LeftButton) || !row.m.path) return; if (!p.app.carry && Math.hypot(e.x - x0, e.y - y0) < 6) return; p.app.carryAt = mapToItem(null, e.x, e.y); if (!p.app.carry) p.app.carry = { path: row.m.path, name: row.m.name } }
                onReleased: (e) => { if (p.app.carry) p.app.drop(); else if (e.button === Qt.RightButton) p.app.menuAt(ra, e.x, e.y, [{ text: "insert at playhead", icon: "plus", enabled: !!row.m.path, run: () => p.app.bringIn([row.m.path], p.app.now) }, { text: "show in files", icon: "folder", enabled: !!row.m.path, run: () => Os.detach(["shade-files", row.m.path]) }]) }
                onCanceled: p.app.carry = null
                onDoubleClicked: if (row.m.path) p.app.bringIn([row.m.path], p.app.now)
            }
            SmallButton { visible: hov.hovered && !!row.m.path; anchors.right: parent.right; anchors.rightMargin: Theme.px(4); anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(2); icon: "plus"; tip: "insert at playhead"; onClicked: p.app.bringIn([row.m.path], p.app.now) }
        }
    }
    Hollow { visible: !p.app.song.sources.length; y: head.height + Theme.s3; x: Theme.s3; width: parent.width - 2 * x; icon: "file-audio"; text: "Import audio files, or drop them on the tracks."; Button { icon: "folder-open"; text: "import"; onClicked: p.app.chooseMedia() } }
}
