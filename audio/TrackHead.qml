import QtQuick
import Shade
import ShadeOffice

// The beginning of a track: its name, whether it is armed, heard or alone, its level, its automation.
Item {
    id: h
    required property var app
    required property var line
    property var row: ({ t: null, h: 0, y: 0, lane: "" })
    readonly property var t: row.t || ({ id: 0, name: "", kind: "audio", volume: 0, pan: [0], mute: false, solo: false, arm: false, monitor: false, lanes: [], inserts: [], channels: 1, clips: [] })
    readonly property bool audio: t.kind === "audio"
    readonly property bool roomy: row.h >= Theme.px(60)
    readonly property color ink: app.trackInk(row.t)
    readonly property var peak: app.meters.tracks[t.id] || [0, 0]
    function pick() { app.select({ tracks: [t.id] }) }
    function menu(x, y) {
        const a = app, one = { tracks: [t.id] }, n = a.tracks.findIndex(q => q.id === h.t.id), id = t.id;
        a.menuAt(h, x, y, [
            audio ? { text: "open in waveform view", icon: "=audiowave", run: () => a.focusOn(id) } : undefined,
            { text: "rename…", icon: "pencil-simple", run: () => a.rename(t.name, (s) => a.run("track.rename", { track: id, name: s })) },
            { text: "duplicate", icon: "=audioduplicate", run: () => a.run("track.duplicate", one) },
            { text: "move up", icon: "arrow-up", enabled: n > 0, run: () => a.run("track.move", { track: id, to: n - 1 }) }, { text: "move down", icon: "arrow-down", enabled: n < a.tracks.length - 1, run: () => a.run("track.move", { track: id, to: n + 1 }) }, null,
            audio ? { text: t.channels === 1 ? "convert to stereo" : "convert to mono", icon: t.channels === 1 ? "circles-three" : "circle", run: () => a.run("track.change_width", { tracks: [id], format: t.channels === 1 ? "stereo" : "mono" }) } : undefined,
            audio && t.channels === 2 ? { text: "split into mono", icon: "=audioungroup", run: () => a.run("track.split_into_mono", one) } : undefined,
            { text: t.invert ? "restore phase" : "invert phase", icon: "=audioinvert", run: () => a.run("mix.phase_invert", { tracks: [id], value: !t.invert }) },
            audio ? { text: "commit effects", icon: "=audioconsolidate", enabled: t.inserts.length > 0, run: () => a.run("track.commit", one) } : undefined, null,
            { text: "delete track", icon: "trash", run: () => a.run("track.delete", one) }].filter(q => q !== undefined));
    }
    Rectangle { anchors.fill: parent; anchors.rightMargin: Theme.px(2); radius: Theme.px(3); color: h.app.chosenTracks.has(h.t.id) ? Theme.selBg : hm.containsMouse ? Theme.soft(Theme.textPrimary, 0.05) : Theme.soft(Theme.textPrimary, 0.02) }
    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: (e) => { h.pick(); if (e.button === Qt.RightButton) h.menu(e.x, e.y); h.app.back(true) } onDoubleClicked: if (h.audio) h.app.focusOn(h.t.id); onWheel: (w) => { h.line.down = Math.max(0, Math.min(h.line.maxDown, h.line.down - (w.pixelDelta.y || w.angleDelta.y / 2))) } }
    Rectangle { width: Theme.px(3); y: Theme.px(3); height: h.row.h - 2 * y; radius: 1; color: h.ink; opacity: h.t.mute ? 0.35 : 1 }
    Icon { id: ki; visible: !h.audio; x: Theme.px(10); y: h.roomy ? Theme.px(8) : (h.row.h - height) / 2; name: h.t.kind === "master" ? "=audiomixer" : h.t.kind === "aux" ? "=audiobus" : "music-notes"; size: Theme.px(13); color: Theme.textMuted }
    Txt { x: ki.visible ? Theme.px(28) : Theme.px(10); y: h.roomy ? Theme.px(6) : (h.row.h - height) / 2; width: (h.roomy ? more.x : keys.x) - x - Theme.px(4); elide: Text.ElideRight; text: h.t.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; color: h.t.mute ? Theme.textFaint : Theme.textPrimary }
    SmallButton { id: more; visible: h.roomy && (hm.containsMouse || hov.hovered); anchors.right: parent.right; anchors.rightMargin: Theme.px(14); y: Theme.px(3); icon: "dots-three"; tip: "track options"; onClicked: h.menu(x, y + height) }
    HoverHandler { id: hov }
    Row {
        id: keys
        x: h.roomy ? Theme.px(6) : h.width - width - Theme.px(14); y: h.roomy ? Theme.px(25) : (h.row.h - height) / 2
        SmallButton { visible: h.audio; icon: "record"; on: false; tip: h.t.arm ? "disarm recording" : "arm for recording"; onClicked: h.app.run("mix.record_arm", { tracks: [h.t.id], value: !h.t.arm })
            Rectangle { visible: h.t.arm; anchors.centerIn: parent; width: Theme.px(10); height: width; radius: width / 2; color: Theme.red } }
        SmallButton { visible: h.audio && h.roomy; icon: "=audiomonitor"; on: h.t.monitor === true; tip: "input monitoring"; onClicked: h.app.run("mix.input_monitor", { tracks: [h.t.id], value: !h.t.monitor }) }
        SmallButton { icon: h.t.mute ? "speaker-x" : "speaker-high"; on: h.t.mute === true; tip: h.t.mute ? "unmute" : "mute"; onClicked: h.app.run("mix.mute", { tracks: [h.t.id], value: !h.t.mute }) }
        SmallButton { visible: h.t.kind !== "master"; icon: "headphones"; on: h.t.solo === true; tip: "solo"; onClicked: h.app.run("mix.solo", { tracks: [h.t.id], value: !h.t.solo }) }
        SmallButton { visible: h.roomy; icon: "=audioautomation"; on: h.row.lane.length > 0; tip: "automation"; onClicked: h.line.openLane(h.t.id, h.row.lane.length ? "" : "volume") }
        SmallButton { visible: h.roomy; icon: "=audiorack"; on: h.t.inserts.length > 0; tip: h.t.inserts.length ? "effects rack: " + h.t.inserts.length + (h.t.inserts.length === 1 ? " effect" : " effects") : "effects rack"; onClicked: { h.pick(); h.app.openPage("rack") } }
    }
    // its level
    Slide {
        id: vol
        visible: h.row.h >= Theme.px(78)
        x: Theme.px(9); y: Theme.px(52); width: h.width - x - Theme.px(18)
        bare: true; wheel: false; discrete: false; trackH: Theme.px(14)
        from: 0; to: 1; step: 0.001; resetTo: h.app.faderPos(0); fill: h.ink
        format: (v) => h.app.dB(h.app.faderDb(v))
        parse: (n) => n.length ? h.app.faderPos(Math.max(-144, Math.min(12, n[0]))) : NaN
        onMoved: (v) => h.app.live("mix.volume", { tracks: [h.t.id], db: h.app.faderDb(v) }, false)
        onDone: (v) => h.app.live("mix.volume", { tracks: [h.t.id], db: h.app.faderDb(v) }, true)
        Binding on value { value: h.app.faderPos(h.t.volume); when: !vol.pressed }
        Accessible.name: h.t.name + " volume"
    }
    // how loud it is now
    Row {
        anchors.right: parent.right; anchors.rightMargin: Theme.px(4); y: Theme.px(4); spacing: 1
        Repeater { model: h.t.channels > 1 ? 2 : 1; delegate: Rectangle { required property int index; width: h.t.channels > 1 ? Theme.px(3) : Theme.px(5); height: h.row.h - Theme.px(8); radius: 1; color: Theme.inner; readonly property real v: h.app.meterPos(h.peak[index]); Rectangle { anchors.bottom: parent.bottom; width: parent.width; radius: 1; height: Math.round(parent.height * parent.v); color: h.peak[parent.index] >= 1 ? Theme.red : parent.v > 0.9 ? Theme.yellow : h.ink } } }
    }
    // which setting its automation is of
    Drop {
        id: what
        visible: h.row.lane.length > 0
        anchors.verticalCenter: undefined
        x: Theme.px(9); y: h.row.h + Theme.px(5); width: h.width - x - Theme.px(18); implicitWidth: 0; implicitHeight: Theme.px(24)
        options: h.app.laneChoices(h.row.t)
        current: { const o = options.find(o => o.value === h.row.lane); return o ? o.text : "" }
        onPicked: (i, v) => h.line.openLane(h.t.id, v)
    }
    SmallButton { visible: what.visible && h.t.lanes.some(l => l.param === h.row.lane); x: Theme.px(6); y: h.row.h + Theme.px(30); icon: "eraser"; tip: "clear automation"; onClicked: h.app.tweak({ "do": "lane", track: h.t.id, param: h.row.lane, points: [] }, true) }
    // its height
    MouseArea {
        y: h.row.h - Theme.px(4); width: parent.width; height: Theme.px(6)
        z: 3
        cursorShape: Qt.SplitVCursor; preventStealing: true
        property real was; property real y0
        onPressed: (e) => { was = h.row.h; y0 = mapToItem(h.line, 0, e.y).y }
        onPositionChanged: (e) => h.line.setTall(h.t.id, was + mapToItem(h.line, 0, e.y).y - y0)
    }
}
