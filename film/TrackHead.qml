import QtQuick
import Shade
import ShadeOffice

// The beginning of a track: what it is called, whether it is seen or heard, whether it can be touched.
Item {
    id: h
    required property var app
    required property var line
    property var row: ({ kind: "video", t: null })
    readonly property var t: row.t || ({ id: 0, tag: "", name: "", on: true, locked: false })
    readonly property bool audio: row.kind === "audio"
    readonly property bool cap: row.kind === "captions"
    readonly property color ink: line.inkOf(row)
    readonly property bool roomy: height >= Theme.px(46)
    function set(o) { app.run(cap ? "captions.setTrack" : "timeline.setTrack", Object.assign({ track: t.id }, o)) }
    function menu(x, y) {
        const a = app, id = t.id, tag = t.tag, v = h.row.kind === "video";
        if (cap) { a.menuAt(h, x, y, [
            { text: "rename", icon: "pencil-simple", run: () => a.rename(t.name, (n) => a.run("captions.setTrack", { track: id, name: n })) },
            { text: "show volume lines", icon: "list", run: () => { a.library = "words"; a.showLibrary = true; Store.setValue("film/captions", true) } }, null,
            { text: "delete track", icon: "trash", run: () => a.run("captions.deleteTrack", { track: id }) }]); return }
        a.menuAt(h, x, y, [
            { text: "rename", icon: "pencil-simple", run: () => a.rename(t.name || tag, (n) => a.run("timeline.setTrack", { track: id, name: n })) },
            { text: "color", icon: "tag", run: () => Qt.callLater(() => a.menuAt(h, x, y, a.inkMenu("automatic", (n) => a.run("timeline.setTrack", { track: id, label: n }), String(t.color || "").slice(1)))) },
            { text: "select all on track", icon: "selection-all", run: () => a.run("timeline.select", { clips: Array.from(t.clips).map(c => c.id), linked: false }) },
            { text: "previous gap", icon: "caret-left", run: () => a.run("sequence.goToPrevGapInTrack", { track: tag }) },
            { text: "next gap", icon: "caret-right", run: () => a.run("sequence.goToNextGapInTrack", { track: tag }) },
            { text: "close gaps", icon: "arrows-in-line-horizontal", run: () => a.run("sequence.closeGap", { track: id }) }, null,
            { text: v ? "add track above" : "add track below", icon: "plus", run: () => a.run("sequence.addTracks", v ? { video: 1, videoAfter: tag } : { video: 0, audio: 1, audioAfter: tag }) },
            { text: "taller track", icon: "arrows-out-line-vertical", run: () => h.line.setTall(h.row, h.height * 1.5) },
            { text: "shorter track", icon: "arrows-in-line-vertical", run: () => h.line.setTall(h.row, h.height / 1.5) }, null,
            { text: "delete track", icon: "trash", run: () => a.run("sequence.deleteTrack", { track: id }) },
            { text: "delete empty tracks", icon: "broom", run: () => a.run("sequence.deleteTracks", { video: "empty", audio: "empty" }) }]);
    }
    Rectangle { anchors.fill: parent; anchors.rightMargin: Theme.px(2); color: hm.containsMouse ? Theme.soft(Theme.textPrimary, 0.05) : "transparent"; radius: Theme.px(3) }
    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: (e) => { if (e.button === Qt.RightButton) h.menu(e.x, e.y); h.app.back(true) } onDoubleClicked: h.app.rename(h.t.name || h.t.tag, (n) => h.set({ name: n })) }
    // where the clip that is looked at goes
    Rectangle {
        id: patch
        visible: h.app.sourceShown && !h.cap
        width: Theme.px(20); height: Theme.px(18); radius: Theme.px(3)
        x: Theme.px(2); y: h.roomy ? Theme.px(5) : (h.height - height) / 2
        color: h.t.source ? Theme.primary : pm.containsMouse ? Theme.hoverBg : Theme.inner
        Icon { anchors.centerIn: parent; name: "arrow-right"; size: Theme.px(11); color: h.t.source ? Theme.primaryInk : Theme.textMuted }
        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: h.app.run("timeline.setTargeting", { track: h.t.id, sourcePatch: !h.t.source }) }
        Tip { target: pm; text: (h.audio ? "audio" : "video") + " from the source monitor goes to this track" }
    }
    Rectangle {
        id: tag
        x: patch.visible ? patch.x + patch.width + Theme.px(3) : Theme.px(4); y: h.roomy ? Theme.px(5) : (h.height - height) / 2
        width: Theme.px(26); height: Theme.px(18); radius: Theme.px(3)
        color: h.t.target ? Theme.selBg : tm.containsMouse ? Theme.hoverBg : "transparent"
        border.width: 1; border.color: h.t.target ? Theme.soft(Theme.primary, 0.6) : Theme.line
        Txt { anchors.centerIn: parent; text: h.t.tag; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy; color: h.t.target ? Theme.textPrimary : Theme.textMuted }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; enabled: !h.cap; cursorShape: Qt.PointingHandCursor; onClicked: h.app.run("timeline.setTargeting", { track: h.t.id, targeted: !h.t.target }) }
        Tip { target: tm; text: h.t.target ? "Track targeted for paste and split" : "Track not targeted for paste and split" }
    }
    Rectangle { x: 0; width: Theme.px(2); y: Theme.px(3); height: parent.height - 2 * y; radius: 1; color: h.ink; opacity: h.t.on === false || h.t.muted ? 0.35 : 1 }
    Txt { x: tag.x + tag.width + Theme.px(6); anchors.verticalCenter: tag.verticalCenter; width: (h.roomy ? h.width - Theme.px(12) : keys.x) - x; elide: Text.ElideRight; text: h.t.name && h.t.name !== h.t.tag ? h.t.name : h.cap ? h.t.format || "Captions" : h.audio ? "Sound" : "Picture"; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; color: h.t.on === false || h.t.muted ? Theme.textFaint : Theme.textBody }
    Row {
        id: keys
        anchors.right: parent.right; anchors.rightMargin: Theme.px(10)
        y: h.roomy ? tag.y + tag.height + Theme.px(2) : (h.height - height) / 2
        SmallButton { visible: h.roomy && !h.cap; icon: "arrows-left-right"; on: h.t.sync === true; tip: h.t.sync ? "sync lock on: shifts with ripple edits" : "sync lock off: stays during ripple edits"; onClicked: h.set({ syncLock: !h.t.sync }) }
        SmallButton { visible: h.roomy || h.t.locked === true; icon: h.t.locked ? "lock-simple" : "lock-simple-open"; on: h.t.locked === true; tip: h.t.locked ? "unlock" : "lock"; onClicked: h.set({ locked: !h.t.locked }) }
        SmallButton { visible: h.audio && h.roomy; icon: "headphones"; on: h.t.solo === true; tip: "solo"; onClicked: h.set({ solo: !h.t.solo }) }
        SmallButton { icon: h.audio ? (h.t.muted ? "speaker-x" : "speaker-high") : h.t.on === false ? "eye-slash" : "eye"; tip: h.audio ? (h.t.muted ? "unmute" : "mute") : h.t.on === false ? "show" : "hide"; onClicked: h.set(h.audio ? { muted: !h.t.muted } : { enabled: h.t.on === false }) }
    }
    // how loud it is now
    Rectangle {
        visible: h.audio
        anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
        y: Theme.px(4); width: Theme.px(3); height: parent.height - 2 * y; radius: 1
        color: Theme.inner
        readonly property var m: h.app.meters[h.t.id] || [0]
        readonly property real v: h.line.meterOf(Math.max.apply(null, Array.from(m).concat([0])))
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; radius: 1; height: Math.round(parent.height * parent.v); color: parent.v > 0.98 ? Theme.red : h.ink }
    }
    // its height
    MouseArea {
        visible: !h.cap
        anchors.bottom: parent.bottom; anchors.bottomMargin: -Theme.px(3)
        width: parent.width; height: Theme.px(6)
        z: 3
        cursorShape: Qt.SplitVCursor
        preventStealing: true
        property real was; property real y0
        onPressed: (e) => { was = h.height; y0 = mapToItem(h.line, 0, e.y).y }
        onPositionChanged: (e) => h.line.setTall(h.row, was + mapToItem(h.line, 0, e.y).y - y0)
    }
}
