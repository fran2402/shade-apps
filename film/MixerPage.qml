import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Every sound track as a strip: its level beside its meter, where it comes from, what is on it. A
// strip opens under the faders for its effects and where it is sent.
Item {
    id: page
    required property var app
    readonly property var m: app.mixer
    readonly property var all: m ? Array.from(m.strips) : []
    readonly property var strips: !clips ? all : all.filter(s => !s.sub).map(s => Object.assign({}, s, { db: s.under ? s.under.db : 0, pan: s.under ? s.under.pan : 0, name: s.under ? s.under.name : "no clip at playhead", mode: s.clipMode, effects: [], none: !s.under }))
    readonly property string pre: clips ? "clip." : ""
    readonly property var modes: [["Off", "Off"], ["Read", "Read"], ["Touch", "Touch"], ["Latch", "Latch"], ["Write", "Write"]]
    readonly property bool writes: all.some(s => /Touch|Latch|Write/.test(clips ? s.clipMode : s.mode)) || !clips && m !== null && /Touch|Latch|Write/.test(m.mode)
    property bool clips: false              // the clips under the playhead instead of their tracks
    property string open: ""                // the tag of the strip looked into
    readonly property var o: open === "Mix" ? (m ? { tag: "Mix", id: 0, name: "Mix", db: m.db, pan: 0, lanes: m.lanes || {}, effects: m.effects || [], sends: [], mode: m.mode, sub: false } : null) : strips.find(s => s.tag === open) || null
    function set(tag, v) {
        const s = strips.find(x => x.tag === tag);
        if (clips && s && s.under && (v.volumeDb !== undefined || v.pan !== undefined)) app.run("clipMixer.set", { clip: s.under.id, effect: v.pan !== undefined ? "panner" : "volume", param: v.pan !== undefined ? "balance" : "level", value: v.pan !== undefined ? v.pan : v.volumeDb });
        else app.run("mixer.setStrip", Object.assign({ strip: tag }, v));
    }
    readonly property real side: (Math.max(width, Theme.px(200)) - 2 * Theme.s2) / Math.max(4, Math.min(5, strips.length + 1))
    component Fader: Item {
        id: f
        property var s: ({ id: 0, tag: "", name: "", db: 0, pan: 0, muted: false, solo: false, effects: [], mode: "Read" })
        property bool mix: false
        readonly property color ink: { const l = page.app.hasSeq ? Array.from(page.app.seq.audio) : [], n = l.findIndex(t => t.id === s.id); return n < 0 ? Theme.textMuted : l[n].color ? page.app.tone(l[n].color) : page.app.trackInk("audio", n + 1) }
        property real held: NaN
        readonly property real db: isNaN(held) ? s.db : held
        readonly property var level: page.app.meters[mix ? "mix" : s.id] || [0, 0]
        // fader: -60 … +15 on the line's own scale
        function yOf(d) { const k = d <= -60 ? 0 : d > 0 ? 0.75 + 0.25 * d / 15 : 0.75 * Math.pow(10, d / 40); return (1 - k) * (track.height - knob.height) }
        function dbAt(y) { const k = 1 - Math.max(0, Math.min(1, y / (track.height - knob.height))); return k <= 0.02 ? -90 : k > 0.75 ? (k - 0.75) / 0.25 * 15 : Math.max(-60, 40 * Math.log10(k / 0.75)) }
        enabled: !f.s.none; opacity: f.s.none ? 0.45 : 1
        Rectangle { anchors.fill: parent; anchors.margins: Theme.px(1); radius: Theme.rControl; color: page.open === f.s.tag ? Theme.selBg : Theme.soft(Theme.textPrimary, 0.03) }
        Txt { id: nm; y: Theme.px(6); anchors.horizontalCenter: parent.horizontalCenter; text: f.s.tag; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsSmall }
        Rectangle { visible: !f.mix; x: Theme.px(8); width: parent.width - 2 * x; y: Theme.px(2); height: Theme.px(2); radius: 1; color: f.ink }
        Txt { id: sub; anchors.top: nm.bottom; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, f.width - Theme.px(6)); elide: Text.ElideRight; text: f.mix ? "all" : f.s.name || " "; textFormat: Text.PlainText; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
        MouseArea { anchors.left: parent.left; anchors.right: parent.right; height: sub.y + sub.height; cursorShape: Qt.PointingHandCursor; onClicked: page.open = page.open === f.s.tag ? "" : f.s.tag }
        // left to right
        Item {
            id: pan
            visible: !f.mix && !f.s.puck
            anchors.top: sub.bottom; anchors.topMargin: Theme.px(8)
            x: Theme.px(8); width: f.width - 2 * x; height: Theme.px(14)
            property real held: NaN
            readonly property real v: isNaN(held) ? f.s.pan : held
            readonly property real unit: 100
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(3); radius: 1; color: Theme.inner }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; x: parent.width / 2 + Math.min(0, pan.v / pan.unit) * parent.width / 2; width: Math.abs(pan.v / pan.unit) * parent.width / 2; height: Theme.px(3); color: f.ink }
            Rectangle { x: (pan.v / pan.unit + 1) / 2 * (parent.width - width); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(5); height: Theme.px(12); radius: Theme.px(2); color: Theme.textPrimary }
            Accessible.role: Accessible.Slider; Accessible.name: f.s.tag + " left to right"
            MouseArea {
                id: pa
                anchors.fill: parent; anchors.margins: -Theme.px(4)
                hoverEnabled: true; preventStealing: true; cursorShape: Qt.SizeHorCursor
                function at(e) { const v = Math.round(((e.x - Theme.px(4)) / pan.width * 2 - 1) * 100); return Math.max(-100, Math.min(100, Math.abs(v) < 5 ? 0 : v)) }
                onPositionChanged: (e) => { if (pressed) { pan.held = at(e); page.app.ask("hold", { track: f.s.id, lane: page.pre + "pan", value: pan.held }) } }
                onReleased: { if (!isNaN(pan.held)) page.app.ask("hold", { track: f.s.id, lane: page.pre + "pan" }, () => pan.held = NaN) }
                onDoubleClicked: { pan.held = NaN; page.set(f.s.tag, { pan: 0 }) }
            }
            Tip { target: pa; text: pan.v === 0 ? "Center" : Math.abs(Math.round(pan.v)) + (pan.v < 0 ? " left" : " right") }
        }
        Item {
            id: track
            anchors.top: pan.bottom; anchors.topMargin: Theme.px(8); anchors.bottom: box.top; anchors.bottomMargin: Theme.px(6)
            width: parent.width
            // the meter
            Row {
                x: Math.round(f.width / 2 + Theme.px(8)); height: parent.height; spacing: Theme.px(2)
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        id: mt
                        required property int index
                        readonly property real v: { const l = f.level[index] !== undefined ? f.level[index] : f.level[0] || 0; return l <= 0.001 ? 0 : Math.max(0, Math.min(1, 1 + 20 * Math.log10(l) / 60)) }
                        width: Theme.px(4); height: track.height; radius: Theme.px(1); color: Theme.inner
                        Item { anchors.bottom: parent.bottom; width: parent.width; height: Math.round(parent.height * mt.v); clip: true; Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: mt.height; radius: Theme.px(1); gradient: Gradient { GradientStop { position: 0; color: Theme.red } GradientStop { position: 0.06; color: Theme.red } GradientStop { position: 0.16; color: Theme.yellow } GradientStop { position: 0.34; color: Theme.green } GradientStop { position: 1; color: Theme.green } } } }
                    }
                }
            }
            Rectangle { x: Math.round(f.width / 2 - Theme.px(9)) - width / 2; width: Theme.px(3); height: parent.height; radius: 1; color: Theme.inner }
            Rectangle { x: Math.round(f.width / 2 - Theme.px(9)) - width / 2; width: Theme.px(18); height: 1; y: f.yOf(0) + knob.height / 2; color: Theme.tick }
            Rectangle {
                id: knob
                x: Math.round(f.width / 2 - Theme.px(9)) - width / 2; y: f.yOf(f.db)
                width: Theme.px(22); height: Theme.px(12); radius: Theme.px(3)
                color: fa.pressed ? Theme.primary : Theme.textPrimary
                Rectangle { anchors.centerIn: parent; width: parent.width - Theme.px(8); height: Math.max(1, Theme.px(1)); color: Theme.base }
            }
            Accessible.role: Accessible.Slider; Accessible.name: f.s.tag + " level"
            MouseArea {
                id: fa
                x: 0; width: f.width / 2 + Theme.px(4); height: parent.height
                preventStealing: true; cursorShape: Qt.SizeVerCursor
                property real off: 0
                function put(v) { f.held = Math.abs(v) < 0.3 ? 0 : v; page.app.ask("hold", { track: f.s.id, lane: page.pre + "volume", value: f.held }) }
                onPressed: (e) => { off = e.y >= knob.y && e.y <= knob.y + knob.height ? e.y - knob.y : knob.height / 2; if (off === knob.height / 2) put(f.dbAt(e.y - off)) }
                onPositionChanged: (e) => put(f.dbAt(e.y - off))
                onReleased: { if (!isNaN(f.held)) page.app.ask("hold", { track: f.s.id, lane: page.pre + "volume" }, () => f.held = NaN) }
                onDoubleClicked: { f.held = NaN; page.set(f.s.tag, { volumeDb: 0 }) }
            }
        }
        ValueBox { id: box; anchors.bottom: keys.top; anchors.bottomMargin: Theme.px(4); anchors.horizontalCenter: parent.horizontalCenter; size: Theme.fsCaption; name: f.s.tag + " level"; text: f.db <= -90 ? "−∞" : (f.db > 0 ? "+" : "") + f.db.toFixed(1); onTyped: (n) => { if (n.length) page.set(f.s.tag, { volumeDb: Math.max(-90, Math.min(15, n[0])) }) } }
        Row {
            id: keys
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(4); anchors.horizontalCenter: parent.horizontalCenter
            SmallButton { visible: !f.mix; width: Theme.px(22); icon: f.s.muted ? "speaker-x" : "speaker-high"; on: f.s.muted === true; tip: f.s.muted ? "unmute" : "mute"; onClicked: page.set(f.s.tag, { muted: !f.s.muted }) }
            SmallButton { visible: !f.mix; width: Theme.px(22); icon: "headphones"; on: f.s.solo === true; tip: "solo"; onClicked: page.set(f.s.tag, { solo: !f.s.solo }) }
            SmallButton { visible: f.mix; width: Theme.px(22); icon: "sliders-horizontal"; on: page.open === "Mix"; tip: "mix settings"; onClicked: page.open = page.open === "Mix" ? "" : "Mix" }
        }
        Rectangle { visible: Array.from(f.s.effects || []).length > 0; anchors.right: parent.right; anchors.rightMargin: Theme.px(6); y: Theme.px(9); width: Theme.px(5); height: width; radius: width / 2; color: Theme.primary }
    }
    Txt { visible: !page.m; anchors.centerIn: parent; text: "Open a sequence to use the mixer"; color: Theme.textMuted }
    Item {
        id: top_
        visible: page.m !== null
        x: Theme.s2; width: parent.width - 2 * x; height: Theme.px(34)
        Seg { anchors.verticalCenter: parent.verticalCenter; implicitHeight: Theme.px(26); model: [{ text: "tracks" }, { text: "clips" }]; currentIndex: page.clips ? 1 : 0; onActivated: (i) => { page.open = ""; page.clips = i === 1 } }
        Row { visible: page.writes; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(6); Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(8); height: width; radius: width / 2; color: page.app.playing ? Theme.red : "transparent"; border.width: 1; border.color: Theme.red } Txt { text: page.app.playing ? "Recording automation" : "Records on playback"; color: Theme.textMuted; font.pixelSize: Theme.fsCaption } }
    }
    Flickable {
        id: desk
        y: top_.height
        visible: page.m !== null
        width: parent.width - mixS.width; height: page.o ? Math.max(Theme.px(230), (parent.height - y) * 0.52) : parent.height - y - foot.height
        contentWidth: row.width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.horizontal: Scroll {}
        Row { id: row; x: Theme.s2; height: desk.height; Repeater { model: page.strips.length; delegate: Fader { required property int index; s: page.strips[index] || ({ id: 0, tag: "", name: "", db: 0, pan: 0, effects: [] }); width: page.side; height: row.height } } }
    }
    Fader { id: mixS; visible: page.m !== null; enabled: !page.clips; opacity: page.clips ? 0.45 : 1; mix: true; y: desk.y; anchors.right: parent.right; width: page.side; height: desk.height; s: ({ id: 0, tag: "Mix", name: "", db: page.m ? page.m.db : 0, pan: 0, effects: page.m ? page.m.effects || [] : [] }) }
    Row {
        id: foot
        visible: page.m !== null && page.o === null
        anchors.bottom: parent.bottom; x: Theme.s3; height: Theme.px(34); spacing: Theme.px(6)
        Button { compact: true; icon: "plus"; text: "submix"; tip: "add submix track"; visible: !page.clips; onClicked: page.app.run("mixer.addSubmix") }
    }
    PanelPage {
        visible: page.o !== null
        anchors.top: desk.bottom; anchors.bottom: parent.bottom; width: parent.width
        Part {
            icon: "faders"; text: page.o ? page.o.tag + (page.o.name && page.o.name !== page.o.tag ? "  " + page.o.name : "") : ""
            key: "film/strip"
            tools: SmallButton { icon: "x"; tip: "close"; onClicked: page.open = "" }
            Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Automation"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(26); options: page.modes.map(x => ({ text: x[1], value: x[0] })); current: { const x = page.modes.find(x => page.o && x[0] === page.o.mode); return x ? x[1] : "" } onPicked: (i, v) => { if (page.clips) page.app.run("clipMixer.setMode", { track: page.open, mode: v }); else page.set(page.open, { mode: v }) } } }
            Txt { visible: page.o !== null && /Touch|Latch|Write/.test(page.o.mode); width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; text: page.o && page.o.mode === "Write" ? "Records the fader position during the whole playback" : "Records fader changes during playback" }
            Item { visible: page.o !== null && page.open !== "Mix"; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Output"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(26); options: [{ text: "Mix", value: "Mix" }].concat(page.strips.filter(s => s.sub && s.tag !== page.open).map(s => ({ text: s.tag + "  " + s.name, value: s.tag }))); current: { const t = page.o && page.o.output ? page.strips.find(s => s.id === page.o.output) : null; return t ? t.tag + "  " + t.name : "Mix" } onPicked: (i, v) => page.set(page.open, { output: v }) } }
            Item { visible: !page.clips && page.o !== null && page.open.charAt(0) === "A"; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Input channels"; font.pixelSize: Theme.fsSmall } Drop { readonly property var ways: [["Stereo", "Stereo"], ["Left", "Left only"], ["Right", "Right only"], ["Swap", "Swap left and right"], ["Mono", "Mono"]]; anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(26); options: ways.map(x => ({ text: x[1], value: x[0] })); current: { const x = ways.find(x => page.o && x[0] === page.o.input); return x ? x[1] : "" } onPicked: (i, v) => page.set(page.open, { inputMap: v }) } }
            SwitchLine { visible: !page.clips && page.o !== null && page.open !== "Mix"; name: "solo safe"; on: page.o ? page.o.safe === true : false; onToggled: (v) => page.set(page.open, { soloSafe: v }) }
            SwitchLine { visible: !page.clips && page.o !== null && page.open.charAt(0) === "A"; name: "arm for recording"; on: page.o ? page.o.armed === true : false; onToggled: (v) => page.set(page.open, { recordArm: v }) }
            ListRow { visible: page.o !== null && page.o.sub === true; icon: "trash"; text: "Delete submix"; onClicked: { const t = page.open; page.open = ""; page.app.run("mixer.deleteSubmix", { strip: t }) } }
        }
        Part {
            visible: page.o !== null && !page.clips
            icon: "chart-line"; text: "automation over time"; key: "film/stripline"
            tools: Row { Seg { visible: page.open !== "Mix" && !(page.o && page.o.puck); implicitHeight: Theme.px(24); model: [{ text: "volume" }, { text: "pan" }]; currentIndex: over.lane === "pan" ? 1 : 0; onActivated: (i) => over.lane = i ? "pan" : "volume" } SmallButton { visible: over.keys.length > 0; icon: "eraser"; tip: "clear automation"; onClicked: page.app.run("mixer.clearLane", { strip: page.open, lane: over.lane }) } }
            LaneLine { id: over; app: page.app; strip: page.open; keys: page.o && page.o.lanes && page.o.lanes[lane] ? Array.from(page.o.lanes[lane]).map(k => Array.from(k)) : []; rest: page.o ? (lane === "pan" ? page.o.pan : page.o.db) : 0 }
        }
        Part {
            visible: page.o !== null && !!page.o.puck
            icon: "speaker-high"; text: "surround panner"; key: "film/around"
            Around { app: page.app; strip: page.open; track: page.o ? page.o.id : 0; v: page.o && page.o.puck ? Array.from(page.o.puck) : [0, 100, 100, -96] }
        }
        Part {
            visible: !page.clips
            icon: "magic-wand"; text: "effects"; key: "film/stripfx"
            tools: SmallButton { id: addFx; icon: "plus"; tip: "add effect"; onClicked: page.app.menuAt(addFx, 0, height, page.app.effects.filter(e => e.kind === "audio" && e.folder !== "Obsolete").slice(0, 26).map(e => ({ text: e.name, raw: true, run: () => page.app.run("mixer.addInsert", { strip: page.open, effect: e.id }) }))) }
            Repeater {
                model: page.o ? Array.from(page.o.effects).length : 0
                delegate: Column {
                    id: ins
                    required property int index
                    readonly property var e: page.o && page.o.effects[index] || ({ name: "", params: [], on: true })
                    property bool shown: false
                    width: parent.width; spacing: Theme.px(3)
                    ListRow { icon: "waveform"; text: page.app.us(ins.e.name); opacity: ins.e.on ? 1 : 0.5; onClicked: ins.shown = !ins.shown
                        tools: Row { SmallButton { icon: ins.e.on ? "eye" : "eye-slash"; tip: ins.e.on ? "disable" : "enable"; onClicked: page.app.run("mixer.setInsert", { strip: page.open, slot: ins.index, enabled: !ins.e.on }) } SmallButton { icon: "trash"; tip: "delete"; onClicked: page.app.run("mixer.removeInsert", { strip: page.open, slot: ins.index }) } } }
                    Repeater { model: ins.shown ? ins.e.params.length : 0; delegate: ParamLine { required property int index; app: page.app; keyed: false; p: ins.e.params[index] || ({ id: "", name: "", kind: "" }); onPut: (v, last) => { if (last) page.app.run("mixer.setInsert", { strip: page.open, slot: ins.index, params: { [p.id]: v } }) } } }
                }
            }
            Txt { visible: page.o !== null && !Array.from(page.o.effects).length; text: "No effects"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        }
        Part {
            visible: !page.clips && page.open !== "Mix" && page.strips.some(s => s.sub && s.tag !== page.open)
            icon: "share-network"; text: "sends"; key: "film/sends"
            tools: SmallButton { id: addS; icon: "plus"; tip: "add send"; onClicked: page.app.menuAt(addS, 0, height, page.strips.filter(s => s.sub && s.tag !== page.open).map(s => ({ text: s.tag + "  " + s.name, raw: true, run: () => page.app.run("mixer.addSend", { strip: page.open, target: s.tag }) }))) }
            Repeater {
                model: page.o ? Array.from(page.o.sends).length : 0
                delegate: Item {
                    id: sd
                    required property int index
                    readonly property var s: page.o && page.o.sends[index] || ({ to: 0, db: 0 })
                    width: parent.width; height: Theme.px(28)
                    SlideLine { width: parent.width - Theme.px(28); name: { const t = page.strips.find(x => x.id === sd.s.to); return t ? t.tag : "" } from: -60; to: 15; step: 0.5; resetTo: 0; value: sd.s.db; format: (v) => v.toFixed(1) + " dB"; onDone: (v) => page.app.run("mixer.setSend", { strip: page.open, send: sd.index, levelDb: v }) }
                    SmallButton { anchors.right: parent.right; icon: "x"; tip: "remove"; onClicked: page.app.run("mixer.removeSend", { strip: page.open, send: sd.index }) }
                }
            }
        }
    }
}
