import QtQuick
import Shade
import ShadeOffice

// Over everything: which project and sequence this is, and what is wanted wherever one is.
Item {
    id: b
    required property var app
    Row {
        id: left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(2)
        IconButton { visible: b.app.begun; compact: true; icon: b.app.home ? "arrow-left" : "house"; tip: b.app.home ? "back to project (Esc)" : "home (Ctrl+N)"; onClicked: b.app.home = !b.app.home }
        Item { width: Theme.s2; height: 1 }
        Txt {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Theme.px(280))
            text: b.app.starting ? "Video Editor" : b.app.doc.title
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong
            color: na.containsMouse ? Theme.primary : Theme.textPrimary
            Accessible.role: Accessible.Button; Accessible.onPressAction: b.app.project()
            MouseArea { id: na; anchors.fill: parent; enabled: b.app.can; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.app.project() }
            Tip { target: na; text: "project settings" }
        }
        Txt {
            visible: b.app.can
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Theme.s2
            text: b.app.slowly ? "working…" : b.app.doc.dirty ? "not saved" : ""
            color: Theme.textFaint; font.pixelSize: Theme.fsSmall
        }
    }
    // the sequences that are open
    Row {
        visible: b.app.can && b.app.doc.tabs.length > 0
        anchors.centerIn: parent
        spacing: Theme.px(2)
        Repeater {
            model: b.app.doc.tabs.length <= 1 ? 0 : b.app.doc.tabs.length
            delegate: Rectangle {
                id: tab
                required property int index
                readonly property var t: b.app.doc.tabs[index] || ({ name: "", on: false })
                width: Math.min(name.implicitWidth, Theme.px(160)) + Theme.px(24) + (shut.visible ? Theme.px(14) : 0); height: Theme.controlSm
                radius: Theme.rControl
                color: t.on ? Theme.selBg : ta.containsMouse ? Theme.inner : "transparent"
                Accessible.role: Accessible.PageTab
                function menu(x, y) {
                    const a = b.app, o = { item: t.id }, n = a.doc.tabs.length;
                    a.menuAt(tab, x, y, [{ text: "rename", icon: "pencil-simple", run: () => a.rename(tab.t.name, (s) => a.run("project.rename", { item: o.item, name: s })) }, { text: "reveal in media", icon: "crosshair", run: () => { a.library = "media"; a.showLibrary = true; Qt.callLater(() => a.reveal(o.item)) } }, null,
                        { text: "move left", icon: "arrow-left", enabled: tab.index > 0, run: () => a.run("sequence.moveTab", { item: o.item, index: tab.index - 1 }) }, { text: "move right", icon: "arrow-right", enabled: tab.index < n - 1, run: () => a.run("sequence.moveTab", { item: o.item, index: tab.index + 1 }) }, null,
                        { text: "close", icon: "x", run: () => a.run("sequence.close", o) }, { text: "close other sequences", icon: "x-circle", run: () => a.run("sequence.closeOthers", o) }]);
                }
                Accessible.name: t.name
                Accessible.onPressAction: b.app.run("sequence.open", { item: tab.t.id })
                Txt { id: name; x: Theme.px(12); width: parent.width - 2 * x - (shut.visible ? Theme.px(14) : 0); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: tab.t.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; color: tab.t.on ? Theme.textPrimary : Theme.textMuted }
                MouseArea { id: ta; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton; onClicked: (m) => { if (m.button === Qt.RightButton) tab.menu(m.x, m.y); else b.app.run(m.button === Qt.MiddleButton ? "sequence.close" : "sequence.open", { item: tab.t.id }) } }
                KeyTarget { onGo: b.app.run("sequence.open", { item: tab.t.id }) }
                SmallButton { id: shut; visible: tab.t.on; width: Theme.px(18); height: width; anchors.right: parent.right; anchors.rightMargin: Theme.px(5); anchors.verticalCenter: parent.verticalCenter; icon: "x"; tip: "close sequence"; onClicked: b.app.run("sequence.close", { item: tab.t.id }) }
            }
        }
    }
    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(4)
        visible: b.app.can
        // what goes on in the background
        Item {
            readonly property var j: b.app.jobs.find(j => !j.finished) || null
            visible: j !== null
            width: Theme.px(190); height: Theme.controlSm
            Txt { id: jt; width: parent.width - Theme.px(28); elide: Text.ElideRight; y: Theme.px(2); text: parent.j ? (parent.j.label || "Working").replace(/^Queue: /, "") : ""; textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
            Meter { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(5); width: jt.width; height: Theme.px(3); frac: parent.j ? parent.j.progress || 0 : 0 }
            SmallButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "x"; tip: "cancel"; onClicked: parent.j.outside ? b.app.ask("outside.act", { "do": "stop", id: parent.j.id }) : b.app.run("jobs.cancel", { job: parent.j.id }) }
        }
        IconButton { compact: true; icon: "arrow-u-up-left"; enabled: !!b.app.doc.undo; tip: b.app.doc.undo ? "undo: " + b.app.doc.undo + " (Ctrl+Z)" : "undo (Ctrl+Z)"; onClicked: b.app.run("edit.undo") }
        IconButton { compact: true; icon: "arrow-u-up-right"; enabled: !!b.app.doc.redo; tip: b.app.doc.redo ? "redo: " + b.app.doc.redo + " (Ctrl+Shift+Z)" : "redo (Ctrl+Shift+Z)"; onClicked: b.app.run("edit.redo") }
        Item { width: Theme.s1; height: 1 }
        IconButton { compact: true; icon: "binoculars"; tip: "find in project (Ctrl+F)"; onClicked: b.app.search() }
        IconButton { compact: true; icon: "magnifying-glass"; tip: "search commands (Ctrl+K)"; onClicked: b.app.find() }
        IconButton { compact: true; icon: "gear-six"; tip: "settings (Ctrl+,)"; onClicked: b.app.settings() }
        IconButton { compact: true; icon: "floppy-disk"; enabled: b.app.doc.dirty === true; tip: "save (Ctrl+S)"; onClicked: b.app.save() }
        Item { width: Theme.s1; height: 1 }
        Button { compact: true; kind: "primary"; icon: "export"; text: "export"; tip: "export video (Ctrl+E)"; onClicked: { b.app.page = "export"; b.app.showPanel = true } }
    }
}
