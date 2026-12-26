import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeFilm

// shade film: a project's media, titles and effects at the left, the picture large in the middle, what
// the chosen clip is set to at the right, the timeline under all of it. FilmCraft's engine does the
// work (engine/); here is what the parts of the window share. There is no menu: what has no place of
// its own is found by name (Find, Ctrl+K), every command of the engine.
Window {
    id: win
    width: Store.number("film/width", 1640)
    height: Store.number("film/height", 1000)
    minimumWidth: 900
    minimumHeight: 600
    visible: true
    color: Theme.windowTint
    title: (doc.dirty ? "• " : "") + (doc.title || "") + (doc.title ? " — " : "") + "Video Editor"

    // ── the project, as the engine tells it
    readonly property var engine: office
    readonly property var doc: office.state.doc || ({ title: "", dirty: false, items: 0, tabs: [] })
    readonly property var seq: office.state.seq || null
    readonly property var bins: office.state.bins || []
    readonly property var sel: office.state.sel || ({ clips: [], fades: [], captions: [], items: [], edits: [], layers: [] })
    readonly property var switches: office.state.switches || ({})
    readonly property var source: office.state.source || null
    readonly property var clip: office.state.clip || null
    readonly property var fade: office.state.fade || null
    readonly property var mixer: office.state.mixer || null
    readonly property var jobs: office.state.jobs || []
    readonly property var clock: office.state.clock || ({ t: 0, playing: "", speed: 0 })
    readonly property var meters: office.state.meters || ({})
    readonly property bool hasClip: clip !== null && clip !== undefined && clip.id !== undefined
    readonly property bool hasFade: fade !== null && fade !== undefined && fade.id !== undefined
    readonly property bool hasSeq: seq !== null && seq !== undefined && seq.id !== undefined
    readonly property bool hasSource: source !== null && source !== undefined && source.item !== undefined
    readonly property var says: office.state.says || []
    property int heard: 0
    onSaysChanged: {
        for (const s of says) if (s.n > heard) {
            heard = s.n;
            if (s.text) say(plain(s.text), s.error ? "warn" : "info");
            else if (s.show === "source") { front = "source"; showSource = true }
            else if (s.show === "converted") { const f = coming[s.from]; delete coming[s.from]; say(fileName(s.from) + " was converted and imported", "done"); if (f) f([s.id]) }
            else if (s.show === "sequence") front = "program";
            else if (s.show === "reveal") { library = "media"; showLibrary = true; reveal(s.id) }
        }
    }
    signal reveal(int item)

    // ── time: ticks everywhere, 254 016 000 000 of them a second
    readonly property real second: 254016000000
    readonly property real fd: hasSeq ? seq.fd : second / 25
    readonly property real now: clock.playing === "source" ? held : clock.t
    property real held: 0                   // where the program stands while the source plays
    onClockChanged: if (clock.playing !== "source") held = clock.t
    readonly property real sourceNow: clock.playing === "source" ? clock.t : hasSource ? source.t : 0
    readonly property bool playing: clock.playing === "program"
    readonly property bool sourcePlaying: clock.playing === "source"
    function snapFrame(t, f) { const d = f || fd; return Math.round(t / d) * d }
    function two(n) { return n < 10 ? "0" + n : String(n) }
    // timecode; `o`: of something else than the sequence ({ fd, base, startFrame, drop })
    function tc(t, o) {
        const s = o || seq || { fd: second / 25, base: 25, startFrame: 0, drop: false };
        let f = Math.round(t / s.fd) + (o && o.plain ? 0 : s.startFrame || 0);
        const neg = f < 0, base = s.base || 25;
        f = Math.abs(f);
        if (s.drop && (base === 30 || base === 60)) {
            const d = base / 15, ten = base * 600 - 9 * d, one = base * 60 - d, n = Math.floor(f / ten), m = f % ten;
            f += 9 * d * n + (m >= d ? d * Math.floor((m - d) / one) : 0);
        }
        const r = f % base, S = Math.floor(f / base);
        return (neg ? "-" : "") + two(Math.floor(S / 3600)) + ":" + two(Math.floor(S / 60) % 60) + ":" + two(S % 60) + (s.drop ? ";" : ":") + (base > 99 ? String(r).padStart(3, "0") : two(r));
    }
    // how long something is, short: 4:06, 1:02:15
    function long(t, d) { return tc(t, { fd: d || fd, base: hasSeq ? seq.base : 25, startFrame: 0, drop: false }).replace(/^00:0?/, "") }
    function clockOf(t) { const s = Math.round(t / second), h = Math.floor(s / 3600); return (h ? h + ":" + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ":" + two(s % 60) }
    // typed: 1:02:10, 210 (2 s 10), +12, -5 (frames from here)
    function readTime(text, here, o) {
        const s = o || seq || { fd: fd, base: 25, startFrame: 0 }, base = s.base || 25, w = String(text).trim();
        if (/^[+-]\d+$/.test(w)) return here + Number(w) * s.fd;
        const p = /[:;.,]/.test(w) ? w.split(/[:;.,]/).map(Number) : (w.replace(/\D/g, "").padStart(8, "0").match(/../g) || []).map(Number);
        if (p.some(isNaN)) return NaN;
        while (p.length < 4) p.unshift(0);
        return (((p[0] * 60 + p[1]) * 60 + p[2]) * base + p[3] - (s.startFrame || 0)) * s.fd;
    }
    function blend(a, b, k) { return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1) }
    // the engine's names as they are spelled here
    function us(t) { return String(t).replace(/Colour/g, "Color").replace(/colour/g, "color").replace(/isation\b/g, "ization").replace(/Centre/g, "Center").replace(/centre/g, "center").replace(/Grey/g, "Gray") }
    function hexOf(v) { if (typeof v === "string") return v.slice(0, 7); return v && v.length >= 3 ? String(Qt.rgba(v[0], v[1], v[2], 1)) : "" }
    // ── the colors of things: the wallpaper's accents and the terminal's colors (Theme), never the
    // engine's own. Tracks take turns: pictures through the accents, sounds through the terminal's.
    readonly property var accents_: [Theme.primary, Theme.tertiary, Theme.secondary, Theme.primaryDim, Theme.tertiaryDim, Theme.secondaryDim]
    readonly property var terminal: [Theme.c("cyan", "#56b6c2"), Theme.green, Theme.c("magenta", "#c678dd"), Theme.yellow, Theme.c("blue", "#61afef"), Theme.orange]
    function trackInk(kind, n) { const l = kind === "audio" ? terminal : accents_; return kind === "captions" ? Theme.yellow : l[(Math.max(1, n || 1) - 1) % l.length] }
    function kindInk(kind) { return ({ video: accents_[0], still: accents_[1], generated: accents_[2], sequence: terminal[4], multicam: terminal[4], audio: terminal[0], title: terminal[2], adjustment: terminal[5], script: terminal[1] })[kind] || Theme.textMuted }
    // what can be chosen instead: how it is called here, the engine's name it is kept under
    property var labelNames: Store.value("film/labels", ({})) || ({})        // what the person calls them
    function nameLabel(n, t) { const m = Object.assign({}, labelNames); if (t.trim().length) m[n] = t.trim(); else delete m[n]; labelNames = m; Store.setValue("film/labels", m) }
    readonly property var labels: [["Accent", "Tan", Theme.primary], ["Second accent", "Cerulean", Theme.secondary], ["Third accent", "Purple", Theme.tertiary], ["Red", "Rose", Theme.red], ["Orange", "Brown", Theme.orange], ["Yellow", "Yellow", Theme.yellow], ["Green", "Green", Theme.green], ["Cyan", "Teal", terminal[0]], ["Blue", "Blue", terminal[4]], ["Magenta", "Magenta", terminal[2]]].map(x => ({ text: labelNames[x[1]] || x[0], plain: x[0], name: x[1], color: x[2] }))
    // the others the engine has, in older projects
    readonly property var olds: ({ Mango: "Brown", Forest: "Green", Caribbean: "Teal", Iris: "Blue", Violet: "Purple", Lavender: "Magenta" })
    function labelOf(name) { const n = olds[name] || name; return labels.find(l => l.name === n) || null }
    // a menu of them; pick("") is none of them
    function inkMenu(none, pick, now, title) { return (none ? [{ text: none, icon: "arrow-counter-clockwise", run: () => pick("") }, null] : []).concat(labels.filter(l => !title || l.name !== "Rose").map(l => ({ text: l.text, ink: l.color, on: !!now && labelOf(now) === l, run: () => pick(l.name) }))) }
    // a color as it reads on dark glass: "@name", or one mixed by hand
    function tone(c) { c = String(c); if (c.charAt(0) === "@") { const l = labelOf(c.slice(1)); return l ? l.color : Theme.textMuted } const q = Qt.color(c); return Qt.hsla(Math.max(0, q.hslHue), Math.min(0.62, q.hslSaturation), 0.56, 1) }

    // ── playing
    property string front: "program"        // the monitor the keys go to
    property bool showSource: false
    onShowSourceChanged: if (!showSource) front = "program"
    readonly property bool sourceShown: showSource && hasSource
    property bool looping: false
    onLoopingChanged: office.ask("monitor", { loop: looping })
    property int quality: Store.number("film/quality", 100)
    onQualityChanged: { Store.setValue("film/quality", quality); office.ask("monitor", { quality: quality }) }
    readonly property string active_: front === "source" && sourceShown ? "source" : "program"
    function play(which, speed, more) { office.ask("play", Object.assign({ which: which || active_, speed: speed || 1 }, more || {}), answer()) }
    function stop() { office.ask("stop") }
    function toggle(which) { const w = which || active_; if (clock.playing === w) stop(); else play(w) }
    signal pull(int way)                    // a cut that is looked at runs that way; 0 stops it there
    function shuttle(way) {
        if (view === "trim") { pull(way); return }
        const s = clock.playing.length ? clock.speed : 0;
        play(active_, way * s > 0 ? Math.max(-16, Math.min(16, s * 2)) : way);
    }
    function seek(t, which) {
        const src = (which || "program") === "source";
        office.ask("view", { which: src ? "source" : "program", t: Math.max(0, Math.round(t)) });
        if (src) front = "source"; else front = "program";
    }

    // ── what is asked of it; what goes wrong is said
    function say(m, kind) { toast.show(m, kind) }
    function exportsWithEncode() { return Os.has("shade-encode") && Os.has("HandBrakeCLI") && Store.value("film/exportWith", "encode") !== "quick" }
    function encodeAll(all) {
        const l = all.filter(q => q.d > 0);
        if (!l.length) { say(all.length ? "the sequence is empty" : "no sequences here", "warn"); return }
        for (const q of l) encode({ start: true, params: {} }, { id: q.sequence || q.id, name: q.name });
        say(l.length === 1 ? "exporting “" + l[0].name + "” with Encoder" : "exporting " + l.length + " sequences with Encoder");
        page = "export"; showPanel = true;
    }
    // (a sequence made from a clip is called like its file)
    function filmName(q) { return String(q.name || doc.title || "film").replace(/\.(mov|mp4|m4v|mkv|avi|mxf|webm|mts|m2ts|mpg)$/i, "") }
    // renders a sequence (the open one, or `seq`) for shade-encode, with what the export page is set to
    function encode(o, seq) {
        const p = Object.assign({}, o.params), name = o.name || filmName(seq || win.seq);
        if (seq) { p.sequences = [seq.id]; p.range = "entire" }
        ask("outside.export", { to: "encode", name: name, preset: Store.value("film/encodePreset", "Fast 1080p30"), folder: Store.value("film/exportFolder", Os.home + "/Videos"), encode: o.start, start: true, params: p }, o.then || (() => {}));
    }
    function plain(e) { e = String(e).replace(/^Edit failed: /, "");
        return Theme.cap(String(e).trim().replace(/^command `[^`]+` is not available right now: /, "").replace(/^invalid parameters for `[^`]+`: /, "").replace(/`/g, ""));
    }
    property int waiting: 0
    onWaitingChanged: if (!waiting) { slow.stop(); slow.done = false } else if (!slow.running && !slow.done) slow.start()
    function answer(then, quiet) { waiting++; return (v, e) => { waiting--; if (e.length) { if (!quiet) say(plain(e), "warn") } else if (then) then(v) } }
    function ask(what, arg, then) { office.ask(what, arg || {}, answer(then)) }
    function run(id, params, then) { office.ask("run", { id: id, params: params || {} }, answer(then)) }
    function look(id, params, then) { office.ask("run", { id: id, params: params || {} }, answer(then, true)) }
    // a value while it is dragged: the newest once the one before it is done, all of them one step back
    property var sliding: ({ busy: false, next: null, key: "", n: 0 })
    function live(id, params, last) {
        const s = sliding, key = id + "/" + (params.clip || params.transition || params.strip || "") + "/" + (params.effect || "") + "/" + (params.param || params.key || params.control || "");
        if (s.key !== key) { s.key = key; s.n++; s.begin = true }
        const p = Object.assign({}, params, { merge: "ui" + s.n });
        if (s.begin) { p.begin = true; s.begin = false }
        if (last) s.key = "";
        if (s.busy) { if (s.next && s.next[1].begin) p.begin = true; s.next = [id, p]; return }
        s.busy = true;
        office.ask("run", { id: id, params: p }, (v, e) => {
            s.busy = false;
            if (e.length) win.say(win.plain(e), "warn");
            if (s.next) { const n = s.next; s.next = null; win.liveNow(n[0], n[1]) }
        });
    }
    function liveNow(id, p) {
        const s = sliding;
        s.busy = true;
        office.ask("run", { id: id, params: p }, (v, e) => { s.busy = false; if (s.next) { const n = s.next; s.next = null; win.liveNow(n[0], n[1]) } });
    }
    // an effect's setting on the chosen clip
    function setParam(effect, param, value, last, more) { live("effects.setParam", Object.assign({ clip: clip.id, effect: effect, param: param, value: value }, more || {}), last !== false) }

    // ── everything the engine can do, by name
    property var commands: []
    property var byId: ({})
    property var effects: []
    property var keysOf: ({})               // a command's keys, as they are written
    property var bound: []                  // [{ keys, id }] FilmCraft's own, but for what every shade app has
    readonly property var taken: ["undo", "redo", "cut", "copy", "paste", "selectAll", "save", "saveCopy", "open", "create", "exportAs", "details", "sidebar", "zoomIn", "zoomOut", "zoomFit", "find", "link", "remove", "quit", "interfaceLarger", "interfaceSmaller", "interfaceReset", "back", "play", "fullScreen"].reduce((l, n) => l.concat(Array.from(Keymap[n])), [])
    function lookAtKeys() {
        look("shortcuts.list", { assigned: true, platform: "linux" }, (v) => {
            const all = [], names = {}, used = new Set(taken.map(k => k.toLowerCase()));
            // where a key means one thing in a panel and another elsewhere, the timeline has it
            const rank = (p) => p === "Timeline" ? 0 : !p ? 1 : 2;
            const rows = [];
            for (const c of v) for (const s of c.shortcuts) if (!s.panel || s.panel === "Timeline") rows.push({ id: c.id, keys: s.display, panel: s.panel });
            rows.sort((a, b) => rank(a.panel) - rank(b.panel));
            for (const r of rows) {
                const k = r.keys.toLowerCase();
                if (used.has(k) || /^multicam\./.test(r.id) && !/amera\d$/.test(r.id)) continue;
                used.add(k);
                all.push({ id: r.id, keys: r.keys });
                if (!names[r.id]) names[r.id] = r.keys;
            }
            for (const p of [["edit.undo", "undo"], ["edit.redo", "redo"], ["edit.cut", "cut"], ["edit.copy", "copy"], ["edit.paste", "paste"], ["edit.selectAll", "selectAll"], ["file.save", "save"], ["edit.clear", "remove"]]) names[p[0]] = Keymap[p[1]][0];
            bound = all; keysOf = names;
        });
    }
    function keyOf(id) { return keysOf[id] || "" }
    function tipOf(text, id) { return text + (keysOf[id] ? " (" + keysOf[id] + ")" : "") }
    // a line for a menu: a command under a name of ours
    function item(text, icon, id, params, more) { return Object.assign({ text: text, icon: icon, key: keyOf(id), run: () => win.begin(id, params) }, more || {}) }
    // runs it, or asks first for what it can't do without
    function begin(id, params) {
        const c = byId[id];
        if (id === "edit.find" && !params) { search(); return }
        if (id === "trim.edit") { view === "trim" ? view = "" : trim(); return }
        // which of the two pictures is meant: the one that was used last
        if (c && /^(markers|playhead)\./.test(id) && c.fields.some(f => f.id === "target") && !(params && params.target)) params = Object.assign({ target: active_ === "source" ? "source" : "program" }, params || {});
        const lacks = c && c.fields.some(f => f.need && (!params || params[f.id] === undefined));
        if (lacks) form.show(c, params || {}); else run(id, params || {});
    }
    function fill(id, params) { if (byId[id]) form.show(byId[id], params || {}) }

    // ── dragging something from one part of the window to another
    property var carry: null                // { kind: item | effect | fade | preset | template | words, …, name, icon }
    property point carryAt: Qt.point(0, 0)
    function drop() {
        const c = carry;
        carry = null;
        if (!c) return;
        const over = (i) => { const p = i.mapFromItem(root, carryAt.x, carryAt.y); return i.visible && i.contains(p) ? p : null };
        let p = over(timeline);
        if (p) { timeline.take(c, p); return }
        p = lib.item ? over(lib) : null;
        if (p && lib.item.take && lib.item.take(c, p)) return;
        p = over(monitors);
        if (p) monitors.take(c, p);
    }

    // ── the panels
    property string library: Store.value("film/library", "media")       // media, files, effects, titles, words, voice
    property string page: Store.value("film/page", "clip")              // clip, color, sound, mixer, markers, history, sequence, export
    onLibraryChanged: Store.setValue("film/library", library)
    onPageChanged: Store.setValue("film/page", page)
    property bool showLibrary: Store.flag("film/showLibrary", true)
    property bool showPanel: Store.flag("film/showPanel", true)
    property bool showTimeline: true
    property real wide: Theme.px(Store.number("film/wide", 304))
    readonly property bool full: visibility === Window.FullScreen
    readonly property bool panelShown: showPanel && !full && !starting && (width >= Theme.px(1120) || !showLibrary)
    readonly property bool libraryShown: showLibrary && !full && !starting
    property real share: Store.number("film/share", 0.42)                // how much of the height is the timeline's
    property string tool: "select"
    property string view: ""                // over the film's picture: "", trim, compare
    property var slipping: null             // { clip, delta } while one is
    // the cut that is chosen, or the nearest
    function trim() { if (sel.edits.length) view = "trim"; else run("trim.selectNearest", { kind: "roll" }, () => win.view = "trim") }
    function showPage(n) { if (page === n && panelShown) { showPanel = false; return } page = n; showPanel = true }
    function showLibraryPage(n) { if (library === n && libraryShown) { showLibrary = false; return } library = n; showLibrary = true }
    function search() { searcher.start() }
    function find(text) { finder.start(text || "") }
    function project(at) { whole.start(at || "") }
    function settings(at) { prefs.start(at || "") }
    // the picture alone, on another screen: "", program or cameras
    property string away: ""
    property var awayScreen: null
    Loader { active: win.away.length > 0; sourceComponent: Second { app: win } }
    function menuAt(item, x, y, list) { menu.show(item, x, y, list) }
    function pickColor(item, now, none, then) { colorCard.show(item, now || "", none, then) }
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
    readonly property var mediaGlobs: ["mp4", "mov", "m4v", "mkv", "webm", "avi", "divx", "dv", "mxf", "mts", "m2ts", "ts", "mpg", "wav", "mp3", "flac", "aac", "m4a", "ogg", "opus", "aif", "aiff", "png", "jpg", "jpeg", "webp", "tif", "tiff", "bmp", "gif", "heic", "psd", "exr", "dpx", "dng", "cr2", "nef", "arw", "xml", "fcpxml", "otio", "edl", "prproj", "aaf", "omf", "ale", "srt", "vtt", "ass", "scc", "fcproj"].map(e => "*." + e)
    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function folderOf(p) { return p.slice(0, p.lastIndexOf("/")) }
    function short(p) { return p.indexOf(Os.home) === 0 ? "~" + p.slice(Os.home.length) : p }
    readonly property string here: Store.value("film/folder", Os.home + "/Videos")
    // then: with all the paths
    function choose(mode, args, then, from) {
        Os.run(["shade-files", "--choose", mode].concat(args, [from || here]), (code, out) => {
            if (code === -1) { say("needs shade-files to choose a file", "warn"); return }
            let r = {};
            try { r = JSON.parse(out) } catch (e) { return }
            if (r.paths && r.paths.length) { Store.setValue("film/folder", win.folderOf(r.paths[0])); then(r.paths) }
        }, "", 0);
    }
    function chooseOne(title, accept, name, globs, then) { choose("open", ["--title", title, "--accept", accept, "--filters", JSON.stringify([{ name: name, globs: globs }])], (l) => then(l[0])) }
    function chooseSave(title, name, globs, then) { choose("save", ["--title", title, "--accept", "save", "--name", name, "--filters", JSON.stringify([{ name: title, globs: globs }])], (l) => then(l[0])) }
    function leaveDoc(then) {
        if (!begun || !doc.dirty) { then(); return }
        card.ask("Save “" + doc.title + "” first?", "Changes made since the last save will be lost.",
                 [{ text: "don't save", kind: "danger", run: then }, { text: "save", kind: "primary", run: () => win.save(then) }]);
    }
    function came() { view = ""; home = false; begun = true; front = "program"; showSource = false; back(true); timeline.fit() }
    function create(arg) { leaveDoc(() => ask("new", arg, came)) }
    function openPath(p) {
        if (!/\.(fcproj|json)$/i.test(p)) { const l = [p]; if (begun && !home) bringIn(l); else leaveDoc(() => ask("new", { name: fileName(p).replace(/\.[^.]*$/, "") }, () => { came(); bringIn(l) })); return }
        if (!Os.exists(p)) { say(fileName(p) + " no longer exists", "warn"); return }
        leaveDoc(() => {
            opening = fileName(p);
            office.ask("open", { path: p }, (v, e) => {
                opening = "";
                if (e.length) { say(fileName(p) + " couldn't be opened: " + plain(e), "warn"); return }
                came();
                poster.take(p);
                if (v && v.missingMedia) { say(v.missingMedia + (v.missingMedia === 1 ? " file is missing" : " files are missing") + ". Find them in project settings", "warn"); library = "media" }
            });
        });
    }
    function chooseOpen() { chooseOne("open a project", "open", "Projects and media", ["*.fcproj"].concat(mediaGlobs), openPath) }
    property var coming: ({})               // old files being converted: what to do with each when it is in
    // DivX, Xvid and DV can't be read, nor interlaced or 4:4:4 H.264 and 4:4:4 H.265: they are converted first, by ffmpeg
    function foreign(c) { return /^(mpeg4|msmpeg4|dvvideo)/.test(c) || /^(h264|hevc)/.test(c) && /444|gbr/.test(c) || /^h264/.test(c) && /,(tt|bb|tb|bt)\b/.test(c) }
    function bringIn(paths, bin, then) {
        const old = paths.filter(p => /\.(avi|divx|dv|mov|mkv|mp4|m4v|mts|m2ts|ts|mxf|mpg|mpeg)$/i.test(p));
        if (!old.length) { bringNow(paths, bin, then); return }
        Os.run(["sh", "-c", 'for f; do c=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,profile,pix_fmt,field_order -of csv=p=0 "$f" 2>/dev/null | head -n 1); printf "%s\\n" "$c"; done', "sh"].concat(old), (code, out) => {
            const c = code === 0 ? out.split("\n") : [], turn = old.filter((p, i) => win.foreign(c[i] || "")), rest = paths.filter(p => turn.indexOf(p) < 0);
            if (rest.length) bringNow(rest, bin, then);
            for (const p of turn) { if (then) coming[p] = then; ask("outside.bring", Object.assign({ path: p }, bin ? { bin: bin } : {})) }
            if (turn.length) say(turn.length === 1 ? fileName(turn[0]) + " uses a format that has to be converted first" : turn.length + " files use formats that have to be converted first");
        });
    }
    function bringNow(paths, bin, then) {
        const captions = paths.filter(p => /\.(srt|vtt|ass|ssa|scc|mcc|stl|ttml|dfxp)$/i.test(p)), rest = paths.filter(p => captions.indexOf(p) < 0);
        for (const c of captions) run("captions.import", { path: c }, () => say("captions imported from " + fileName(c), "done"));
        if (rest.length) run("file.import", Object.assign({ paths: rest }, bin ? { bin: bin } : {}), (v) => {
            for (const e of v.errors || []) say(plain(typeof e === "string" ? e : e.error || JSON.stringify(e)), "warn");
            const lost = Array.from(v.documents || []).map(d => ({ name: fileName(d.path || ""), said: Array.from(d.report || []), away: Array.from(d.offlineMedia || d.missingMedia || []) })).filter(d => d.said.length || d.away.length);
            if (lost.length) askFirst("Some items weren't imported", lost.map(d => (d.away.length ? d.away.length + (d.away.length === 1 ? " media file is missing" : " media files are missing") + ". Find them in project settings.\n" : "") + d.said.slice(0, 6).map(x => plain(x.replace(/ \([^)]*::[^)]*\)/, ""))).join("\n") + (d.said.length > 6 ? "\nand " + (d.said.length - 6) + " more" : "")).join("\n\n"), [{ text: "OK", kind: "primary", told: true, run: () => {} }]);
            if (then && v.items && v.items.length) then(v.items);
        });
    }
    // the file for something that is missing; another one than it was only when that is meant
    function relink(item, name, path) {
        office.ask("run", { id: "media.relink", params: { item: item, path: path } }, (v, e) => {
            if (!e.length) { say(name + " relinked", "done"); return }
            if (/doesn't match/.test(e)) askFirst("Relink “" + fileName(path) + "”?", "This file doesn't match “" + name + "”: " + plain(e.replace(/^.*?: /, "")).toLowerCase() + ".", [{ text: "relink anyway", kind: "primary", run: () => run("media.replaceFootage", { item: item, path: path }) }]);
            else say(plain(e), "warn");
        });
    }
    function chooseMedia(bin) { choose("open", ["--multiple", "--title", "import media", "--accept", "import", "--filters", JSON.stringify([{ name: "Video, audio, images and timelines", globs: mediaGlobs }])], (l) => bringIn(l, bin)) }
    function save(then) {
        if (!path.length) { saveCopy(then); return }
        office.ask("save", {}, (v, e) => {
            if (!e.length) { poster.take(path); if (then) then(); else say("saved", "done"); return }
            if (e === "changed-on-disk")
                card.ask("File changed on disk", fileName(path) + " was changed outside Video Editor. Overwriting it will lose those changes.",
                         [{ text: "save a copy", run: () => saveCopy(then) }, { text: "overwrite", kind: "danger", run: () => office.ask("save", { force: true }, (v, e) => e.length ? say("Could not save: " + plain(e), "warn") : then ? then() : say("saved", "done")) }]);
            else say("Could not save: " + plain(e), "warn");
        });
    }
    function saveCopy(then) {
        chooseSave("save the project", (doc.title || "Untitled").replace(/\//g, "-") + ".fcproj", ["*.fcproj"], (p) => {
            if (!/\.fcproj$/i.test(p)) p += ".fcproj";
            office.ask("save", { path: p }, (v, e) => { if (e.length) { say("Could not save: " + plain(e), "warn"); return } poster.take(p); if (then) then(); else say("saved as " + fileName(p), "done") });
        });
    }
    function lookForLost() {
        look("file.recoveryList", {}, (v) => lost = v.filter(r => !r.cleanExit));
        look("file.recentProjects", {}, (v) => recent = v.projects.filter(p => p.exists));
    }
    function recover(r) { leaveDoc(() => run("file.recover", { id: r.id }, came)) }
    onHomeChanged: if (home) lookForLost()

    onClosing: (e) => {
        if (begun && doc.dirty && !leaving) { e.accepted = false; leaveDoc(() => { leaving = true; win.close() }); return }
        if (visibility === Window.Windowed) { Store.setValue("film/width", width); Store.setValue("film/height", height) }
        Store.setValue("film/showLibrary", showLibrary); Store.setValue("film/showPanel", showPanel); Store.setValue("film/share", share);
    }
    Component.onCompleted: {
        office.ask("commands", {}, (v) => { const m = {}; for (const c of v) m[c.id] = c; commands = v; byId = m });
        office.ask("effects", {}, (v) => effects = v);
        office.ask("monitor", { quality: quality });
        lookAtKeys();
        lookForLost();
        if (startPath === "demo:" || startPath.slice(-6) === "/demo:") create({ demo: true }); else if (startPath.length) openPath(startPath);
        back(true);
    }
    Connections { target: office; function onFailed(m, what) { win.say(win.plain(m), "warn") } }
    // what goes on by itself: playing that ends, long jobs, copies of unsaved work
    Timer { interval: win.clock.playing.length || win.jobs.length ? 200 : 1500; running: true; repeat: true; onTriggered: office.ask("tick") }

    // ── keys. Out of the panels' fields, back to the timeline:
    function back(all) { if (all || !activeFocusItem || !activeFocusItem.keyTarget) keys.forceActiveFocus() }
    readonly property bool can: begun && !home
    readonly property bool free: can && keys.activeFocus && !finder.visible && !prefs.visible && !whole.visible
    Item { id: keys; focus: true }
    function remove() {
        if (sel.items.length && !sel.clips.length && !sel.fades.length && !sel.captions.length) run("project.delete");
        else if (sel.mask) run("masks.remove", {});
        else if (sel.layers.length && page === "clip" && hasClip && clip.kind === "title") run("graphics.deleteLayer", {});
        else run("edit.clear");
    }
    Shortcut {
        sequences: Keymap.back
        onActivated: {
            if (win.home && win.begun) win.home = false;
            else if (win.carry) win.carry = null;
            else if (win.view.length) win.view = "";
            else if (win.clock.playing.length) win.stop();
            else if (win.tool !== "select") win.tool = "select";
            else if (win.can && (win.sel.clips.length || win.sel.fades.length || win.sel.items.length || win.sel.captions.length)) { win.run("edit.deselectAll"); if (win.sel.items.length) win.run("project.deselectAll") }
            else if (win.full) win.visibility = Window.Windowed;
            win.back(true);
        }
    }
    Shortcut { sequence: Keymap.play[0]; enabled: win.free; onActivated: win.toggle() }
    Shortcut { sequence: "K"; enabled: win.free; onActivated: win.view === "trim" ? win.pull(0) : win.stop() }
    Shortcut { sequence: "L"; enabled: win.free; onActivated: win.shuttle(1) }
    Shortcut { sequence: "J"; enabled: win.free; onActivated: win.shuttle(-1) }
    Shortcut { sequence: "Shift+Space"; enabled: win.free; onActivated: win.play("program", 1, { at: win.seq.in || 0, from: win.seq.in || 0, to: win.seq.out !== null ? win.seq.out + win.fd : win.seq.end }) }
    Shortcut { sequence: "="; enabled: win.free; onActivated: timeline.zoomBy(1.4) }
    Shortcut { sequence: "-"; enabled: win.free; onActivated: timeline.zoomBy(1 / 1.4) }
    Shortcut { sequence: "\\"; enabled: win.free; onActivated: timeline.fit() }
    Shortcut { sequences: Keymap.zoomIn; enabled: win.can; onActivated: timeline.zoomBy(1.4) }
    Shortcut { sequences: Keymap.zoomOut; enabled: win.can; onActivated: timeline.zoomBy(1 / 1.4) }
    Shortcut { sequences: Keymap.zoomFit; enabled: win.can; onActivated: timeline.fit() }
    Shortcut { sequences: Keymap.create; onActivated: win.home = true }
    Shortcut { sequences: Keymap.open; onActivated: win.chooseOpen() }
    Shortcut { sequences: Keymap.save; enabled: win.can; onActivated: win.save() }
    Shortcut { sequences: Keymap.saveCopy; enabled: win.can; onActivated: win.saveCopy() }
    Shortcut { sequences: Keymap.exportAs; enabled: win.can; onActivated: { win.page = "export"; win.showPanel = true } }
    Shortcut { sequences: Keymap.undo; enabled: win.can; onActivated: win.run("edit.undo") }
    Shortcut { sequences: Keymap.redo; enabled: win.can; onActivated: win.run("edit.redo") }
    Shortcut { sequences: Keymap.cut; enabled: win.free; onActivated: win.run("edit.cut") }
    Shortcut { sequences: Keymap.copy; enabled: win.free; onActivated: win.run("edit.copy") }
    Shortcut { sequences: Keymap.paste; enabled: win.free; onActivated: win.pasteHere() }
    Shortcut { sequences: Keymap.selectAll; enabled: win.free; onActivated: win.run("edit.selectAll") }
    Shortcut { sequences: [...Keymap.remove, "Backspace"]; enabled: win.free; onActivated: win.remove() }
    Shortcut { sequences: Keymap.find; enabled: win.can; onActivated: win.search() }
    Shortcut { sequences: Keymap.link; enabled: win.can; onActivated: win.find() }
    Shortcut { sequence: "Ctrl+,"; enabled: win.can; onActivated: win.settings() }
    Shortcut { sequences: Keymap.details; enabled: win.can; onActivated: win.showPanel = !win.showPanel }
    Shortcut { sequences: Keymap.sidebar; enabled: win.can; onActivated: win.showLibrary = !win.showLibrary }
    Shortcut { sequences: Keymap.fullScreen; enabled: win.free || win.full; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    function pasteHere() {
        const c = office.clipboard(), files = Array.from(c.files || []);
        if (files.length) run("edit.pasteMedia", { paths: files }); else run("edit.paste");
    }
    Instantiator {
        model: win.bound
        delegate: Shortcut { required property var modelData; sequence: modelData.keys; enabled: win.free; onActivated: win.begin(modelData.id) }
    }
    // the keys of the tools, where the engine has no command of the same key
    Instantiator {
        model: timeline.tools.filter(t => t.key.length && !win.bound.some(b => b.keys === t.key))
        delegate: Shortcut { required property var modelData; sequence: modelData.key; enabled: win.free; onActivated: win.tool = modelData.name }
    }
    AppKeys { anchors.fill: parent }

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
            readonly property real low: win.full || !win.showTimeline ? 0 : Math.round(Math.max(Theme.px(170), Math.min(height - Theme.px(220), height * win.share)))
            readonly property real high: height - low - (low ? Theme.s2 : 0)

            // what can be brought in: its pages, then the panel
            Column {
                id: pagesLeft
                visible: !win.full
                width: Theme.px(46)
                spacing: Theme.px(2)
                Repeater {
                    model: [["media", "film-strip", "media (Ctrl+B)"], ["files", "folder", "file browser"], ["effects", "magic-wand", "effects and transitions"], ["titles", "text-t", "titles and shapes"], ["words", "chat-circle-text", "transcript and captions"], ["script", "article", "script and takes"], ["voice", "microphone", "voiceover and text to speech"]]
                    delegate: RailButton { required property var modelData; icon: modelData[1]; tip: modelData[2]; on: win.library === modelData[0] && win.libraryShown; onClicked: win.showLibraryPage(modelData[0]) }
                }
            }
            Loader {
                id: lib
                active: win.libraryShown
                visible: active
                x: pagesLeft.width; width: win.wide; height: work.high
                sourceComponent: ({ media: mediaPage, files: filesPage, effects: effectsPage, titles: titlesPage, words: wordsPage, script: scriptPage, voice: voicePage })[win.library] || mediaPage
            }
            Component { id: mediaPage; MediaPage { app: win } }
            Component { id: scriptPage; ScriptPage { app: win } }
            Component { id: filesPage; FilesPage { app: win } }
            Component { id: effectsPage; EffectsPage { app: win } }
            Component { id: titlesPage; TitlesPage { app: win } }
            Component { id: wordsPage; WordsPage { app: win } }
            Component { id: voicePage; VoicePage { app: win } }

            Monitors {
                id: monitors
                app: win
                x: win.full ? 0 : lib.active ? lib.x + lib.width + Theme.s2 : pagesLeft.width
                width: (win.full ? parent.width : side.active ? side.x - Theme.s2 : pagesRight.x - Theme.s2) - x
                height: work.high
            }

            Loader {
                id: side
                active: win.panelShown
                visible: active
                width: Theme.px(324); height: work.high
                anchors.right: pagesRight.left; anchors.rightMargin: Theme.px(2)
                sourceComponent: ({ clip: clipPage, color: colorPage, sound: soundPage, mixer: mixerPage, markers: markersPage, history: historyPage, sequence: sequencePage, "export": exportPage })[win.page] || clipPage
            }
            Component { id: clipPage; ClipPage { app: win } }
            Component { id: colorPage; ColorPage { app: win } }
            Component { id: soundPage; SoundPage { app: win } }
            Component { id: mixerPage; MixerPage { app: win } }
            Component { id: markersPage; MarkersPage { app: win } }
            Component { id: historyPage; HistoryPage { app: win } }
            Component { id: sequencePage; SequencePage { app: win } }
            Component { id: exportPage; ExportPage { app: win } }
            Column {
                id: pagesRight
                visible: !win.full
                width: Theme.px(46)
                anchors.right: parent.right; anchors.rightMargin: -Theme.s2
                spacing: Theme.px(2)
                Repeater {
                    model: [["clip", "sliders-horizontal", "clip settings (Ctrl+I)"], ["color", "palette", "color"], ["sound", "waveform", "audio"], ["mixer", "faders", "mixer"], ["markers", "bookmark-simple", "markers"], ["history", "clock-counter-clockwise", "history and notes"], ["sequence", "frame-corners", "sequence settings"], ["export", "export", "export (Ctrl+E)"]]
                    delegate: RailButton { required property var modelData; atRight: true; icon: modelData[1]; tip: modelData[2]; on: win.page === modelData[0] && win.panelShown; onClicked: win.showPage(modelData[0]) }
                }
            }

            // how wide the panel at the left is
            MouseArea {
                visible: lib.active
                x: lib.x + lib.width; width: Theme.s2; height: work.high
                hoverEnabled: true; preventStealing: true; cursorShape: Qt.SplitHCursor
                onPositionChanged: (m) => { if (pressed) win.wide = Math.round(Math.max(Theme.px(260), Math.min(work.width * 0.55, mapToItem(work, m.x, 0).x - lib.x))) }
                onReleased: Store.setValue("film/wide", win.wide / Theme.px(1))
                onDoubleClicked: { win.wide = Theme.px(304); Store.setValue("film/wide", 304) }
                Rectangle { anchors.centerIn: parent; width: Theme.px(3); height: Theme.px(48); radius: width / 2; color: parent.pressed ? Theme.primary : parent.containsMouse ? Theme.textFaint : "transparent" }
            }
            // the line between: how high the timeline is
            MouseArea {
                y: work.high; width: parent.width; height: Theme.s2
                visible: work.low > 0
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SplitVCursor
                onPositionChanged: (m) => { if (pressed) win.share = Math.max(0.15, Math.min(0.8, 1 - mapToItem(work, 0, m.y).y / work.height)) }
                onDoubleClicked: win.share = 0.42
                Rectangle { anchors.centerIn: parent; width: Theme.px(48); height: Theme.px(3); radius: height / 2; color: parent.pressed ? Theme.primary : parent.containsMouse ? Theme.textFaint : "transparent" }
            }
            Timeline { id: timeline; app: win; visible: work.low > 0; x: Theme.px(7); y: work.height - work.low; width: parent.width - x; height: work.low }
        }

        Rectangle {
            visible: win.starting
            anchors.fill: parent
            anchors.topMargin: bar.y + bar.height + Theme.s3
            color: "transparent"
            Loader { id: start; anchors.fill: parent; active: win.starting && !win.opening.length; sourceComponent: Start { app: win } }
            Txt { visible: win.opening.length > 0; anchors.centerIn: parent; text: "Opening " + win.opening + "…"; textFormat: Text.PlainText; font.weight: Theme.wStrong }
        }
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            function paths(d) { return Array.from(d.urls).map(u => decodeURIComponent(u.toString().replace(/^file:\/\//, ""))) }
            onDropped: (d) => {
                const l = paths(d);
                if (!l.length) return;
                if (win.starting || l.length === 1 && /\.fcproj$/i.test(l[0])) { win.openPath(l[0]); return }
                const p = timeline.mapFromItem(root, d.x, d.y);
                win.bringIn(l, null, timeline.visible && timeline.contains(p) ? (items) => timeline.take({ kind: "item", ids: items }, p) : null);
            }
        }

        // what is being dragged
        Plate {
            visible: win.carry !== null
            x: win.carryAt.x + Theme.px(12); y: win.carryAt.y + Theme.px(8)
            z: 50
            width: tag.width + Theme.s4; height: Theme.controlSm
            Row {
                id: tag
                anchors.centerIn: parent
                spacing: Theme.px(6)
                Icon { anchors.verticalCenter: parent.verticalCenter; name: win.carry ? win.carry.icon || "film-strip" : ""; size: Theme.px(14); color: Theme.primary }
                Txt { anchors.verticalCenter: parent.verticalCenter; text: win.carry ? win.carry.name || "" : ""; textFormat: Text.PlainText; width: Math.min(implicitWidth, Theme.px(220)); elide: Text.ElideMiddle; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            }
        }
    }
    // a frame of each project for the home screen, taken once it is open or saved
    function posterOf(p) { return Os.cacheDir("shade-film") + "/" + Qt.md5(p) + ".png" }
    Loader {
        id: poster
        property string of
        function take(p) { of = p; active = false; active = hasSeq && seq.end > 0 }
        active: false
        x: -width - 10; width: 640; height: 360
        sourceComponent: Shot {
            office: win.engine
            key: "poster"
            Component.onCompleted: arg = { draw: "frame", t: Math.round(win.now > 0 && win.now < win.seq.end ? win.now : win.seq.end * 0.12), h: 400 }
            onReadyChanged: if (ready) { keep(win.posterOf(poster.of)); Qt.callLater(() => poster.active = false) }
        }
    }
    readonly property alias slowly: slow.done
    Timer { id: slow; property bool done: false; interval: 400; onTriggered: done = true }
    Toast { id: toast; x: monitors.x + (monitors.width - width) / 2; y: win.starting ? win.height - height - Theme.px(48) : work.y + monitors.height - height - Theme.px(56) }
    MenuCard { id: menu; width: Theme.px(284); onGone: win.back(true) }
    AskCard { id: card; onClosed: win.back(true) }
    NameCard { id: nameCard; onClosed: win.back(true) }
    ColorCard { id: colorCard; onClosed: win.back(true) }
    FormCard { id: form; app: win; onClosed: win.back(true) }
    Search { id: searcher; app: win; onClosed: win.back(true) }
    Finder { id: finder; app: win; onClosed: win.back(true) }
    Project { id: whole; app: win; onClosed: win.back(true) }
    Settings { id: prefs; app: win; onClosed: win.back(true) }
}
