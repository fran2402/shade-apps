import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeAudio

// shade audio: a session's sound over time in the middle, what can be brought in or done to it at the
// left, what the chosen thing is set to at the right, the transport under all of it. One track can fill
// the middle, as a large waveform with its spectrum (`focusTrack`); otherwise the tracks lie under each
// other. SoundCraft's engine does the work (engine/). There is no menu: what has no place of its own is
// found by name (Ctrl+K). Time is counted in samples everywhere.
Window {
    id: win
    width: Store.number("audio/width", 1600)
    height: Store.number("audio/height", 960)
    minimumWidth: 900
    minimumHeight: 560
    visible: true
    color: Theme.windowTint
    title: (doc.dirty ? "• " : "") + (doc.title || "") + (doc.title ? " — " : "") + "Audio"

    // ── the session, as the engine tells it
    readonly property var engine: office
    readonly property var doc: office.state.doc || ({ title: "", dirty: false, rate: 48000, epoch: 0 })
    readonly property var song: office.state.song || ({ rate: 48000, end: 0, tracks: [], busses: [], markers: [], sources: [], tempo: null })
    readonly property var sel: office.state.sel || ({ start: 0, end: 0, tracks: [], clips: [], loop: false, snap: false, mode: "SLIP" })
    readonly property var history: office.state.history || ({ undo: [], redo: "" })
    readonly property var deck: office.state.deck || ({ recording: null })
    readonly property var jobs: office.state.jobs || []
    readonly property var meters: office.state.meters || ({ tracks: {}, main: [0, 0], loudness: {}, reduction: {} })
    readonly property var analysis: office.state.analysis || null
    readonly property bool analyzing: office.state.analyzing === true
    readonly property var print_: office.state.print
    readonly property var says: office.state.says || []
    property int heard: 0
    onSaysChanged: { for (const s of says) if (s.n > heard) { heard = s.n; say(plain(s.text), s.error ? "warn" : "done") } }

    readonly property real rate: song.rate || 48000
    readonly property var tracks: Array.from(song.tracks || [])
    readonly property var chosenTracks: new Set(Array.from(sel.tracks))
    readonly property var chosenClips: new Set(Array.from(sel.clips))
    readonly property var clip: { if (sel.clips.length) for (const t of tracks) for (const c of t.clips) if (chosenClips.has(c.id)) return c; return null }
    // the track the panels speak of
    readonly property var track: { const f = trackOf(focusTrack); if (f) return f; for (const t of tracks) if (chosenTracks.has(t.id)) return t; return tracks.length ? tracks[0] : null }
    readonly property bool ranged: sel.end > sel.start
    readonly property bool ripple: sel.mode === "SHUFFLE"
    readonly property bool recording: !!deck.recording
    function trackOf(id) { return tracks.find(t => t.id === id) || null }
    function trackInk(t): color { const n = t ? tracks.findIndex(q => q.id === t.id) : 0; return t && t.kind === "master" ? Theme.primary : t && t.kind === "aux" ? accents_[Math.max(0, n) % accents_.length] : terminal[Math.max(0, n) % terminal.length] }
    readonly property var accents_: [Theme.tertiary, Theme.secondary, Theme.primary, Theme.tertiaryDim, Theme.secondaryDim]
    readonly property var terminal: [Theme.c("cyan", "#56b6c2"), Theme.green, Theme.c("magenta", "#c678dd"), Theme.yellow, Theme.c("blue", "#61afef"), Theme.orange].map(c => Qt.color(String(c)))
    function blend(a, b, k) { return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1) }

    // ── one track large, or 0
    property int focusTrack: 0
    readonly property bool focused: focusTrack > 0 && trackOf(focusTrack) !== null
    function focusOn(id) { focusTrack = id; if (id) select({ tracks: [id] }); Qt.callLater(timeline.fit) }

    // ── time
    readonly property var clock: office.state.clock || ({ t: 0, playing: false, run: 0 })
    property int run_: 0
    property real now: 0
    property bool playing: false
    onClockChanged: if (clock.run >= run_) { run_ = clock.run; now = clock.t; playing = clock.playing }
    readonly property var formats: [{ value: "decimal", text: "decimal" }, { value: "samples", text: "samples" }, { value: "bars", text: "bars and beats" }, { value: "24", text: "SMPTE 24 fps" }, { value: "25", text: "SMPTE 25 fps" }, { value: "30", text: "SMPTE 30 fps" }, { value: "75", text: "CD 75 fps" }]
    property string format: Store.value("audio/format", "decimal")
    onFormatChanged: Store.setValue("audio/format", format)
    readonly property real bpm: song.tempo && song.tempo.tempos && song.tempo.tempos.length ? song.tempo.tempos[0].bpm : 120
    readonly property int beats: song.tempo && song.tempo.meters && song.tempo.meters.length ? song.tempo.meters[0].numerator : 4
    function two(n) { return n < 10 ? "0" + n : String(n) }
    function fmt(t, how, short) {
        const f = how || format, neg = t < 0 ? "-" : "";
        t = Math.abs(Math.round(t));
        if (f === "samples") return neg + String(t).replace(/\B(?=(\d{3})+$)/g, " ");
        const s = t / rate;
        if (f === "bars") { const b = s * bpm / 60 + 1e-9, bar = Math.floor(b / beats); return neg + (bar + 1) + "." + (Math.floor(b - bar * beats) + 1) + "." + String(Math.floor((b % 1) * 960)).padStart(3, "0") }
        if (f !== "decimal") { const n = Math.floor(s * Number(f) + 1e-6), q = Math.floor(n / Number(f)); return neg + two(Math.floor(q / 3600)) + ":" + two(Math.floor(q / 60) % 60) + ":" + two(q % 60) + ":" + two(n % Number(f)) }
        const ms = Math.round(s * 1000), h = Math.floor(ms / 3600000), m = Math.floor(ms / 60000) % 60, x = (ms % 60000) / 1000;
        return neg + (h ? h + ":" + two(m) : m) + ":" + (x < 10 ? "0" : "") + (short ? String(+x.toFixed(3)) : x.toFixed(3));
    }
    // typed: 1:02.5, 2.25 (seconds), +0.5 from `here`; samples, bars or frames where they are shown
    function readTime(text, here) {
        let w = String(text).trim().replace(",", ".");
        const rel = /^[+-]/.test(w) ? (w[0] === "-" ? -1 : 1) : 0;
        if (rel) w = w.slice(1);
        let v = NaN;
        if (format === "samples") v = Number(w.replace(/\s/g, ""));
        else if (format === "bars" && !rel && !/:/.test(w)) { const p = w.split(".").map(Number); v = (((p[0] || 1) - 1) * beats + ((p[1] || 1) - 1) + (p[2] || 0) / 960) * 60 / bpm * rate }
        else {
            const fps = Number(format), p = w.split(":").map(Number);
            if (!isNaN(fps) && p.length === 4) v = ((p[0] * 60 + p[1]) * 60 + p[2] + p[3] / fps) * rate;
            else v = p.reduce((a, b) => a * 60 + b, 0) * rate;
        }
        return isNaN(v) ? NaN : Math.max(0, Math.round(rel ? (here || 0) + rel * v : v));
    }
    function dB(v, digits) { return v === null || v === undefined || v <= -120 ? "−∞" : (v > 0 ? "+" : "") + v.toFixed(digits === undefined ? 1 : digits).replace("-", "−") }

    // ── playing
    function play(o) { office.ask("play", o || {}, answer()) }
    function stop(stay) { office.ask("stop", stay === undefined ? {} : { stay: stay }) }
    function toggle() { if (playing || recording) stop(); else play() }
    function record() { if (recording) stop(true); else office.ask("record", focused ? { track: focusTrack } : {}, answer()) }
    function seek(t) { now = Math.max(0, Math.round(t)); office.ask("view", { t: now }) }
    property bool stayOnStop: Store.flag("audio/stay", false)
    onStayOnStopChanged: { Store.setValue("audio/stay", stayOnStop); office.ask("options", { stay: stayOnStop }) }

    // ── what is asked of it; what goes wrong is said
    function say(m, kind) { toast.show(m, kind) }
    function plain(e) { return Theme.cap(String(e).trim().replace(/^`[^`]+` is not available: /, "").replace(/^bad parameters for `[^`]+`: /, "").replace(/`/g, "").replace(/\binsertion (point|cursor)?/g, "playhead ").trim()) }
    property int waiting: 0
    onWaitingChanged: if (!waiting) { slow.stop(); slow.done = false } else if (!slow.running && !slow.done) slow.start()
    function answer(then, quiet) { waiting++; return (v, e) => { waiting--; if (e.length) { if (!quiet) say(plain(e), "warn") } else if (then) then(v) } }
    function ask(what, arg, then) { office.ask(what, arg || {}, answer(then)) }
    function run(id, params, then) { office.ask("run", { id: id, params: params || {} }, answer(then)) }
    function look(id, params, then) { office.ask("run", { id: id, params: params || {} }, answer(then, true)) }
    function select(o) { office.ask("run", { id: "edit.select", params: o }, answer(null, true)) }
    function range(from, to) { return { start: Math.round(Math.max(0, Math.min(from, to))), end: Math.round(Math.max(0, from, to)) } }
    // a value while it is dragged: the newest once the one before it is done, all of them one step back
    property var sliding: ({ busy: false, next: null, key: "", n: 0 })
    function slide(what, arg, key, last) {
        const s = sliding;
        if (s.key !== key) { s.key = key; s.n++ }
        const a = Object.assign({}, arg, { key: "ui" + s.n, last: last === true });
        if (last) s.key = "";
        if (s.busy) { s.next = [what, a]; return }
        slideNow(what, a);
    }
    function slideNow(what, a) {
        const s = sliding;
        s.busy = true;
        office.ask(what, a, (v, e) => { s.busy = false; if (e.length && a.last) win.say(win.plain(e), "warn"); if (s.next) { const n = s.next; s.next = null; win.slideNow(n[0], n[1]) } });
    }
    function live(id, params, last) { slide("run", { id: id, params: params }, id + JSON.stringify([params.tracks || params.track || params.clips || params.clip, params.slot, Object.keys(params)]), last) }
    function tweak(o, last) { slide("tweak", o, o["do"] + (o.clip || o.track) + (o.param || ""), last) }
    // with nothing selected, all of the track that is large
    function onSelection(then) { if (!ranged && !sel.clips.length && focused) ask("run", { id: "edit.select", params: { tracks: [focusTrack], start: 0, end: song.end } }, then); else then() }
    function process(id, params, then, name) { onSelection(() => ask("process", { process: id, params: params || {}, name: name || fxOf(id).name }, then)) }
    function restore(o, then) { onSelection(() => ask("restore", o, then)) }

    // ── everything the engine can do, by name, and its effects
    property var commands: []
    property var byId: ({})
    property var effects: []
    // what is done to a selection only, not played over a track
    readonly property var offline: [
        { id: "gain", name: "Amplify", icon: "=audiogain", kind: "Amplitude" }, { id: "normalize", name: "Normalize", icon: "=audionormalize", kind: "Amplitude", params: [{ id: "target_db", name: "Peak", min: -24, max: 0, "default": -1, unit: "Db" }] },
        { id: "fade in", name: "Fade in", icon: "=audiofadein", kind: "Amplitude", act: "in" }, { id: "fade out", name: "Fade out", icon: "=audiofadeout", kind: "Amplitude", act: "out" },
        { id: "invert", name: "Invert", icon: "=audioinvert", kind: "Amplitude" }, { id: "reverse", name: "Reverse", icon: "=audioreverse", kind: "Amplitude" },
        { id: "time_stretch", name: "Time stretch", icon: "=audiostretch", kind: "Time and pitch", params: [{ id: "ratio", name: "Duration", min: 0.25, max: 4, "default": 1, unit: "Stretch", taper: "Log" }] },
        { id: "pitch_shift", name: "Pitch shift", icon: "=audiopitch", kind: "Time and pitch", params: [{ id: "semitones", name: "Pitch", min: -24, max: 24, "default": 0, unit: "Semitones" }, { id: "cents", name: "Fine", min: -100, max: 100, "default": 0, unit: "Cents" }] },
        { id: "varispeed", name: "Varispeed", icon: "gauge", kind: "Time and pitch", params: [{ id: "speed", name: "Speed", min: 0.25, max: 4, "default": 1, unit: "Stretch", taper: "Log" }] },
        { id: "signal_generator", name: "Tone and noise", icon: "=audiogenerate", kind: "Generate" },
        { id: "silence", name: "Silence", icon: "=audioinsertsilence", kind: "Generate", act: "silence" }].map(o => { const fx = effects.find(e => e.id === o.id); return Object.assign({ rack: false, use: true }, o, { params: Array.from(o.params || (fx ? fx.params : [])).map(x => Object.assign({ unit: "None", taper: "Linear", choices: [] }, x)) }) })
    function useEffect(e, given) {
        if (e.act === "in" || e.act === "out") { fade(e.act); return }
        if (e.act === "silence") { if (ranged) run("edit.insert_silence", focused ? { tracks: [focusTrack] } : {}); else say("Select a time range first", "warn"); return }
        const v = {};
        for (const q of e.params) v[q.id] = given && given[q.id] !== undefined ? given[q.id] : q["default"];
        if (e.id === "pitch_shift") { v.semitones += v.cents / 100; delete v.cents }
        process(e.id, v, null, e.name);
    }
    property var hosted: []                 // plug-ins of other makers, once looked for
    readonly property var kinds: ({ Eq: ["EQ", "=audioeq"], Dynamics: ["dynamics", "=audiodynamics"], Reverb: ["reverb", "=audioreverb"], Delay: ["delay", "=audiodelay"], Modulation: ["modulation", "=audiomodulation"], Harmonic: ["distortion", "=audiodistortion"], PitchShift: ["pitch", "=audiopitch"], Other: ["utility", "=audioutility"], Dither: ["dither", "=audiodither"] })
    function fxOf(id, info) { return effects.find(e => e.id === id && e.category !== "Other") || offline.find(e => e.id === id) || effects.find(e => e.id === id) || (info ? { id: id, name: info.name, category: "", params: info.params } : hosted.find(e => e.id === id)) || { id: id, name: id, category: "", params: [] } }
    function fxIcon(e) { return kinds[e.category] ? kinds[e.category][1] : "plug" }
    readonly property var named: ({ "edit.separate": "Split", "edit.clear": "Delete", "edit.trim_to_selection": "Trim to Selection", "edit.snap_to_grid": "Snap to Grid", "edit.heal": "Heal Separation" })
    readonly property var stepNames: ({ "At Selection": "Split", "Separate": "Split", "Clear": "Delete", "Create": "Fade", "Insert Plugin": "Add Effect", "New Bus": "New Bus Track", "Create...": "Fade" })
    function stepName(t) { return stepNames[t] || t || "" }
    function begin(id, params) {
        const c = byId[id];
        if (c && c.fields.some(f => f.need && (!params || params[f.id] === undefined))) form.show(c, params || {}); else run(id, params || {});
    }
    function fill(id, params) { if (byId[id]) form.show(byId[id], params || {}) }
    readonly property var keysOf: ({ "edit.undo": "Ctrl+Z", "edit.redo": "Ctrl+Shift+Z", "edit.cut": "Ctrl+X", "edit.copy": "Ctrl+C", "edit.paste": "Ctrl+V", "edit.clear": "Delete", "edit.select_all": "Ctrl+A", "edit.separate": "S", "markers.add": "M", "options.loop_playback": "L", "edit.snap_to_grid": "G", "edit.trim_to_selection": "Ctrl+T" })
    function keyOf(id) { return keysOf[id] || "" }

    // ── the actions more than one place offers
    function split() { if (ranged) run("edit.separate"); else run("edit.separate", Object.assign({ at: now }, focused ? { tracks: [focusTrack] } : {})) }
    function marker() { const n = "Marker " + (song.markers.length + 1); if (ranged && !playing) run("markers.add", { name: n, kind: "selection", start: sel.start, end: sel.end }); else run("markers.add", { name: n, at: Math.round(now) }) }
    function newTrack(kind, format) { run("track.new", { kind: kind || "audio", format: format || "stereo" }) }
    // a bus with the track it comes out of
    function addBus(then) {
        let n = 1;
        while (song.busses.some(b => b.name === "Bus " + n)) n++;
        const name = "Bus " + n;
        ask("all", { list: [{ id: "mix.new_bus", params: { name: name, format: "stereo" } }, { id: "track.new", params: { kind: "aux", format: "stereo", name: name } }, { id: "track.input", params: { tracks: [name], input: name } }] }, () => { if (then) then(name) });
    }
    function setRipple(v) { run("edit.mode", { mode: v ? "shuffle" : "slip" }) }
    function fade(side) {
        // the selection's part at the clip's edge, else a hundredth of a second
        const l = clip ? [clip] : [];
        if (!l.length && track) for (const c of track.clips) if (ranged ? c.start < sel.end && c.start + c.length > sel.start : now >= c.start && now < c.start + c.length) l.push(c);
        if (!l.length) { say("Select a clip or a time range first", "warn"); return }
        for (const c of l) {
            const s = ranged ? Math.max(sel.start, c.start) : c.start, e = ranged ? Math.min(sel.end, c.start + c.length) : c.start + c.length, whole = s <= c.start && e >= c.start + c.length;
            const n = side === "in" ? (ranged && !whole ? e - c.start : now > c.start && now < e ? now - c.start : Math.min(c.length / 2, rate * 0.5)) : (ranged && !whole ? c.start + c.length - s : now > s && now < c.start + c.length ? c.start + c.length - now : Math.min(c.length / 2, rate * 0.5));
            run("edit.fades_create", { clip: c.id, side: side, length: Math.round(Math.max(1, n)) });
        }
    }

    // ── levels: a fader's way, a meter's
    function faderPos(db) { return db <= -90 ? 0 : db > 0 ? 0.75 + 0.25 * Math.min(1, db / 12) : 0.75 * Math.pow(10, db / 40) }
    function faderDb(k) { return k <= 0.006 ? -144 : k > 0.75 ? Math.round((k - 0.75) / 0.25 * 120) / 10 : Math.abs(k - 0.75) < 0.006 ? 0 : Math.round(40 * Math.log10(k / 0.75) * 10) / 10 }
    function meterPos(v) { return !v || v <= 0.001 ? 0 : Math.max(0, Math.min(1, 1 + 20 * Math.log10(v) / 60)) }
    function panText(v) { return Math.abs(v) < 0.005 ? "C" : Math.round(Math.abs(v) * 100) + (v < 0 ? " L" : " R") }

    // ── a setting of an effect: its place on a slider, how it is said
    function parPos(p, v) { return p.taper === "Log" && p.min > 0 ? Math.log(Math.max(p.min, v) / p.min) / Math.log(p.max / p.min) : (v - p.min) / (p.max - p.min) }
    function parVal(p, k) { const v = p.taper === "Log" && p.min > 0 ? p.min * Math.pow(p.max / p.min, k) : p.min + k * (p.max - p.min); const g = Math.abs(v) >= 100 ? 1 : Math.abs(v) >= 10 ? 10 : 100; return Math.max(p.min, Math.min(p.max, Math.round(v * g) / g)) }
    function parText(p, v) {
        const n = (d) => String(+Number(v).toFixed(d)).replace("-", "−");
        switch (p.unit) {
        case "Db": return dB(v) + " dB";
        case "Hz": return v >= 1000 ? +(v / 1000).toFixed(2) + " kHz" : n(v < 10 ? 2 : 0) + " Hz";
        case "Ms": return v >= 1000 ? +(v / 1000).toFixed(2) + " s" : n(v < 10 ? 2 : 0) + " ms";
        case "Seconds": return n(2) + " s";
        case "Percent": return n(0) + " %";
        case "Stretch": return +(v * 100).toFixed(1) + " %";
        case "Ratio": return n(1) + ":1";
        case "Semitones": return n(1) + " st";
        case "Cents": return n(0) + " ct";
        case "Choice": return p.choices[Math.round(v)] || "";
        case "Toggle": return v >= 0.5 ? "On" : "Off";
        }
        return n(2);
    }
    // typed: 2.5k is 2500 Hz
    function parRead(p, n, t) { if (!n.length) return NaN; let v = n[0]; if (p.unit === "Stretch") v /= 100; if (p.unit === "Hz" && /k/i.test(t)) v *= 1000; if (p.unit === "Ms" && /\d\s*s\b/i.test(t)) v *= 1000; return parPos(p, Math.max(p.min, Math.min(p.max, v))) }

    // ── automation: what a lane is of
    function slotOf(param) { const m = /^plugin:(\w):(.*)$/.exec(param); return m ? { slot: m[1].charCodeAt(0) - 97, id: m[2] } : null }
    function laneInfo(t, param) {
        const q = slotOf(param), none = { from: 0, to: 1, value: 0, step: 0, format: (v) => String(v) };
        if (!t) return none;
        if (param === "volume") return { from: -60, to: 12, value: t.volume, step: 0.1, format: (v) => dB(v) + " dB" };
        if (param === "pan" || param === "pan2") return { from: -1, to: 1, value: t.pan[param === "pan2" ? 1 : 0] || 0, step: 0.01, format: panText };
        if (param === "mute") return { from: 0, to: 1, value: t.mute ? 1 : 0, step: 1, format: (v) => v >= 0.5 ? "Muted" : "On" };
        if (/^send_\w_level$/.test(param)) return { from: -60, to: 12, value: 0, step: 0.1, format: (v) => dB(v) + " dB" };
        const i = q ? t.inserts.find(i => i.slot === q.slot) : null, p = i ? Array.from(fxOf(i.plugin, i.info).params).find(p => p.id === q.id) : null;
        return p ? { from: p.min, to: p.max, value: i.params[p.id] !== undefined ? i.params[p.id] : p["default"], step: p.unit === "Choice" || p.unit === "Toggle" ? 1 : 0, format: (v) => parText(p, v) } : none;
    }
    function laneChoices(t) {
        if (!t) return [];
        const l = [{ text: "Volume", value: "volume" }];
        if (t.channels === 1) l.push({ text: "Pan", value: "pan" }); else l.push({ text: "Pan left", value: "pan" }, { text: "Pan right", value: "pan2" });
        l.push({ text: "Mute", value: "mute" });
        for (const s of t.sends) l.push({ text: "Send to " + s.bus, value: "send_" + String.fromCharCode(97 + s.slot) + "_level" });
        for (const i of t.inserts) { const e = fxOf(i.plugin, i.info); for (const p of e.params) l.push({ text: e.name + ": " + p.name, value: "plugin:" + String.fromCharCode(97 + i.slot) + ":" + p.id }) }
        return l;
    }

    // ── the panels
    property string library: Store.value("audio/library", "media")      // media, effects, restore, markers, history
    property string page: Store.value("audio/page", "clip")             // clip, rack, mixer, analysis, export
    onLibraryChanged: Store.setValue("audio/library", library)
    onPageChanged: Store.setValue("audio/page", page)
    property bool showLibrary: Store.flag("audio/showLibrary", true)
    property bool showPanel: Store.flag("audio/showPanel", true)
    property real wide: Theme.px(Store.number("audio/wide", 296))
    readonly property bool full: visibility === Window.FullScreen
    readonly property bool panelShown: showPanel && !full && !starting && (width >= Theme.px(1080) || !showLibrary)
    readonly property bool libraryShown: showLibrary && !full && !starting
    property string tool: "time"            // time, move, razor, slip, marquee
    property var area: null                 // what is marked in the spectrum: { track, start, end, low, high }
    property bool spectral: Store.flag("audio/spectral", true)
    onSpectralChanged: { Store.setValue("audio/spectral", spectral); if (!spectral) { area = null; if (tool === "marquee") tool = "time" } }
    property bool gainLine: Store.flag("audio/gainLine", false)
    onGainLineChanged: Store.setValue("audio/gainLine", gainLine)
    function showPage(n) { if (page === n && panelShown) showPanel = false; else openPage(n) }
    // where there is room for one panel only, the other gives way
    function openPage(n) { page = n; showPanel = true; if (width < Theme.px(1080)) showLibrary = false }
    function showLibraryPage(n) { if (library === n && libraryShown) { showLibrary = false; return } library = n; showLibrary = true }
    property string wanted: ""              // the effect to be opened there
    function showEffects(id) { wanted = id || ""; library = "effects"; showLibrary = true }
    function find(text) { finder.start(text || "") }
    function settings(at) { prefs.start(at || "") }
    function menuAt(item, x, y, list) { menu.show(item, x, y, list) }
    function askFirst(t, x, a) { card.ask(t, x, a) }
    function rename(text, then) { nameCard.start(text, then) }

    // ── files
    property bool home: false
    property bool begun: false
    readonly property bool starting: home || !begun
    property var recent: []
    property var lost: []
    property string opening: ""
    property bool leaving: false
    readonly property string path: doc.path || ""
    readonly property var soundGlobs: ["wav", "wave", "w64", "bwf", "flac", "mp3", "aac", "m4a", "ogg", "oga", "opus", "aif", "aiff", "caf", "mid", "midi"].map(e => "*." + e)
    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function folderOf(p) { return p.slice(0, p.lastIndexOf("/")) }
    function short(p) { return p.indexOf(Os.home) === 0 ? "~" + p.slice(Os.home.length) : p }
    readonly property string here: Store.value("audio/folder", Os.home + "/Music")
    function choose(mode, args, then, from) {
        Os.run(["shade-files", "--choose", mode].concat(args, [from || here]), (code, out) => {
            if (code === -1) { say("needs shade-files to choose a file", "warn"); return }
            let r = {};
            try { r = JSON.parse(out) } catch (e) { return }
            if (r.paths && r.paths.length) { Store.setValue("audio/folder", win.folderOf(r.paths[0])); then(r.paths) }
        }, "", 0);
    }
    function chooseSave(title, name, globs, then) { choose("save", ["--title", title, "--accept", "save", "--name", name, "--filters", JSON.stringify([{ name: title, globs: globs }])], (l) => then(l[0])) }
    function leaveDoc(then) {
        if (!begun || !doc.dirty) { then(); return }
        card.ask("Save “" + doc.title + "” first?", "Changes made since the last save will be lost.",
                 [{ text: "don't save", kind: "danger", run: then }, { text: "save", kind: "primary", run: () => win.save(then) }]);
    }
    function came() { home = false; begun = true; area = null; tool = "time"; back(true) }
    function remember(p) { recent = Store.pushRecent("audio/recent", p, 24); poster.take(p) }
    function create(arg, then) { leaveDoc(() => ask("new", arg, () => { focusTrack = 0; came(); timeline.fit(); if (then) then() })) }
    function openPath(p) {
        if (!Os.exists(p)) { say(fileName(p) + " no longer exists", "warn"); recent = recent.filter(r => r !== p); Store.setValue("audio/recent", recent); return }
        leaveDoc(() => {
            opening = fileName(p);
            focusTrack = 0;
            office.ask("open", { path: p }, (v, e) => {
                opening = "";
                if (e.length) { say(fileName(p) + " couldn't be opened: " + plain(e), "warn"); return }
                came();
                // a sound on its own fills the window
                Qt.callLater(() => { win.focusTrack = !/\.scraft$/i.test(p) && win.tracks.length === 1 ? win.tracks[0].id : 0; timeline.fit(); win.remember(p) });
            });
        });
    }
    function chooseOpen() { choose("open", ["--title", "open audio or a session", "--accept", "open", "--filters", JSON.stringify([{ name: "Audio and sessions", globs: ["*.scraft"].concat(soundGlobs) }])], (l) => openPath(l[0])) }
    function bringIn(paths, at, track) {
        const docs = paths.filter(p => /\.scraft$/i.test(p));
        if (docs.length) { openPath(docs[0]); return }
        if (focusTrack && track === undefined) focusTrack = 0;
        ask("import", Object.assign({ paths: paths, at: Math.round(at || 0) }, track ? { track: track } : {}));
    }
    function chooseMedia() { choose("open", ["--multiple", "--title", "import audio", "--accept", "import", "--filters", JSON.stringify([{ name: "Audio and MIDI", globs: soundGlobs }])], (l) => bringIn(l, now)) }
    function saved(p, then) { remember(p); if (then) then(); else say("saved", "done") }
    function save(then) {
        if (!path.length) { saveCopy(then); return }
        office.ask("save", {}, (v, e) => {
            if (!e.length) { saved(path, then); return }
            if (e === "changed-on-disk")
                card.ask("File changed on disk", fileName(path) + " was changed outside Audio. Overwriting it will lose those changes.",
                         [{ text: "save a copy", run: () => saveCopy(then) }, { text: "overwrite", kind: "danger", run: () => office.ask("save", { force: true }, (v, e) => e.length ? say("Could not save: " + plain(e), "warn") : saved(path, then)) }]);
            else say("Could not save: " + plain(e), "warn");
        });
    }
    function saveCopy(then) {
        chooseSave("save session", (doc.title || "Untitled").replace(/\//g, "-") + ".scraft", ["*.scraft"], (p) => {
            if (!/\.scraft$/i.test(p)) p += ".scraft";
            office.ask("save", { path: p }, (v, e) => { if (e.length) say("Could not save: " + plain(e), "warn"); else saved(p, then) });
        });
    }
    function lookForLost() { office.ask("leftovers", {}, (v, e) => { if (!e.length) lost = Array.from(v) }) }
    function recover(l) { leaveDoc(() => ask("leftover", { id: l.id }, (v) => { focusTrack = 0; came(); timeline.fit(); if (v && v.missing && v.missing.length) say(v.missing.length + (v.missing.length === 1 ? " file is missing" : " files are missing"), "warn") })) }
    onHomeChanged: if (home) lookForLost()

    onClosing: (e) => {
        if (begun && doc.dirty && !leaving) { e.accepted = false; leaveDoc(() => { leaving = true; win.close() }); return }
        if (visibility === Window.Windowed) { Store.setValue("audio/width", width); Store.setValue("audio/height", height) }
        Store.setValue("audio/showLibrary", showLibrary); Store.setValue("audio/showPanel", showPanel);
    }
    Component.onCompleted: {
        office.ask("commands", {}, (v) => { const m = {}; for (const c of v) { if (named[c.id]) c.name = named[c.id]; m[c.id] = c } commands = Array.from(v); byId = m });
        office.ask("effects", {}, (v) => effects = Array.from(v));
        office.ask("options", { stay: stayOnStop });
        const d = Store.value("audio/device", null);
        if (d) office.ask("device", d);
        recent = Store.list("audio/recent").filter(p => Os.exists(p));
        lookForLost();
        if (startPath === "demo:" || startPath.slice(-6) === "/demo:") create({ demo: true, name: "Demo" }); else if (startPath.length) openPath(startPath);
        back(true);
    }
    Connections { target: office; function onFailed(m, what) { win.say(win.plain(m), "warn") } }
    // what goes on by itself: playing that ends, exports, copies of unsaved work
    Timer { interval: win.playing || win.jobs.some(j => !j.finished) ? 200 : 1500; running: true; repeat: true; onTriggered: office.ask("tick") }

    // ── keys. Out of the panels' fields, back to the timeline:
    function back(all) { if (all || !activeFocusItem || !activeFocusItem.keyTarget) keys.forceActiveFocus() }
    readonly property bool can: begun && !home
    readonly property bool free: can && keys.activeFocus && !finder.visible && !prefs.visible
    Item { id: keys; focus: true }
    function remove() { if (area) { ask("restore", Object.assign({ kind: "gain", tracks: [area.track] }, area)); area = null } else run("edit.clear") }
    // the playhead, or with Shift the selection's far end, by so many pixels
    function nudge(d, grow) { const t = Math.max(0, Math.round((grow && ranged && Math.abs(now - sel.start) < 1 ? sel.end : now) + d * timeline.spp)); if (grow) select(range(sel.start === sel.end ? now : sel.start, t)); else { select({ start: t, end: t }); seek(t) } }
    Shortcut {
        sequences: Keymap.back
        onActivated: {
            if (win.home && win.begun) win.home = false;
            else if (win.playing || win.recording) win.stop();
            else if (win.area) win.area = null;
            else if (win.tool !== "time") win.tool = "time";
            else if (win.can && (win.ranged || win.sel.clips.length)) win.select({ start: Math.round(win.now), end: Math.round(win.now), clips: [] });
            else if (win.full) win.visibility = Window.Windowed;
            else if (win.focused && win.tracks.length > 1) win.focusOn(0);
            win.back(true);
        }
    }
    Shortcut { sequence: Keymap.play[0]; enabled: win.free; onActivated: win.toggle() }
    Shortcut { sequence: "Shift+Space"; enabled: win.free; onActivated: win.record() }
    Shortcut { sequence: "K"; enabled: win.free; onActivated: win.stop(true) }
    Shortcut { sequence: "L"; enabled: win.free; onActivated: win.run("options.loop_playback") }
    Shortcut { sequence: "Home"; enabled: win.free; onActivated: { win.seek(0); timeline.scrollTo(0) } }
    Shortcut { sequence: "End"; enabled: win.free; onActivated: { win.seek(win.song.end); timeline.show(win.song.end) } }
    Shortcut { sequence: "Left"; enabled: win.free; onActivated: win.nudge(-8) }
    Shortcut { sequence: "Right"; enabled: win.free; onActivated: win.nudge(8) }
    Shortcut { sequence: "Shift+Left"; enabled: win.free; onActivated: win.nudge(-8, true) }
    Shortcut { sequence: "Shift+Right"; enabled: win.free; onActivated: win.nudge(8, true) }
    Shortcut { sequence: "S"; enabled: win.free; onActivated: win.split() }
    Shortcut { sequence: "M"; enabled: win.free; onActivated: win.marker() }
    Shortcut { sequence: "G"; enabled: win.free; onActivated: win.run("edit.snap_to_grid") }
    Shortcut { sequence: "Q"; enabled: win.free; onActivated: win.setRipple(!win.ripple) }
    Shortcut { sequence: "D"; enabled: win.free && win.focused; onActivated: win.spectral = !win.spectral }
    Shortcut { sequence: "Z"; enabled: win.free && win.ranged; onActivated: win.ask("zero") }
    Shortcut { sequence: "Shift+Z"; enabled: win.free && win.ranged; onActivated: timeline.zoomTo(win.sel.start, win.sel.end) }
    Shortcut { sequence: "Ctrl+T"; enabled: win.free && win.ranged; onActivated: win.run("edit.trim_to_selection") }
    Shortcut { sequence: "="; enabled: win.free; onActivated: timeline.zoomBy(1.5) }
    Shortcut { sequence: "-"; enabled: win.free; onActivated: timeline.zoomBy(1 / 1.5) }
    Shortcut { sequence: "\\"; enabled: win.free; onActivated: timeline.fit() }
    Shortcut { sequences: Keymap.zoomIn; enabled: win.can; onActivated: timeline.zoomBy(1.5) }
    Shortcut { sequences: Keymap.zoomOut; enabled: win.can; onActivated: timeline.zoomBy(1 / 1.5) }
    Shortcut { sequences: Keymap.zoomFit; enabled: win.can; onActivated: timeline.fit() }
    Shortcut { sequences: Keymap.create; onActivated: win.home = true }
    Shortcut { sequences: Keymap.open; onActivated: win.chooseOpen() }
    Shortcut { sequences: Keymap.save; enabled: win.can; onActivated: win.save() }
    Shortcut { sequences: Keymap.saveCopy; enabled: win.can; onActivated: win.saveCopy() }
    Shortcut { sequences: Keymap.exportAs; enabled: win.can; onActivated: { win.openPage("export") } }
    Shortcut { sequences: Keymap.undo; enabled: win.can; onActivated: win.run("edit.undo") }
    Shortcut { sequences: Keymap.redo; enabled: win.can; onActivated: win.run("edit.redo") }
    Shortcut { sequences: Keymap.cut; enabled: win.free; onActivated: win.run("edit.cut") }
    Shortcut { sequences: Keymap.copy; enabled: win.free; onActivated: win.run("edit.copy") }
    Shortcut { sequences: Keymap.paste; enabled: win.free; onActivated: win.pasteHere() }
    Shortcut { sequences: Keymap.selectAll; enabled: win.free; onActivated: if (win.focused) win.select({ tracks: [win.focusTrack], start: 0, end: win.song.end }); else win.run("edit.select_all") }
    Shortcut { sequences: [...Keymap.remove, "Backspace"]; enabled: win.free; onActivated: win.remove() }
    Shortcut { sequences: Keymap.link; enabled: win.can; onActivated: win.find() }
    Shortcut { sequence: "Ctrl+,"; enabled: win.can; onActivated: win.settings() }
    Shortcut { sequences: Keymap.details; enabled: win.can; onActivated: if (win.panelShown) win.showPanel = false; else win.openPage(win.page) }
    Shortcut { sequences: Keymap.sidebar; enabled: win.can; onActivated: win.showLibrary = !win.showLibrary }
    Shortcut { sequences: Keymap.fullScreen; enabled: win.free || win.full; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    function pasteHere() {
        const files = Array.from(office.clipboard().files || []);
        if (files.length) bringIn(files, now, track && track.kind === "audio" ? track.id : 0); else run("edit.paste", Object.assign({ at: Math.round(ranged ? sel.start : now) }, focused ? { tracks: [focusTrack] } : {}));
    }
    // the keys of the tools
    Shortcut { sequence: "T"; enabled: win.free; onActivated: win.tool = "time" }
    Shortcut { sequence: "V"; enabled: win.free; onActivated: win.tool = "move" }
    Shortcut { sequence: "R"; enabled: win.free; onActivated: win.tool = "razor" }
    Shortcut { sequence: "Y"; enabled: win.free; onActivated: win.tool = "slip" }
    Shortcut { sequence: "E"; enabled: win.free && win.focused; onActivated: { win.spectral = true; win.tool = "marquee" } }
    AppKeys { anchors.fill: parent }

    // ── dragging a file of the session onto the tracks
    property var carry: null                // { path, name }
    property point carryAt: Qt.point(0, 0)
    function drop() { const c = carry; carry = null; if (!c) return; const p = timeline.mapFromItem(root, carryAt.x, carryAt.y); if (timeline.contains(p)) timeline.take([c.path], p) }

    // ── the window
    Item {
        id: root
        anchors.fill: parent
        anchors.rightMargin: win.full ? 0 : Theme.s2
        anchors.bottomMargin: win.full ? 0 : Theme.padY

        Bar { id: bar; app: win; visible: !win.full; anchors.top: parent.top; anchors.topMargin: Theme.s3; anchors.left: parent.left; anchors.leftMargin: Theme.px(7); anchors.right: parent.right; anchors.rightMargin: Theme.s2; height: visible ? Theme.controlSm + Theme.px(4) : 0 }

        Item {
            id: work
            visible: !win.starting
            anchors.top: bar.bottom; anchors.topMargin: win.full ? 0 : Theme.s3
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            readonly property real high: height - transport.height - Theme.s2

            Column {
                id: pagesLeft
                visible: !win.full
                width: Theme.px(46)
                spacing: Theme.px(2)
                Repeater {
                    model: [["media", "folder-simple", "media (Ctrl+B)"], ["effects", "magic-wand", "effects"], ["restore", "=audionoisereduction", "restoration"], ["markers", "bookmark-simple", "markers"], ["history", "clock-counter-clockwise", "history"]]
                    delegate: RailButton { required property var modelData; icon: modelData[1]; tip: modelData[2]; on: win.library === modelData[0] && win.libraryShown; onClicked: win.showLibraryPage(modelData[0]) }
                }
            }
            Loader {
                id: lib
                active: win.libraryShown
                visible: active
                x: pagesLeft.width; width: win.wide; height: work.high
                sourceComponent: ({ media: mediaPage, effects: effectsPage, restore: restorePage, markers: markersPage, history: historyPage })[win.library] || mediaPage
            }
            Component { id: mediaPage; MediaPage { app: win } }
            Component { id: effectsPage; EffectsPage { app: win } }
            Component { id: restorePage; RestorePage { app: win } }
            Component { id: markersPage; MarkersPage { app: win } }
            Component { id: historyPage; HistoryPage { app: win } }

            Timeline {
                id: timeline
                app: win
                x: win.full ? 0 : lib.active ? lib.x + lib.width + Theme.s2 : pagesLeft.width
                width: (win.full ? parent.width : side.active ? side.x - Theme.s2 : pagesRight.x - Theme.s2) - x
                height: work.high
            }

            Loader {
                id: side
                active: win.panelShown
                visible: active
                width: Theme.px(316); height: work.high
                anchors.right: pagesRight.left; anchors.rightMargin: Theme.px(2)
                sourceComponent: ({ clip: clipPage, rack: rackPage, mixer: mixerPage, analysis: analysisPage, "export": exportPage })[win.page] || clipPage
            }
            Component { id: clipPage; ClipPage { app: win } }
            Component { id: rackPage; RackPage { app: win } }
            Component { id: mixerPage; MixerPage { app: win } }
            Component { id: analysisPage; AnalysisPage { app: win } }
            Component { id: exportPage; ExportPage { app: win } }
            Column {
                id: pagesRight
                visible: !win.full
                width: Theme.px(46)
                anchors.right: parent.right; anchors.rightMargin: -Theme.s2
                spacing: Theme.px(2)
                Repeater {
                    model: [["clip", "sliders-horizontal", "properties (Ctrl+I)"], ["rack", "=audiorack", "effects rack"], ["mixer", "=audiomixer", "mixer"], ["analysis", "=audioanalysis", "analysis"], ["export", "export", "export (Ctrl+E)"]]
                    delegate: RailButton { required property var modelData; atRight: true; icon: modelData[1]; tip: modelData[2]; on: win.page === modelData[0] && win.panelShown; onClicked: win.showPage(modelData[0]) }
                }
            }
            // how wide the panel at the left is
            MouseArea {
                visible: lib.active
                x: lib.x + lib.width; width: Theme.s2; height: work.high
                hoverEnabled: true; preventStealing: true; cursorShape: Qt.SplitHCursor
                onPositionChanged: (m) => { if (pressed) win.wide = Math.round(Math.max(Theme.px(250), Math.min(work.width * 0.45, mapToItem(work, m.x, 0).x - lib.x))) }
                onReleased: Store.setValue("audio/wide", win.wide / Theme.px(1))
                onDoubleClicked: { win.wide = Theme.px(296); Store.setValue("audio/wide", 296) }
                Rectangle { anchors.centerIn: parent; width: Theme.px(3); height: Theme.px(48); radius: width / 2; color: parent.pressed ? Theme.primary : parent.containsMouse ? Theme.textFaint : "transparent" }
            }
            Transport { id: transport; app: win; line: timeline; x: Theme.px(7); y: work.height - height; width: parent.width - x }
        }

        Item {
            visible: win.starting
            anchors.fill: parent
            anchors.topMargin: bar.y + bar.height + Theme.s3
            Loader { anchors.fill: parent; active: win.starting && !win.opening.length; sourceComponent: Start { app: win } }
            Txt { visible: win.opening.length > 0; anchors.centerIn: parent; text: "Opening " + win.opening + "…"; textFormat: Text.PlainText; font.weight: Theme.wStrong }
        }
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: (d) => {
                const l = Array.from(d.urls).map(u => decodeURIComponent(u.toString().replace(/^file:\/\//, "")));
                if (!l.length) return;
                if (win.starting) { win.openPath(l[0]); return }
                const p = timeline.mapFromItem(root, d.x, d.y);
                if (timeline.contains(p)) timeline.take(l, p); else win.bringIn(l, win.now);
            }
        }
        Plate {
            visible: win.carry !== null
            x: win.carryAt.x + Theme.px(12); y: win.carryAt.y + Theme.px(8); z: 50
            width: tag.width + Theme.s4; height: Theme.controlSm
            Row {
                id: tag
                anchors.centerIn: parent; spacing: Theme.px(6)
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "=audiowave"; size: Theme.px(14); color: Theme.primary }
                Txt { anchors.verticalCenter: parent.verticalCenter; text: win.carry ? win.carry.name : ""; textFormat: Text.PlainText; width: Math.min(implicitWidth, Theme.px(220)); elide: Text.ElideMiddle; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            }
        }
    }
    // the wave of each document for the home screen, taken once it is open or saved
    function posterOf(p) { return Os.cacheDir("shade-audio") + "/" + Qt.md5(p) + ".png" }
    Timer {
        id: poster
        property string of
        function take(p) { of = p; restart() }
        interval: 900
        onTriggered: timeline.overview.grabToImage((r) => r.saveToFile(win.posterOf(of)), Qt.size(480, 110))
    }
    readonly property alias slowly: slow.done
    Timer { id: slow; property bool done: false; interval: 400; onTriggered: done = true }
    Toast { id: toast; x: win.starting ? (win.width - width) / 2 : timeline.x + (timeline.width - width) / 2; y: win.height - height - Theme.px(130) }
    MenuCard { id: menu; width: Theme.px(264); onGone: win.back(true) }
    AskCard { id: card; onClosed: win.back(true) }
    NameCard { id: nameCard; onClosed: win.back(true) }
    FormCard { id: form; app: win; onClosed: win.back(true) }
    Finder { id: finder; app: win; onClosed: win.back(true) }
    Settings { id: prefs; app: win; onClosed: win.back(true) }
}
