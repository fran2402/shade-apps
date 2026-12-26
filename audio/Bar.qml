import QtQuick
import Shade
import ShadeOffice

// Over everything: which session this is, and what is wanted wherever one is.
Item {
    id: b
    required property var app
    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(2)
        IconButton { visible: b.app.begun; compact: true; icon: b.app.home ? "arrow-left" : "house"; tip: b.app.home ? "back to session (Esc)" : "home (Ctrl+N)"; onClicked: b.app.home = !b.app.home }
        Item { width: Theme.s2; height: 1 }
        Txt { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, Theme.px(320)); text: b.app.starting ? "Audio" : b.app.doc.title; textFormat: Text.PlainText; elide: Text.ElideMiddle; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Txt { visible: b.app.can; anchors.verticalCenter: parent.verticalCenter; leftPadding: Theme.s2; text: b.app.slowly ? "working…" : b.app.doc.dirty ? "not saved" : ""; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
    }
    // the tracks, when one of them is large
    Row {
        visible: b.app.can && b.app.focused && b.app.tracks.length > 1
        anchors.centerIn: parent
        spacing: Theme.px(6)
        IconButton { compact: true; icon: "caret-left"; enabled: b.app.tracks.indexOf(b.app.track) > 0; tip: "previous track"; onClicked: b.app.focusOn(b.app.tracks[b.app.tracks.indexOf(b.app.track) - 1].id) }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(9); height: width; radius: width / 2; color: b.app.trackInk(b.app.track) }
        Txt { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, Theme.px(200)); elide: Text.ElideRight; text: b.app.track ? b.app.track.name : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
        IconButton { compact: true; icon: "caret-right"; readonly property var next: b.app.tracks[b.app.tracks.indexOf(b.app.track) + 1] || null; enabled: next !== null && next.kind === "audio"; tip: "next track"; onClicked: b.app.focusOn(next.id) }
    }
    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(4)
        visible: b.app.can
        Item {
            readonly property var j: b.app.jobs.find(j => !j.finished) || null
            visible: j !== null
            width: Theme.px(190); height: Theme.controlSm
            Txt { id: jt; width: parent.width - Theme.px(28); elide: Text.ElideMiddle; y: Theme.px(2); text: parent.j ? "Exporting " + parent.j.name : ""; textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
            Meter { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(5); width: jt.width; height: Theme.px(3); frac: parent.j ? parent.j.progress : 0 }
            SmallButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "x"; tip: "cancel export"; onClicked: b.app.ask("export.cancel", { id: parent.j.id }) }
        }
        IconButton { compact: true; icon: "arrow-u-up-left"; enabled: !!b.app.doc.undo; tip: b.app.doc.undo ? "undo: " + b.app.stepName(b.app.doc.undo) + " (Ctrl+Z)" : "undo (Ctrl+Z)"; onClicked: b.app.run("edit.undo") }
        IconButton { compact: true; icon: "arrow-u-up-right"; enabled: !!b.app.doc.redo; tip: b.app.doc.redo ? "redo: " + b.app.stepName(b.app.doc.redo) + " (Ctrl+Shift+Z)" : "redo (Ctrl+Shift+Z)"; onClicked: b.app.run("edit.redo") }
        Item { width: Theme.s1; height: 1 }
        IconButton { compact: true; icon: "magnifying-glass"; tip: "search commands (Ctrl+K)"; onClicked: b.app.find() }
        IconButton { compact: true; icon: "gear-six"; tip: "settings (Ctrl+,)"; onClicked: b.app.settings() }
        IconButton { compact: true; icon: "floppy-disk"; enabled: b.app.doc.dirty === true; tip: "save (Ctrl+S)"; onClicked: b.app.save() }
        Item { width: Theme.s1; height: 1 }
        Button { compact: true; kind: "primary"; icon: "export"; text: "export"; tip: "export audio (Ctrl+E)"; onClicked: { b.app.openPage("export") } }
    }
}
