import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// Over everything: adding, how far the queue is, start and stop.
Item {
    id: b
    required property var app
    property int leaving: 0                 // seconds until the computer sleeps or turns off
    signal stay()
    Row {
        id: left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        IconButton { compact: true; icon: "sliders-horizontal"; checked: b.app.showPresets; tip: "presets (Ctrl+B)"; onClicked: b.app.showPresets = !b.app.showPresets }
        Button { compact: true; icon: "plus"; text: "add videos"; tip: "add videos (Ctrl+O)"; onClicked: b.app.chooseFiles() }
        IconButton { compact: true; icon: "folder-open"; tip: "add a folder or disc"; onClicked: b.app.chooseFolder("add a folder or disc", (f) => b.app.add([f])) }
        IconButton { id: eye; compact: true; icon: "eye"; checked: Array.from(b.app.watched).some(w => w.on); tip: "watch folders"; onClicked: folders.open() }
        Txt { visible: b.app.scanning.length > 0; anchors.verticalCenter: parent.verticalCenter; text: "Reading " + b.app.nameOf(b.app.scanning) + (b.app.scans.length ? ", " + b.app.scans.length + " more" : "") + "…"; textFormat: Text.PlainText; width: Math.min(implicitWidth, Theme.px(320)); elide: Text.ElideMiddle; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    // how far all of it is
    Row {
        visible: b.app.busy && b.leaving === 0
        anchors.right: right.left; anchors.rightMargin: Theme.s4; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Txt { anchors.verticalCenter: parent.verticalCenter; text: b.app.resting ? "Paused" : b.app.runs.length + " encoding, " + b.app.waiting + " waiting"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Meter { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(140); frac: b.app.whole; fill: b.app.resting ? Theme.tick : Theme.primary }
        Txt { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(36); text: Math.round(b.app.whole * 100) + "%"; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
    }
    Row {
        visible: b.leaving > 0
        anchors.right: right.left; anchors.rightMargin: Theme.s4; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Txt { anchors.verticalCenter: parent.verticalCenter; text: (b.app.after === "off" ? "Shutting down in " : "Going to sleep in ") + b.leaving + " s"; color: Theme.orange; font.weight: Theme.wStrong }
        Button { compact: true; text: "cancel"; onClicked: b.stay() }
    }
    Row {
        id: right
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        IconButton { id: more; compact: true; icon: "gear-six"; checked: b.app.after.length > 0; tip: "queue options"; onClicked: {
            const a = b.app, n = (k) => ({ text: k === 1 ? "one at a time" : k + " at the same time", icon: a.many === k ? "check" : "", run: () => a.many = k }), w = (t, v) => ({ text: t, icon: a.after === v ? "check" : "", run: () => a.after = v });
            a.menuAt(more, more.width - Theme.px(236), more.height + Theme.px(4), [n(1), n(2), n(3), n(4), null, w("when done: nothing", ""), w("when done: sleep", "sleep"), w("when done: shut down", "off"), null,
                { text: "remove finished", icon: "broom", enabled: a.all.some(o => o.state === "done"), run: () => a.clearDone() }, { text: "import presets…", icon: "download-simple", run: () => a.importPresets() }]);
        } }
        IconButton { visible: b.app.busy; compact: true; icon: "stop"; tip: "stop encoding"; onClicked: b.app.stopAll() }
        Button { compact: true; kind: "primary"; icon: b.app.busy && !b.app.resting ? "pause" : "play"; text: b.app.busy ? (b.app.resting ? "resume" : "pause") : "start queue"; enabled: b.app.busy || b.app.waiting > 0; opacity: enabled ? 1 : 0.4; tip: "start or pause (Ctrl+Return)"; onClicked: b.app.busy && !b.app.resting ? b.app.pause(true) : b.app.start() }
        IconButton { compact: true; icon: "info"; checked: b.app.showSettings; tip: "output settings (Ctrl+I)"; onClicked: b.app.showSettings = !b.app.showSettings }
    }
    Popup {
        id: folders
        parent: eye
        y: eye.height + Theme.px(4)
        width: Theme.px(460); padding: Theme.s3
        background: Frost { follow: folders; deep: true }
        function put(i, o) { const l = Array.from(b.app.watched).map(w => Object.assign({}, w)); if (o) Object.assign(l[i], o); else l.splice(i, 1); b.app.watch(l) }
        contentItem: Column {
            spacing: Theme.s2
            Txt { text: "Watch folders"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            Txt { width: parent.width; wrapMode: Text.Wrap; text: "New videos in these folders are encoded while Encoder is open. Videos already there are left alone."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: Array.from(b.app.watched)
                delegate: Item {
                    id: w
                    required property var modelData
                    required property int index
                    width: parent.width; height: Theme.px(34)
                    Toggle { id: tg; anchors.verticalCenter: parent.verticalCenter; on: w.modelData.on; onToggled: (v) => folders.put(w.index, { on: v }) }
                    Txt { anchors.left: tg.right; anchors.leftMargin: Theme.s2; anchors.right: with_.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; text: b.app.short(w.modelData.path); textFormat: Text.PlainText; font.weight: Theme.wStrong }
                    Drop { id: with_; anchors.right: del.left; anchors.rightMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(190); implicitHeight: Theme.px(26); searchable: true; options: b.app.presets.map(p => p.name); current: w.modelData.preset; onPicked: (i, v) => folders.put(w.index, { preset: v }) }
                    SmallButton { id: del; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "x"; tip: "stop watching"; onClicked: folders.put(w.index, null) }
                }
            }
            Button { compact: true; icon: "plus"; text: "add folder"; onClicked: { folders.close(); b.app.chooseFolder("watch a folder", (f) => { if (!Array.from(b.app.watched).some(w => w.path === f)) b.app.watch(Array.from(b.app.watched).concat([{ path: f, preset: b.app.usual, on: true }])); folders.open() }) } }
        }
    }
}
