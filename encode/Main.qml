import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeEncode
import "recipe.js" as R

// shade encode: presets at the left, the queue in the middle with a look at the source under it, the
// settings of the chosen output at the right. HandBrakeCLI encodes; ffmpeg writes what it doesn't.
// recipe.js knows the formats and makes the commands; here is the queue and what the parts share.
Window {
    id: win
    width: Store.number("encode/width", 1500)
    height: Store.number("encode/height", 940)
    minimumWidth: 960
    minimumHeight: 600
    visible: true
    color: Theme.windowTint
    title: (busy ? Math.round(whole * 100) + "% — " : "") + "Encoder"

    // ── the programs
    property string hb: handBrakeAt.length ? handBrakeAt : Os.has("HandBrakeCLI") ? "HandBrakeCLI" : ""
    readonly property bool ff: Os.has("ffmpeg")
    property var cards: []                  // the graphics cards' encoders this HandBrake can use
    readonly property string files: Os.dataDir("shade-encode")
    readonly property string cache: Os.cacheDir("shade-encode")
    readonly property string fromFilm: cache + "/from-film/"        // what shade-film leaves here; ours to delete
    function install() {
        say("installing HandBrake…");
        Os.run(["pkexec", "pacman", "-S", "--needed", "--noconfirm", "handbrake-cli"], (code, out, err) => {
            if (Os.has("HandBrakeCLI")) { hb = "HandBrakeCLI"; readPresets(); say("HandBrake installed", "done") }
            else say("HandBrake wasn't installed" + (code === 126 || code === 127 ? "" : ": " + String(err).trim().split("\n").pop()), "warn");
        }, "", 0);
    }

    // ── presets: HandBrake's, what ffmpeg makes, one's own
    property var stock: []                  // { name, group, note }
    property var mine: Os.readJson(files + "/presets.json") || []
    property var stars: Os.readJson(files + "/favorites.json") || Store.list("encode/stars")      // in a file: shade-film shows them too
    property string usual: Store.value("encode/preset", "Fast 1080p30")
    property var read_: ({})                // HandBrake's, once they were asked for
    readonly property var presets: R.presetList(mine, stock)
    function readPresets() {
        if (!hb.length) return;
        Os.run([hb, "--help"], (code, out, err) => {
            win.cards = R.cardsIn(out + err);
            Os.run([hb, "--preset-list"], (code, out, err) => win.stock = R.presetsIn(out + "\n" + err, win.cards));
        });
    }
    // then(settings) for a preset by name, or none() when there is no such preset
    function preset(name, then, none) {
        const m = Array.from(mine).find(x => x.name === name), x = R.presetList([], []).find(x => x.name === name);
        if (m) { then(R.clone(m.p)); return }
        if (x) { then({ xFf: Object.assign({ kind: x.kind }, R.outside[x.kind].d) }); return }
        if (read_[name]) { then(R.clone(read_[name])); return }
        if (!hb.length) { say("HandBrake isn't installed", "warn"); return }
        Os.run([hb, "-Z", name, "--preset-export", name], (code, out) => {
            const p = R.presetIn(out);
            if (!p) { win.say("Could not read the preset “" + name + "”", "warn"); if (none) none(); return }
            win.read_[name] = p;
            then(R.clone(p));
        });
    }
    function keepMine(l) { mine = l; if (!Os.writeJson(files + "/presets.json", l)) say("Could not save the presets", "warn") }
    function saveAs() {
        if (!out) return;
        const p = R.clone(out.p);
        ask("Save preset", out.preset, (n) => { win.keepMine(Array.from(win.mine).filter(m => m.name !== n).concat([{ name: n, p: p }])); win.edit((o) => { o.preset = n; o.changed = false }); win.say("preset saved", "done") });
    }
    function star(name) { const l = Array.from(stars), i = l.indexOf(name); if (i < 0) l.push(name); else l.splice(i, 1); stars = l; Os.writeJson(files + "/favorites.json", l) }
    function importPresets() {
        choose("open", ["--title", "import presets", "--accept", "import", "--filters", JSON.stringify([{ name: "HandBrake presets", globs: ["*.json"] }])], (l) => {
            const v = Os.readJson(l[0]), got = [], walk = (a) => { for (const p of Array.from(a || [])) if (p.Folder) walk(p.ChildrenArray); else if (p.PresetName && (p.VideoEncoder || p.xFf)) got.push({ name: p.PresetName, p: p }) };
            walk(v && v.PresetList);
            if (!got.length) { win.say("there are no presets in this file", "warn"); return }
            win.keepMine(Array.from(win.mine).filter(m => !got.some(g => g.name === m.name)).concat(got));
            win.say(got.length + (got.length === 1 ? " preset imported" : " presets imported"), "done");
        });
    }
    function exportPreset(name) {
        preset(name, (p) => win.choose("save", ["--title", "export preset", "--accept", "save", "--name", name.replace(/\//g, "-") + ".json"], (l) => {
            Os.writeJson(l[0], { PresetList: [Object.assign(p, { PresetName: name })], VersionMajor: 78, VersionMinor: 0, VersionMicro: 0 }) ? win.say("preset exported", "done") : win.say("Could not write " + win.nameOf(l[0]), "warn");
        }));
    }

    // ── the queue. jobs: [{ id, src, outs: [{ id, preset, changed, p, audio, subs, range, name, folder, state, why, file, size, guess }] }]
    // state: waiting, held (not to be encoded yet), encoding, done, failed, stopped
    property var jobs: []
    property var live: ({})                 // of those being encoded: { done 0–1, left, rate, step }
    property int last: 0
    property int chosenJob: 0
    property int chosenOut: 0
    readonly property var job: jobs.find(j => j.id === chosenJob) || null
    readonly property var out: job ? job.outs.find(o => o.id === chosenOut) || job.outs[0] || null : null
    readonly property bool locked: out !== null && out.state === "encoding"
    readonly property var all: { const l = []; for (const j of jobs) for (const o of j.outs) l.push(o); return l }
    readonly property int waiting: all.filter(o => o.state === "waiting").length
    readonly property bool busy: runs.length > 0
    readonly property real whole: { const l = all.filter(o => o.state === "encoding" || o.state === "waiting" || (o.state === "done" && o.round === round)); return l.length ? l.reduce((s, o) => s + (o.state === "done" ? 1 : live[o.id] ? live[o.id].done : 0), 0) / l.length : 0 }
    property int round: 0
    function touch() { jobs = jobs.slice(); saver.restart() }
    Timer { id: saver; interval: 600; onTriggered: win.keep() }
    function keep() { saver.stop(); Os.writeJson(files + "/queue.json", { last: last, jobs: jobs }) }
    function outOf(id) { for (const j of jobs) for (const o of j.outs) if (o.id === id) return { job: j, out: o }; return null }
    // every change to the chosen output: f(output)
    function edit(f) {
        if (!out || locked) return;
        const id = out.id;
        jobs = jobs.map(j => j.outs.some(o => o.id === id) ? Object.assign({}, j, { outs: j.outs.map(o => { if (o.id !== id) return o; const n = R.clone(o); f(n, j); n.guess = 0; if (/done|failed|stopped/.test(n.state)) n.state = "waiting"; return n }) }) : j);
        saver.restart();
    }
    function put(fields) { edit((o) => { Object.assign(o.p, fields); o.changed = true; o.p = R.fit(o.p) }) }
    function mark(id, fields) { jobs = jobs.map(j => j.outs.some(o => o.id === id) ? Object.assign({}, j, { outs: j.outs.map(o => o.id === id ? Object.assign({}, o, fields) : o) }) : j); saver.restart() }

    function made(src, name, p) { return { id: ++last, preset: name, changed: false, p: p, audio: R.tracks(src, p), subs: R.captions(src, p), range: ({}), name: "", folder: "", state: "waiting", why: "", file: "", size: 0, guess: 0 } }
    property var scans: []                  // paths still to be looked at
    property string scanning: ""
    readonly property var globs: ["*.mp4", "*.m4v", "*.mov", "*.mkv", "*.webm", "*.avi", "*.mts", "*.m2ts", "*.ts", "*.mxf", "*.mpg", "*.mpeg", "*.vob", "*.wmv", "*.flv", "*.ogv", "*.3gp", "*.dv", "*.iso", "*.y4m"]
    function add(paths, name, then, quiet) {
        const l = [];
        for (const p of paths) {
            const f = Os.expand(p);
            // a folder is a disc, or full of videos
            if (Os.isDir(f) && !Os.isDir(f + "/VIDEO_TS") && !Os.isDir(f + "/BDMV") && !/\/(VIDEO_TS|BDMV)$/.test(f)) { const inside = Os.list(f, globs); if (!inside.length) say("no videos in " + nameOf(f), "warn"); l.push(...inside) }
            else l.push(f);
        }
        scans = scans.concat(l.map(f => ({ path: f, preset: name || usual, then: then || null, quiet: quiet === true })));
        scanNext();
    }
    function scanNext() {
        if (scanning.length || !scans.length || !hb.length) return;
        const s = scans[0];
        scans = scans.slice(1);
        scanning = s.path;
        scanner.titles = null; scanner.what = s;
        const disc = Os.isDir(s.path) || /\.iso$/i.test(s.path);
        scanner.start(hb, ["--json", "--scan", "-t", "0", "--previews", "10:0", "-i", s.path], cache + "/scan.log");
        if (disc) say("reading the disc…");
    }
    Encoder {
        id: scanner
        property var titles: null
        property var what: null
        onTold: (n, v) => { if (n === "JSON Title Set") titles = v }
        onEnded: (code, stopped, why) => {
            const s = what, l = titles ? Array.from(titles.TitleList || []) : [];
            win.scanning = "";
            if (!l.length) win.say(win.nameOf(s.path) + " isn't a video HandBrake can read", "warn");
            else if (l.length === 1) win.came(s, l, s.then);
            else win.pickTitles(s, l, Number(titles.MainFeature || 0));
            win.scanNext();
        }
    }
    function pickTitles(s, l, main) {
        const longest = l.slice().sort((a, b) => R.source("", b, "").seconds - R.source("", a, "").seconds)[0], best = l.find(t => t.Index === main) || longest;
        card.ask("Which titles?", nameOf(s.path) + " has " + l.length + " titles. The main one is title " + best.Index + ", " + R.clock(R.source("", best, "").seconds) + ".",
            [{ text: "all " + l.length, run: () => win.came(s, l, s.then) }, { text: "main title", kind: "primary", run: () => win.came(s, [best], s.then) }]);
    }
    function came(s, titles, then) {
        preset(s.preset, (p) => {
            const base = nameOf(s.path).replace(/\.[^.]{1,5}$/, ""), l = [];
            for (const t of titles) {
                const src = R.source(s.path, t, base + (titles.length > 1 ? " - title " + t.Index : ""));
                l.push({ id: ++win.last, src: src, outs: [win.made(src, s.preset, R.clone(p))] });
            }
            win.jobs = win.jobs.concat(l);
            if (!s.quiet || !win.job) { win.chosenJob = l[0].id; win.chosenOut = l[0].outs[0].id }
            win.saver_();
            if (then) then(l);
            if (win.busy) win.next();
        }, () => { if (s.preset !== "Fast 1080p30") win.came(Object.assign({}, s, { preset: "Fast 1080p30" }), titles, then) });
    }
    // what the command line brings, of this start or of a later one (main.cpp): { files, preset, name,
    // folder, subtitles, start, once }. Without `start` it waits here to be looked at.
    function take(a) {
        const files = Array.from(a.files);
        if (!a.start && visible) { raise(); requestActivate() }
        if (!files.length) return;
        add(files, a.preset, (l) => {
            const ids = l.map(j => j.id), held = !a.start && busy;       // else the queue would begin it at once
            jobs = jobs.map(j => ids.indexOf(j.id) < 0 ? j : Object.assign({}, j, { once: a.once, src: a.name.length ? Object.assign({}, j.src, { name: a.name }) : j.src, outs: j.outs.map(o => Object.assign({}, o, { folder: a.folder, state: held ? "held" : "waiting", subs: a.subtitles.length ? o.subs.concat([{ file: a.subtitles, lang: "und", usual: false, name: "" }]) : o.subs })) }));
            saver.restart();
            if (a.start && !resting) start();
        }, a.start);
    }
    // a file shade-film rendered for here, and its captions, go when nothing needs them any more
    function dropMaster(j) {
        if (j.src.path.indexOf(fromFilm) !== 0 || j.src.path.indexOf("/../") >= 0 || jobs.some(x => x.id !== j.id && x.src.path === j.src.path)) return;
        Os.run(["rm", "-f", "--", j.src.path, j.src.path.replace(/\.[^.\/]*$/, "") + ".srt"]);
    }
    function saver_() { saver.restart() }
    // a preset for the chosen output, or as one more
    function use(name, more) {
        if (!job) { usual = name; Store.setValue("encode/preset", name); say("“" + name + "” is used for the next files"); return }
        const j = job.id, o = out ? out.id : 0;
        if (!more && locked) { say("this output is being encoded", "warn"); return }
        preset(name, (p) => {
            const at = win.jobs.find(x => x.id === j);
            if (!at) return;
            const n = win.made(at.src, name, p), was = at.outs.find(x => x.id === o);
            if (was && !more) { n.id = was.id; n.range = was.range; n.name = was.name; n.folder = was.folder; n.state = was.state === "held" ? "held" : "waiting" }
            else if (was) n.range = was.range;
            win.jobs = win.jobs.map(x => x.id !== j ? x : Object.assign({}, x, { outs: was && !more ? x.outs.map(y => y.id === o ? n : y) : x.outs.concat([n]) }));
            win.chosenOut = n.id;
            if (!more) { win.usual = name; Store.setValue("encode/preset", name) }
            win.saver_();
        });
    }
    function useForAll() {
        if (!out) return;
        const p = out.p, name = out.preset, changed = out.changed, me = out.id;
        jobs = jobs.map(j => Object.assign({}, j, { outs: j.outs.map(o => o.id === me || o.state === "encoding" || o.state === "done" ? o : Object.assign(made(j.src, name, R.clone(p)), { id: o.id, range: o.range, name: o.name, folder: o.folder, changed: changed, state: o.state === "held" ? "held" : "waiting" })) }));
        saver.restart();
        say("settings applied to the whole queue", "done");
    }
    function twice() { if (!out) return; const n = Object.assign(R.clone(out), { id: ++last, state: "waiting", why: "", file: "", size: 0 }), j = job.id; jobs = jobs.map(x => x.id === j ? Object.assign({}, x, { outs: x.outs.concat([n]) }) : x); chosenOut = n.id; saver.restart() }
    function remove(ids) {
        for (const r of runs) if (ids.indexOf(r.of) >= 0) { r.gone = true; r.stop() }
        const left = [];
        for (const j of jobs) {
            const o = j.outs.filter(o => ids.indexOf(o.id) < 0);
            if (o.length) left.push(o.length === j.outs.length ? j : Object.assign({}, j, { outs: o }));
            else if (ids.length) dropMaster(j);
        }
        jobs = left;
        if (!job && jobs.length) { chosenJob = jobs[0].id; chosenOut = jobs[0].outs[0].id }
        saver.restart();
    }
    function removeChosen() { if (!out) return; const id = out.id; if (locked) card.ask("Stop this encode?", "“" + nameOf(live[id] ? live[id].file : job.src.name) + "” isn't finished. What was encoded so far is deleted.", [{ text: "stop and remove", kind: "danger", run: () => win.remove([id]) }]); else remove([id]) }
    function clearDone() { remove(all.filter(o => o.state === "done").map(o => o.id)) }
    function again(id) { mark(id, { state: "waiting", why: "" }); if (busy) next() }
    function shift(id, by) { const i = jobs.findIndex(j => j.id === id), l = jobs.slice(), k = i + by; if (i < 0 || k < 0 || k >= l.length) return; const j = l.splice(i, 1)[0]; l.splice(k, 0, j); jobs = l; saver.restart() }

    // where an output goes
    property string folder: Store.value("encode/folder", "")        // "": beside the source
    onFolderChanged: Store.setValue("encode/folder", folder)
    function folderFor(j, o) { return o.folder || folder || (j.src.path.indexOf(fromFilm) === 0 ? Os.home + "/Videos" : dirOf(j.src.path)) }
    function nameFor(j, o) { return (o.name || j.src.name).replace(/\//g, "-") }
    // a name nothing has yet, neither on the disk nor among those being made
    function freeName(j, o) {
        const e = R.ext(o.p), many = R.isFf(o.p) && R.outside[o.p.xFf.kind].many, d = folderFor(j, o), n = nameFor(j, o), busy_ = runs.map(r => r.file);
        for (let i = 1; ; i++) { const f = d + "/" + n + (i > 1 ? " " + i : "") + (many ? "" : "." + e); if (!Os.exists(f) && busy_.indexOf(f) < 0) return f }
    }

    // ── encoding
    property var runs: []
    property int many: Store.number("encode/many", 1)
    onManyChanged: { Store.setValue("encode/many", many); if (busy) next() }
    property bool resting: false
    property string after: ""               // "", sleep, off: this once
    function start() {
        if (!hb.length) { say("HandBrake isn't installed", "warn"); return }
        if (resting) { pause(false); return }
        if (!waiting) { say("nothing is waiting to be encoded"); return }
        if (!busy) round++;
        going = true;
        next();
    }
    property bool going: false
    function pause(on) { resting = on; for (const r of runs) r.setPaused(on) }
    function stopAll() { going = false; resting = false; for (const r of runs) r.stop() }
    function next() {
        if (!going || resting) return;
        while (runs.length < many) {
            let j = null, o = null;
            for (const x of jobs) { o = x.outs.find(o => o.state === "waiting"); if (o) { j = x; break } }
            if (!o) break;
            launch(j, o);
        }
        if (!runs.length) { going = false; finished() }
    }
    function launch(j, o) {
        const ffm = R.isFf(o.p), seq = ffm && R.outside[o.p.xFf.kind].many === true, d = folderFor(j, o);
        if (!Os.exists(j.src.path)) { mark(o.id, { state: "failed", why: j.once ? "The rendered film was deleted after encoding. Export it again from Video Editor" : "The source file is gone" }); return }
        if (!Os.mkpath(d)) { mark(o.id, { state: "failed", why: "Can't write to " + short(d) }); return }
        const file = freeName(j, o), e = R.ext(o.p);
        // made under another name first: a file with its own name is a whole one
        const part = seq ? file : d + "/." + nameOf(file).replace(/\.[^.]*$/, "") + ".part-" + o.id + "." + e;
        if (seq) Os.mkpath(file);
        const r = run.createObject(win, { of: o.id, file: file, part: part, seconds: R.lengthOf(j.src, o), seq: seq, ffm: ffm });
        runs = runs.concat([r]);
        mark(o.id, { state: "encoding", why: "", round: round });
        tell(o.id, { done: 0, left: 0, rate: 0, step: "starting", file: file });
        const log = logFor(o.id);
        if (ffm) r.start("ffmpeg", R.ffmpeg(j.src, o, seq ? file + "/" + nameOf(file).replace(/%/g, "%%") + "_%05d." + e : part), log);
        else {
            const pf = cache + "/preset-" + o.id + ".json";
            Os.writeJson(pf, R.forHandBrake(j.src, o));
            r.start(hb, R.handBrake(j.src, o, part, pf), log);
        }
    }
    function logFor(id) { return files + "/logs/" + id + ".log" }
    function tell(id, what) { const l = Object.assign({}, live); if (what) l[id] = Object.assign({}, l[id], what); else delete l[id]; live = l }
    Component {
        id: run
        Encoder {
            property int of: 0
            property string file
            property string part
            property real seconds: 0
            property bool seq: false
            property bool ffm: false
            property bool gone: false
            property real began: Date.now()
            onTold: (n, v) => {
                if (n === "ffmpeg") {
                    const at = Number(v.out_time_us || 0) / 1e6, k = seconds > 0 ? Math.max(0, Math.min(1, at / seconds)) : 0, spent = (Date.now() - began) / 1000;
                    win.tell(of, { done: k, rate: Number(v.fps) || 0, left: k > 0.01 ? spent * (1 - k) / k : 0, step: "encoding" });
                } else if (n === "Progress") {
                    const w = v.Working;
                    if (v.State === "WORKING" && w) { const c = Math.max(1, w.PassCount || 1), i = Math.max(1, w.Pass || 1); win.tell(of, { done: Math.max(0, Math.min(1, (i - 1 + w.Progress) / c)), rate: w.Rate || 0, left: Math.max(0, w.ETASeconds || 0), step: c > 1 ? "pass " + i + " of " + c : "encoding" }) }
                    else if (v.State === "MUXING") win.tell(of, { done: 1, left: 0, step: "finishing" });
                    else if (v.State === "SCANNING") win.tell(of, { step: "reading" });
                }
            }
            onEnded: (code, stopped, why) => win.over(this, code, stopped, why)
        }
    }
    function over(r, code, stopped, why) {
        const bad = stopped || r.gone || code !== 0, id = r.of;
        const done = (ok, note) => {
            runs = runs.filter(x => x !== r);
            const size = ok && !r.seq ? Os.info(r.file).size || 0 : 0;
            if (!r.gone) mark(id, ok ? { state: "done", file: r.file, size: size, why: "" } : { state: stopped ? "stopped" : "failed", why: stopped ? "" : note || "The encoder stopped without saying why; see the log" });
            tell(id, null);
            const at = outOf(id);
            if (ok && at && at.job.once && at.job.outs.every(o => o.state === "done")) dropMaster(at.job);
            r.destroy();
            Os.run(["rm", "-f", "--", cache + "/preset-" + id + ".json"]);
            if (stopped && !going) { if (!runs.length) say("encoding stopped") } else next();
        };
        // only what this run made itself is taken away again
        if (bad) { if (r.seq) { Os.run(["rm", "-rf", "--", r.file]); done(false, why) } else Os.run(["rm", "-f", "--", r.part], () => done(false, why)) }
        else if (r.seq) done(true);
        else Os.run(["mv", "-n", "--", r.part, r.file], (c, o, e) => { const ok = c === 0 && !Os.exists(r.part); done(ok, ok ? "" : "Couldn't name the finished file: " + String(e).trim()) });
    }
    function finished() {
        const l = all.filter(o => o.round === round), bad = l.filter(o => o.state === "failed").length, ok = l.filter(o => o.state === "done").length;
        if (!l.length) return;
        const t = ok + (ok === 1 ? " file encoded" : " files encoded") + (bad ? ", " + bad + " failed" : "");
        say(t, bad ? "warn" : "done");
        if (!active) Os.run(["notify-send", "-a", "Encoder", "Encoding finished", t]);
        keep();
        if (after.length) { goodbye.left = 60; goodbye.start() }
    }
    Timer {
        id: goodbye
        property int left: 0
        interval: 1000; repeat: true
        onTriggered: { if (--left > 0) return; stop(); const w = win.after; win.after = ""; Os.run(["systemctl", w === "off" ? "poweroff" : "suspend"], (c, o, e) => { if (c !== 0) win.say("Could not do that: " + String(e).trim(), "warn") }) }
    }

    // a few seconds of it, to look at and to know the size from
    property bool sampling: sampler.running
    property real at: 0                     // where the preview stands, in seconds of the source
    function sample() {
        if (!out || !job || sampler.running) return;
        const j = job, o = out, len = R.lengthOf(j.src, o), secs = Math.min(10, len || 10), from = Math.max(0, Math.min(at, (j.src.seconds || 0) - secs));
        const f = cache + "/sample-" + o.id + "." + R.ext(o.p), pf = cache + "/sample.json";
        const s = R.clone(o); if (s.p.xTarget > 0) { s.p.VideoAvgBitrate = R.kbpsFor(j.src, o); s.p.VideoQualityType = 1; s.p.xTarget = 0 }
        sampler.of = o.id; sampler.file = f; sampler.secs = secs; sampler.len = len; sampler.at = 0;
        if (R.isFf(o.p)) { if (R.outside[o.p.xFf.kind].many) { say("image sequences have no sample"); return } s.range = { from: from, to: from + secs }; sampler.start("ffmpeg", R.ffmpeg(j.src, s, f), cache + "/sample.log") }
        else { Os.writeJson(pf, R.forHandBrake(j.src, s)); sampler.start(hb, R.handBrake(j.src, s, f, pf, { from: +from.toFixed(3), seconds: +secs.toFixed(3) }), cache + "/sample.log") }
    }
    Encoder {
        id: sampler
        property int of: 0
        property string file
        property real secs: 10
        property real len: 0
        property real at: 0
        onTold: (n, v) => { if (n === "Progress" && v.State === "WORKING") at = (Math.max(1, v.Working.Pass) - 1 + v.Working.Progress) / Math.max(1, v.Working.PassCount); else if (n === "ffmpeg") at = Math.min(1, Number(v.out_time_us || 0) / 1e6 / secs) }
        onEnded: (code, stopped, why) => {
            if (stopped) return;
            if (code !== 0 || !Os.exists(file)) { win.say("the sample failed: " + (why.split("\n").pop() || "see the log"), "warn"); return }
            win.mark(of, { guess: Math.round((Os.info(file).size || 0) * len / secs) });
            Os.detach(Os.has("shade-video") ? ["shade-video", file] : ["xdg-open", file]);
        }
    }
    readonly property real sampleAt: sampler.at
    function stopSample() { sampler.stop() }

    // ── folders that are watched: what is put in them is encoded
    property var watched: Store.value("encode/watched", []) || []       // { path, preset, on }
    property var known: ({})                // file → its size when last seen, -1 once it was taken
    function watch(l) { watched = l; Store.setValue("encode/watched", l); look(true) }
    function look(first) {
        for (const w of Array.from(watched)) {
            if (!w.on) continue;
            const key = w.path + "\n", fresh = known[key] !== true;
            if (fresh) known[key] = true;
            for (const f of Os.list(w.path, globs)) {
                const had = known[f];
                if (fresh) { if (had === undefined) known[f] = -1; continue }      // what lay there before is left alone
                if (had === -1) continue;
                const size = Os.info(f).size || 0;
                if (had === size && size > 0) { known[f] = -1; add([f], w.preset, () => win.start()) }    // no longer growing
                else known[f] = size;
            }
        }
    }
    Timer { interval: 5000; repeat: true; running: Array.from(win.watched).some(w => w.on); triggeredOnStart: true; onTriggered: win.look() }

    // ── what the parts share
    function nameOf(p) { return String(p).replace(/\/+$/, "").replace(/^.*\//, "") }
    function dirOf(p) { return String(p).replace(/\/+$/, "").replace(/\/[^\/]*$/, "") || "/" }
    function short(p) { return p.indexOf(Os.home) === 0 ? "~" + p.slice(Os.home.length) : p }
    function say(t, kind) { toast.show(Theme.cap(t), kind) }
    function menuAt(item, x, y, l) { menu.show(item, x, y, l) }
    function ask(title, text, then) { naming.title = title; naming.then = then; naming.open(); name.text = text; name.input.forceActiveFocus(); name.input.selectAll() }
    function choose(mode, args, then) {
        Os.run(["shade-files", "--choose", mode].concat(args, [Store.value("encode/from", Os.home + "/Videos")]), (code, out) => {
            if (code === -1) { say("needs shade-files to choose a file", "warn"); return }
            let r = {};
            try { r = JSON.parse(out) } catch (e) { return }
            if (r.paths && r.paths.length) { Store.setValue("encode/from", win.dirOf(r.paths[0])); then(Array.from(r.paths)) }
        }, "", 0);
    }
    function chooseFiles() { choose("open", ["--multiple", "--title", "add videos", "--accept", "add", "--filters", JSON.stringify([{ name: "Videos", globs: globs }])], (l) => win.add(l)) }
    function chooseFolder(title, then) { choose("folder", ["--title", title], (l) => then(l[0])) }

    property string page: Store.value("encode/page", "format")
    onPageChanged: Store.setValue("encode/page", page)
    property bool showSettings: Store.flag("encode/settings", true)
    onShowSettingsChanged: Store.setValue("encode/settings", showSettings)
    property bool showPresets: Store.flag("encode/presets", true)
    onShowPresetsChanged: Store.setValue("encode/presets", showPresets)
    onWidthChanged: if (visibility === Window.Windowed) Store.setValue("encode/width", width)
    onHeightChanged: if (visibility === Window.Windowed) Store.setValue("encode/height", height)

    Component.onCompleted: {
        const q = Os.readJson(files + "/queue.json");
        if (q && q.jobs) {
            last = q.last || 0;
            // what was being encoded when the app went starts over
            jobs = Array.from(q.jobs).map(j => Object.assign(R.clone(j), { outs: R.clone(j).outs.map(o => o.state === "encoding" ? Object.assign(o, { state: "waiting" }) : o) }));
            if (jobs.length) { chosenJob = jobs[0].id; chosenOut = jobs[0].outs[0].id }
        }
        readPresets();
    }
    property bool leaving: false
    onClosing: (e) => {
        if (!busy || leaving) { keep(); return }
        e.accepted = false;
        card.ask("Quit while encoding?", "What isn't finished starts over the next time.", [{ text: "quit", kind: "danger", run: () => { win.leaving = true; win.close() } }]);
    }

    Shortcut { sequences: Keymap.open; onActivated: win.chooseFiles() }
    Shortcut { sequences: Keymap.save; enabled: win.out !== null; onActivated: win.saveAs() }
    Shortcut { sequences: Keymap.find; onActivated: { win.showPresets = true; left.search() } }
    Shortcut { sequences: Keymap.details; onActivated: win.showSettings = !win.showSettings }
    Shortcut { sequences: Keymap.sidebar; onActivated: win.showPresets = !win.showPresets }
    Shortcut { sequences: Keymap.remove; enabled: keys.activeFocus; onActivated: win.removeChosen() }
    Shortcut { sequences: Keymap.again; enabled: keys.activeFocus && win.out !== null; onActivated: win.twice() }
    Shortcut { sequence: "Ctrl+Return"; onActivated: win.busy && !win.resting ? win.pause(true) : win.start() }
    Shortcut { sequences: Keymap.back; onActivated: { if (goodbye.running) { goodbye.stop(); win.after = "" } keys.forceActiveFocus() } }
    Item { id: keys; focus: true; Keys.onUpPressed: win.step(-1); Keys.onDownPressed: win.step(1) }
    function step(by) { const l = all, i = l.findIndex(o => out && o.id === out.id) + by; if (i >= 0 && i < l.length) pick(l[i].id) }
    function pick(id) { const f = outOf(id); if (!f) return; chosenJob = f.job.id; chosenOut = id; keys.forceActiveFocus() }
    AppKeys { anchors.fill: parent }

    Item {
        anchors.fill: parent
        anchors.margins: Theme.s3
        Bar { id: bar; app: win; width: parent.width; height: Theme.px(32); leaving: goodbye.running ? goodbye.left : 0; onStay: { goodbye.stop(); win.after = "" } }
        Item {
            id: work
            anchors.top: bar.bottom; anchors.topMargin: Theme.s3; anchors.bottom: parent.bottom
            width: parent.width
            Presets { id: left; app: win; visible: win.showPresets; width: visible ? Theme.px(270) : 0; height: parent.height }
            Settings { id: right; app: win; visible: win.showSettings; anchors.right: parent.right; width: visible ? Theme.px(390) : 0; height: parent.height }
            Item {
                id: middle
                x: left.visible ? left.width + Theme.s3 : 0
                width: (right.visible ? right.x - Theme.s3 : parent.width) - x
                height: parent.height
                Queue { app: win; width: parent.width; height: parent.height - (look_.visible ? look_.height + Theme.s3 : 0) }
                Preview { id: look_; app: win; visible: win.job !== null; anchors.bottom: parent.bottom; width: parent.width; height: Math.round(Math.min(parent.height * 0.46, width * 0.5625 + Theme.px(44))) }
            }
        }
    }
    DropArea { anchors.fill: parent; onDropped: (d) => { if (d.hasUrls) win.add(d.urls.map(u => String(u))) } onEntered: (d) => { d.accepted = d.hasUrls }
        Rectangle { visible: parent.containsDrag; anchors.fill: parent; anchors.margins: Theme.px(4); radius: Theme.rounding; color: Theme.soft(Theme.primary, 0.08); border.width: Theme.selOutline; border.color: Theme.primary } }

    Toast { id: toast }
    MenuCard { id: menu; parent: win.contentItem }
    AskCard { id: card; parent: win.contentItem }
    Popup {
        id: naming
        property string title
        property var then: null
        function done() { const t = name.text.trim(); if (!t.length) return; close(); then(t) }
        parent: win.contentItem
        x: Math.round((parent.width - width) / 2); y: Math.round(parent.height / 3)
        width: Theme.px(360); padding: Theme.s3
        background: Frost { follow: naming; deep: true }
        contentItem: Column {
            spacing: Theme.s3
            Txt { text: naming.title; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            Field { id: name; width: parent.width; onAccepted: naming.done(); onEscaped: naming.close() }
            Button { anchors.right: parent.right; kind: "primary"; text: "save"; onClicked: naming.done() }
        }
    }
}
