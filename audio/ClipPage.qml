import QtQuick
import Shade
import ShadeOffice

// What the chosen clip is set to; without one, what the track is.
PanelPage {
    id: page
    required property var app
    readonly property var none: ({ id: 0, name: "", start: 0, length: 0, gain: 0, env: [], source: 0, channels: 1, offset: 0, stretch: 1, kind: "", fadeIn: { length: 0, shape: "Linear", bend: 0 }, fadeOut: { length: 0, shape: "Linear", bend: 0 }, muted: false, locked: false })
    readonly property var c: app.clip || none
    readonly property var t: app.track
    readonly property var src: Array.from(app.song.sources).find(s => s.id === c.source) || null
    readonly property var shapes: [["linear", "Linear"], ["equal power", "Equal power"], ["s-curve", "S-curve"], ["exponential", "Exponential"], ["logarithmic", "Logarithmic"]]
    function shapeOf(f) { const s = String(f.shape).toLowerCase().replace(/[^a-z]/g, ""); return shapes.find(x => x[0].replace(/[^a-z]/g, "") === s) || shapes[0] }
    component TimeLine: Item {
        id: tl
        property string name
        property real at: 0
        signal typed(real v)
        width: parent ? parent.width : 0; height: Theme.px(28)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: tl.name; font.pixelSize: Theme.fsSmall }
        ValueBox { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(112); size: Theme.fsSmall; name: tl.name; text: page.app.fmt(tl.at); onTyped: (n, w) => { const v = page.app.readTime(w, tl.at); if (!isNaN(v)) tl.typed(v) } }
    }
    component FadeLines: Column {
        id: fl
        property string side: "in"
        readonly property var f: side === "in" ? page.c.fadeIn : page.c.fadeOut
        width: parent ? parent.width : 0
        spacing: Theme.px(2)
        function put(o, last) { page.app.live("edit.fades_create", Object.assign({ clip: page.c.id, side: side, length: f.length, shape: page.shapeOf(f)[0], curvature: f.bend }, o), last) }
        TimeLine { name: fl.side === "in" ? "Fade in" : "Fade out"; at: fl.f.length; onTyped: (v) => fl.put({ length: Math.min(v, page.c.length) }, true) }
        Item { visible: fl.f.length > 0; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Shape"; font.pixelSize: Theme.fsSmall; color: Theme.textMuted } Drop { anchors.right: parent.right; width: Theme.px(150); implicitWidth: 0; implicitHeight: Theme.px(26); options: page.shapes.map(s => ({ text: s[1], value: s[0] })); current: page.shapeOf(fl.f)[1]; onPicked: (i, v) => fl.put({ shape: v }, true) } }
        SlideLine { visible: fl.f.length > 0; width: parent.width; name: "curve"; nameW: Theme.px(84); from: -1; to: 1; step: 0.01; bipolar: true; resetTo: 0; value: fl.f.bend; format: (v) => v.toFixed(2).replace("-", "−"); parse: (n) => n.length ? n[0] : NaN; onMoved: (v) => fl.put({ curvature: v }, false); onDone: (v) => fl.put({ curvature: v }, true) }
    }
    // ── the clip
    Part {
        visible: page.app.clip !== null
        icon: "=audiowave"; text: "clip"; context: page.app.sel.clips.length > 1 ? page.app.sel.clips.length + " selected" : ""
        Field { width: parent.width; implicitHeight: Theme.px(30); text: page.c.name; Accessible.name: "Clip name"; input.onEditingFinished: if (text.trim().length && text !== page.c.name) page.app.run("clip.rename", { clip: page.c.id, name: text.trim() }); onAccepted: page.app.back(true); onEscaped: { text = page.c.name; page.app.back(true) } }
        TimeLine { name: "Start"; at: page.c.start; onTyped: (v) => page.app.run("edit.move_clips", { clips: [page.c.id], to: v }) }
        TimeLine { name: "End"; at: page.c.start + page.c.length; onTyped: (v) => page.app.run("edit.trim_clip", { clip: page.c.id, end: v }) }
        TimeLine { name: "Duration"; at: page.c.length; onTyped: (v) => page.app.run("edit.trim_clip", { clip: page.c.id, end: page.c.start + v }) }
        SlideLine { visible: page.c.kind === "audio"; width: parent.width; name: "clip gain"; nameW: Theme.px(84); from: -36; to: 24; step: 0.1; bipolar: true; resetTo: 0; value: page.c.gain; format: (v) => page.app.dB(v) + " dB"; parse: (n) => n.length ? n[0] : NaN; onMoved: (v) => page.app.live("clip.gain", { clips: Array.from(page.app.sel.clips), db: v }, false); onDone: (v) => page.app.live("clip.gain", { clips: Array.from(page.app.sel.clips), db: v }, true) }
        Choices {
            width: parent.width; flat: true; columns: 6
            model: [{ icon: page.c.muted ? "speaker-x" : "=audiomuteclip", tip: page.c.muted ? "unmute clip" : "mute clip", on: page.c.muted === true, id: "edit.mute_clips" }, { icon: "lock-simple", tip: page.c.locked ? "unlock clip" : "lock clip", on: page.c.locked === true, id: "clip.edit_lock" }, { icon: "=audioduplicate", tip: "duplicate", id: "edit.duplicate" },
                page.c.group ? { icon: "=audioungroup", tip: "ungroup clips", id: "clip.ungroup" } : { icon: "=audiogroup", tip: "group clips", enabled: page.app.sel.clips.length > 1, id: "clip.group" }, { icon: "=audioconsolidate", tip: "consolidate clips", id: "edit.consolidate" }, { icon: "=audioheal", tip: "heal separation", id: "edit.heal" }]
            onPicked: (i, m) => page.app.run(m.id)
        }
    }
    Part { visible: page.app.clip !== null && page.c.kind === "audio"; icon: "=audiofadein"; text: "fades"; FadeLines { side: "in" } FadeLines { side: "out" } }
    Part {
        visible: page.app.clip !== null && page.src !== null
        icon: "file-audio"; text: "source"; fold: true; key: "audio/source"
        FactLine { name: "File"; value: page.src ? page.src.name : "" }
        FactLine { name: "Format"; value: page.src ? (page.src.channels === 1 ? "Mono" : page.src.channels === 2 ? "Stereo" : page.src.channels + " channels") + ", " + page.src.rate / 1000 + " kHz" : "" }
        FactLine { name: "Length"; value: page.src ? page.app.fmt(page.src.frames) : "" }
        ListRow { visible: !!page.src && !!page.src.path; icon: "folder"; text: "Show in files"; onClicked: Os.detach(["shade-files", page.src.path]) }
    }
    // ── the track
    Part {
        visible: page.t !== null
        icon: "=audiotrack"; text: "track"
        Field { width: parent.width; implicitHeight: Theme.px(30); text: page.t ? page.t.name : ""; Accessible.name: "Track name"; input.onEditingFinished: if (page.t && text.trim().length && text !== page.t.name) page.app.run("track.rename", { track: page.t.id, name: text.trim() }); onAccepted: page.app.back(true); onEscaped: { text = page.t.name; page.app.back(true) } }
        SlideLine { width: parent.width; name: "volume"; nameW: Theme.px(84); from: 0; to: 1; step: 0.001; resetTo: page.app.faderPos(0); value: page.t ? page.app.faderPos(page.t.volume) : 0; format: (k) => page.app.dB(page.app.faderDb(k)) + " dB"; parse: (n) => n.length ? page.app.faderPos(n[0]) : NaN; onMoved: (k) => page.app.live("mix.volume", { tracks: [page.t.id], db: page.app.faderDb(k) }, false); onDone: (k) => page.app.live("mix.volume", { tracks: [page.t.id], db: page.app.faderDb(k) }, true) }
        Repeater { model: page.t && page.t.kind !== "master" ? page.t.pan.length : 0; delegate: SlideLine { required property int index; name: page.t && page.t.pan.length > 1 ? (index ? "pan right" : "pan left") : "pan"; width: parent.width; nameW: Theme.px(84); from: -1; to: 1; step: 0.01; bipolar: true; resetTo: page.t && page.t.pan.length > 1 ? (index ? 1 : -1) : 0; value: page.t ? page.t.pan[index] || 0 : 0; format: page.app.panText; parse: (n, w) => n.length ? (/l/i.test(w) ? -Math.abs(n[0]) : n[0]) / 100 : 0; onMoved: (v) => page.app.live("mix.pan", { tracks: [page.t.id], pan: v, index: index }, false); onDone: (v) => page.app.live("mix.pan", { tracks: [page.t.id], pan: v, index: index }, true) } }
        SwitchLine { visible: page.t && page.t.kind !== "master"; name: "phase invert"; on: page.t ? page.t.invert === true : false; onToggled: (v) => page.app.run("mix.phase_invert", { tracks: [page.t.id], value: v }) }
    }
    Hollow { visible: page.t === null && page.app.clip === null; icon: "=audiotrack"; text: "Select a clip or a track to see its properties." }
}
