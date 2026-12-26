import QtQuick
import Shade

// What is said in the video, on this machine (Settings → Local AI → Video):
//   subtitles from the audio: whisper writes an .srt (kept in ~/.cache/shade-video/subs, the
//     video's folder stays as it was), each line in its speaker's colour, loaded as a track as soon
//     as it's done, found again next time;
//   translated: a subtitle file you loaded (the one showing, else the first) or the one made here,
//     by the text model a few dozen lines at a time, into another track (colours kept);
//   a moment: the transcript in half-minute pieces, embedded once; a question finds the closest.
QtObject {
    id: sp
    required property var player
    required property var app

    readonly property string path: player.path || ""
    readonly property string key: path.length ? Qt.md5(path) : ""
    readonly property string dir: Os.cacheDir("shade-video") + "/subs"
    readonly property string srt: key.length ? dir + "/" + key + ".srt" : ""
    readonly property bool canSubs: Ai.can["video.subs"] && !app.isUrl(path)
    readonly property bool canTranslate: Ai.can["video.translate"]
    readonly property bool canFind: Ai.can["video.moments"]

    // what a translation starts from: a loaded subtitle file, the one showing first, else the transcript
    readonly property var fileTracks: (player.tracks || []).filter(t => t.type === "sub" && t.external
                                          && /\.(srt|vtt|ass|ssa)$/i.test(t["external-filename"] || "")
                                          && (t["external-filename"] || "").indexOf(dir + "/") !== 0)
    readonly property string sourceFile: { const t = fileTracks.find(x => x.selected) || fileTracks[0]; return t ? t["external-filename"] : "" }
    readonly property bool canTranslateNow: canTranslate && (sourceFile.length > 0 || has)
    // into which language (Store: video/translateTo)
    property string lang: Store.value("video/translateTo", "English")
    onLangChanged: Store.setValue("video/translateTo", lang)
    // the languages offered, each with the country its flag stands for
    readonly property var languages: [
                                      { name: "English", cc: "GB" },
                                      { name: "Croatian", cc: "HR" },
                                      { name: "Serbian", cc: "RS" },
                                      { name: "Bosnian", cc: "BA" },
                                      { name: "Slovenian", cc: "SI" },
                                      { name: "German", cc: "DE" },
                                      { name: "French", cc: "FR" },
                                      { name: "Spanish", cc: "ES" },
                                      { name: "Italian", cc: "IT" },
                                      { name: "Portuguese", cc: "PT" },
                                      { name: "Dutch", cc: "NL" },
                                      { name: "Polish", cc: "PL" },
                                      { name: "Czech", cc: "CZ" },
                                      { name: "Slovak", cc: "SK" },
                                      { name: "Hungarian", cc: "HU" },
                                      { name: "Romanian", cc: "RO" },
                                      { name: "Bulgarian", cc: "BG" },
                                      { name: "Greek", cc: "GR" },
                                      { name: "Turkish", cc: "TR" },
                                      { name: "Russian", cc: "RU" },
                                      { name: "Ukrainian", cc: "UA" },
                                      { name: "Swedish", cc: "SE" },
                                      { name: "Norwegian", cc: "NO" },
                                      { name: "Danish", cc: "DK" },
                                      { name: "Finnish", cc: "FI" },
                                      { name: "Japanese", cc: "JP" },
                                      { name: "Korean", cc: "KR" },
                                      { name: "Chinese", cc: "CN" },
                                      { name: "Arabic", cc: "SA" },
                                      { name: "Hindi", cc: "IN" }]

    property bool has: false                 // a transcript is there
    property var work: null                  // {what: subs|translate|index, progress, status, error}
    property int job: 0
    property var lines: []                   // [{start, end, text, color}] parsed from srt
    readonly property int voices: { const c = {}; for (const l of lines) if (l.color) c[l.color] = 1; return Object.keys(c).length }
    property var moments: []                 // [{start, text, score}]
    property string lastQuery: ""
    property bool tracked: false             // the made ones were added for this file

    onKeyChanged: reset()
    Component.onCompleted: reset()
    function reset() {
        if (work && !work.error) { Ai.cancel(job) }
        work = null; moments = []; lines = []; lastQuery = "";
        tracked = false;
        // from the key itself: the srt binding may not have caught up when this runs
        const f = key.length ? dir + "/" + key + ".srt" : "";
        has = f.length > 0 && Os.exists(f);
        if (has) lines = parse(Os.read(f));
    }
    // the ones made before come back as tracks (not chosen: the user picks)
    function addTracks() {
        const loaded = (player.tracks || []).filter(t => t.type === "sub" && t.external).map(t => t["external-filename"]);
        for (const f of Os.list(dir, [key + "*.srt"]))
            if (loaded.indexOf(f) < 0) player.command(["sub-add", f, "auto", f.indexOf(key + ".srt") >= 0 ? "From the audio" : (langOf(f) || { name: "translated" }).name]);
    }

    // a subtitle file made here (from the audio or translated): its track taken off, the file trashed;
    // the transcript's own goes with what was found in it
    function isMine(file) { return String(file || "").indexOf(dir + "/") === 0 }
    // a translation made here: its language ({ name, cc }), from the file's name (key[.src].lang.srt)
    function langOf(file) {
        if (!isMine(file) || String(file).endsWith(key + ".srt")) return null;
        const l = String(file).split(".").slice(-2, -1)[0];
        return languages.find(x => x.name.toLowerCase() === l) || null;
    }
    function remove(track) {
        const f = track["external-filename"] || "";
        if (!isMine(f)) return;
        player.command(["sub-remove", String(track.id)]);
        Os.trash(f);                              // to the trash: it can come back
        if (f === srt) {
            Os.write(dir + "/" + key + ".vec.json", "");
            has = false; lines = []; moments = []; lastQuery = "";
        }
        app.toastShow("moved " + app.fileName(f) + " to the trash", "done");
    }

    // 01:02:03,456 (srt), 01:02:03.456 or 02:03.456 (vtt), 1:02:03.45 (ass)
    function stamp(s) {
        const m = /(?:(\d+):)?(\d+):(\d+)[,.](\d+)/.exec(s);
        return m ? +(m[1] || 0) * 3600 + +m[2] * 60 + +m[3] + +("0." + m[4]) : 0;
    }
    // [{start, end, text, color}]: text without its tags, color from the line's <font color> ("" if none)
    function parse(text) {
        text = String(text || "").replace(/\r/g, "");
        if (/^\s*\[Script Info\]/i.test(text) || /^Dialogue:/m.test(text)) return parseAss(text);
        return text.split(/\n\n+/).map(b => {
            const l = b.trim().split("\n");
            const t = l.findIndex(x => x.indexOf("-->") > 0);
            if (t < 0) return null;
            const [a, z] = l[t].split("-->");
            const raw = l.slice(t + 1).join(" ").trim(), c = /<font[^>]*color="?(#[0-9a-fA-F]{6})/.exec(raw);
            return { start: stamp(a), end: stamp(z), text: raw.replace(/<[^>]+>/g, "").replace(/\{[^}]*\}/g, "").trim(), color: c ? c[1] : "" };
        }).filter(x => x && x.text.length);
    }
    function parseAss(text) {
        const fmt = (/^Format:\s*(.*Text.*)$/m.exec(text.split(/\[Events\]/i)[1] || "") || [, "Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text"])[1]
                    .split(",").map(x => x.trim().toLowerCase());
        const at = (k) => fmt.indexOf(k);
        return text.split("\n").filter(l => /^Dialogue:/.test(l)).map(l => {
            const f = l.slice(9).split(",");
            const body = f.slice(fmt.length - 1).join(",");
            return { start: stamp(f[at("start")] || ""), end: stamp(f[at("end")] || ""), color: "",
                     text: body.replace(/\{[^}]*\}/g, "").replace(/\\[Nn]/g, " ").replace(/\\h/g, " ").trim() };
        }).filter(x => x.text.length).sort((a, b) => a.start - b.start);
    }
    function srtTime(t) {
        const ms = Math.round(t * 1000), p = (n, w) => String(n).padStart(w, "0");
        return p(Math.floor(ms / 3600000), 2) + ":" + p(Math.floor(ms / 60000) % 60, 2) + ":" + p(Math.floor(ms / 1000) % 60, 2) + "," + p(ms % 1000, 3);
    }
    function write(file, ls) {
        Os.write(file, ls.map((l, i) => (i + 1) + "\n" + srtTime(l.start) + " --> " + srtTime(l.end) + "\n"
                                        + (l.color ? "<font color=\"" + l.color + "\">" + l.text + "</font>" : l.text) + "\n").join("\n"));
    }

    function stop() { if (work && !work.error) Ai.cancel(job); work = null }

    // ── subtitles from the audio
    function transcribe() {
        if (!canSubs || (work && !work.error)) return;
        const k = key, out = srt;
        Os.mkpath(dir);
        work = { what: "subs", progress: -1, status: "starting" };
        job = Ai.transcribe(path, { out: out, label: "listening to " + app.fileName(path) },
            function (p) { if (k === sp.key) sp.work = { what: "subs", progress: p.total > 0 ? p.done / p.total : -1, status: p.status, language: p.language || "" } },
            function (ok, res) {
                if (k !== sp.key) return;
                if (!ok) { sp.work = { what: "subs", error: res }; return; }
                sp.work = null; sp.has = true;
                sp.lines = sp.parse(Os.read(out));
                sp.player.command(["sub-add", out, "select", "From the audio"]);
                sp.app.toastShow("subtitles from the audio", "done");
            });
    }

    // ── into another language: numbered lines in, the same count out
    function translate(lang) {
        if (!canTranslateNow || (work && !work.error)) return;
        const from = sourceFile;
        const src = from.length ? parse(Os.read(from)) : lines.slice();
        if (!src.length) { work = { what: "translate", error: "no lines to translate in " + app.fileName(from) }; return; }
        // one track per source and language: the transcript's is key.lang.srt, a file's key.<its hash>.lang.srt
        const k = key, out = dir + "/" + key + (from.length ? "." + Qt.md5(from).slice(0, 8) : "") + "." + lang.toLowerCase().slice(0, 12).replace(/[^a-z]/g, "") + ".srt";
        Os.mkpath(dir);
        const done = [];
        work = { what: "translate", progress: 0, status: "into " + lang };
        const step = (at) => {
            if (k !== sp.key) return;
            if (at >= src.length) {
                sp.write(out, done);
                sp.work = null;
                sp.player.command(["sub-add", out, "select", lang]);
                sp.app.toastShow("subtitles in " + lang, "done");
                return;
            }
            const part = src.slice(at, at + 30);
            const schema = { type: "object", properties: { lines: { type: "array", items: { type: "string" }, minItems: part.length, maxItems: part.length } }, required: ["lines"] };
            sp.job = Ai.chat([{ role: "system", content: "You translate subtitles into " + lang + ". Keep each line's meaning and tone, short as subtitles are. "
                                                     + "Return exactly as many lines as given, in the same order, as JSON {\"lines\": [...]}." },
                              { role: "user", content: part.map((l, i) => (i + 1) + ". " + l.text).join("\n") }],
                             { role: "translate", format: schema, label: "translating " + sp.app.fileName(sp.path), temperature: 0.2 }, null,
                function (ok, res) {
                    if (k !== sp.key) return;
                    if (!ok) { sp.work = { what: "translate", error: res }; return; }
                    const got = Array.prototype.slice.call((Ai.parse(res) || {}).lines || []).map(x => String(x).replace(/^\d+\.\s*/, ""));
                    part.forEach((l, i) => done.push({ start: l.start, end: l.end, color: l.color, text: got[i] || l.text }));
                    sp.work = { what: "translate", progress: (at + part.length) / src.length, status: "into " + lang };
                    step(at + part.length);
                });
        };
        step(0);
    }

    // ── find a moment: half-minute pieces of what is said, closest first
    function pieces() {
        const out = [];
        let cur = null;
        for (const l of lines) {
            if (!cur || l.start - cur.start > 30) { cur = { start: l.start, text: "" }; out.push(cur) }
            cur.text += (cur.text.length ? " " : "") + l.text;
        }
        return out;
    }
    function norm(v) { let s = 0; for (const x of v) s += x * x; s = Math.sqrt(s) || 1; return v.map(x => x / s) }
    function find(q) {
        q = q.trim();
        lastQuery = q;
        if (!q.length || !canFind || !lines.length) { moments = []; return; }
        const k = key, file = dir + "/" + key + ".vec.json";
        Os.mkpath(dir);
        const rank = (pc) => {
            sp.work = { what: "find", progress: -1, status: "looking" };
            Ai.embed(["search_query: " + q], function (ok, v) {
                if (k !== sp.key || q !== sp.lastQuery) return;
                sp.work = null;
                if (!ok) { sp.work = { what: "find", error: v }; return; }
                const qv = sp.norm(v[0]);
                sp.moments = pc.map(p => ({ start: p.start, text: p.text, score: p.vec.reduce((s, x, i) => s + x * qv[i], 0) }))
                               .sort((a, b) => b.score - a.score).slice(0, 5).filter(m => m.score > 0.4);
            });
        };
        const cached = Os.readJson(file);
        if (cached && cached.length) { rank(cached); return; }
        const pc = pieces();
        work = { what: "find", progress: -1, status: "Analyzing speech" };
        job = Ai.embed(pc.map(p => "search_document: " + p.text), function (ok, vecs) {
            if (k !== sp.key) return;
            if (!ok) { sp.work = { what: "find", error: vecs }; return; }
            pc.forEach((p, i) => p.vec = sp.norm(vecs[i]));
            Os.writeJson(file, pc);
            rank(pc);
        });
    }
}
