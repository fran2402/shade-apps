import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The subtitles that come along: those of the source, and files.
PanelPage {
    id: g
    required property var app
    readonly property var o: app.out || ({ p: ({}), subs: [] })
    readonly property var subs: o.subs || []
    readonly property var src: app.job ? app.job.src.subs : []
    readonly property var tongues: [["und", "Unknown"], ["eng", "English"], ["ger", "German"], ["fre", "French"], ["spa", "Spanish"], ["ita", "Italian"], ["por", "Portuguese"], ["dut", "Dutch"], ["swe", "Swedish"], ["dan", "Danish"], ["nor", "Norwegian"], ["fin", "Finnish"], ["pol", "Polish"], ["cze", "Czech"], ["slo", "Slovak"], ["hun", "Hungarian"], ["hrv", "Croatian"], ["srp", "Serbian"], ["slv", "Slovenian"], ["bos", "Bosnian"], ["rum", "Romanian"], ["bul", "Bulgarian"], ["gre", "Greek"], ["tur", "Turkish"], ["rus", "Russian"], ["ukr", "Ukrainian"], ["ara", "Arabic"], ["heb", "Hebrew"], ["hin", "Hindi"], ["jpn", "Japanese"], ["kor", "Korean"], ["chi", "Chinese"], ["vie", "Vietnamese"]]
    // only one can be burned in, only one can be the default
    function put(i, f) { app.edit((o) => { if (f.burn) for (const s of o.subs) s.burn = false; if (f.usual) for (const s of o.subs) s.usual = false; Object.assign(o.subs[i], f); o.changed = true }) }
    function add(s) { app.edit((o) => { o.subs.push(Object.assign({ burn: false, forced: false, usual: false, name: "" }, s)); o.changed = true }) }
    function files() { app.choose("open", ["--multiple", "--title", "add subtitles", "--accept", "add", "--filters", JSON.stringify([{ name: "Subtitles", globs: ["*.srt", "*.ass", "*.ssa"] }])], (l) => { for (const f of l) { if (/,/.test(f)) { g.app.say("HandBrake can't read files with a comma in their name", "warn"); continue } const m = /\.([a-z]{2,3})\.[^.]+$/i.exec(f), two = ({ en: "eng", de: "ger", fr: "fre", es: "spa", it: "ita", pt: "por", nl: "dut", hr: "hrv", sr: "srp", sl: "slv", pl: "pol", ru: "rus", ja: "jpn", ko: "kor", zh: "chi" }), t = m ? two[m[1].toLowerCase()] || m[1].toLowerCase() : "und"; g.add({ file: f, lang: g.tongues.some(x => x[0] === t) ? t : "und", offset: 0, codeset: "UTF-8" }) } }) }
    Txt { visible: !g.subs.length; width: parent.width; wrapMode: Text.Wrap; text: g.src.length ? "No subtitles selected. This video has " + g.src.length + "." : "This video has no subtitles. You can add a subtitle file."; color: Theme.textMuted }
    Repeater {
        model: g.subs.length
        delegate: Part {
            id: t
            required property int index
            readonly property var m: g.subs[index] || ({})
            readonly property bool ofFile: !!m.file
            icon: "subtitles"; text: "subtitles " + (index + 1); key: "encode/sub"
            tools: SmallButton { icon: "trash"; tip: "remove subtitles"; onClicked: { const i = t.index; g.app.edit((o) => { o.subs.splice(i, 1); o.changed = true }) } }
            ListRow { visible: t.ofFile; still: true; boxed: true; icon: "file"; text: t.ofFile ? g.app.nameOf(t.m.file) : "" }
            Pick { visible: !t.ofFile; name: "source"; boxW: Theme.px(230); from: g.src.map(s => [s.n, s.n + ": " + s.text + (s.kind ? " (" + s.kind + ")" : "")]).concat([["scan", "Foreign audio search"]]); now: t.m.from; onPicked: (v) => g.put(t.index, { from: v }) }
            Pick { visible: t.ofFile; name: "language"; from: g.tongues; now: t.m.lang || "und"; onPicked: (v) => g.put(t.index, { lang: v }) }
            Pick { visible: t.ofFile && /\.srt$/i.test(t.m.file || ""); name: "text encoding"; from: [["UTF-8", "UTF-8"], ["ISO-8859-1", "Western (Latin 1)"], ["CP1250", "Central European"], ["CP1251", "Cyrillic"], ["CP1252", "Windows Western"], ["CP1253", "Greek"], ["CP1254", "Turkish"], ["CP1256", "Arabic"], ["SHIFT_JIS", "Japanese"], ["GB18030", "Chinese, simplified"], ["BIG5", "Chinese, traditional"], ["EUC-KR", "Korean"]]; now: t.m.codeset || "UTF-8"; onPicked: (v) => g.put(t.index, { codeset: v }) }
            NumBox { visible: t.ofFile; name: "delay, ms"; value: String(t.m.offset || 0); onTyped: (n) => g.put(t.index, { offset: Math.round(n) }) }
            SwitchLine { name: "burn into the picture"; on: t.m.burn === true; onToggled: (v) => g.put(t.index, { burn: v }) }
            SwitchLine { enabled: t.m.burn !== true; name: "default track"; on: t.m.usual === true; onToggled: (v) => g.put(t.index, { usual: v }) }
            SwitchLine { visible: !t.ofFile; name: "forced only"; on: t.m.forced === true; onToggled: (v) => g.put(t.index, { forced: v }) }
        }
    }
    Row {
        spacing: Theme.s2
        Button { id: more; visible: g.src.length > 0; compact: true; icon: "plus"; text: "add track"; onClicked: g.app.menuAt(more, 0, more.height, g.src.map(s => ({ text: s.n + ": " + s.text, raw: true, icon: "subtitles", run: () => g.add({ from: s.n }) })).concat([null, { text: "foreign audio search", icon: "magnifying-glass", run: () => g.add({ from: "scan", forced: true, burn: true }) }])) }
        Button { compact: true; icon: "file"; text: "add file…"; onClicked: g.files() }
    }
}
