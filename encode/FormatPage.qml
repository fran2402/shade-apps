import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The file: its format, its name and folder; all there is to set for what ffmpeg makes.
PanelPage {
    id: g
    required property var app
    readonly property var o: app.out || ({ p: ({}), name: "", folder: "", range: ({}) })
    readonly property var p: o.p
    readonly property bool ff: R.isFf(p)
    readonly property var kind: ff ? R.outside[p.xFf.kind] : null
    readonly property var f: ff && kind ? Object.assign({}, kind.d, p.xFf) : ({})
    function has(k) { return ff && kind.fields.indexOf(k) >= 0 }
    function putF(k) { app.edit((o) => { Object.assign(o.p.xFf, k); o.changed = true }) }
    Part {
        icon: "file"; text: "output"; key: "encode/output"
        Field { width: parent.width; text: g.o.name || ""; placeholder: g.app.job ? g.app.job.src.name : ""; onAccepted: g.app.edit((o) => { o.name = text.trim() }); input.onActiveFocusChanged: if (!input.activeFocus && text.trim() !== (g.o.name || "")) g.app.edit((o) => { o.name = text.trim() }) }
        ListRow { icon: "folder-simple"; boxed: true; text: g.app.job ? g.app.short(g.app.folderFor(g.app.job, g.o)) : ""; tip: "destination"
            onClicked: g.app.chooseFolder("choose a folder", (d) => g.app.edit((o) => { o.folder = d }))
            tools: [SmallButton { visible: !!g.o.folder; icon: "arrow-counter-clockwise"; tip: "use the default folder"; onClicked: g.app.edit((o) => { o.folder = "" }) }] }
        Pick { name: "default folder"; from: [["", "Same as source"]].concat(g.app.folder ? [[g.app.folder, g.app.short(g.app.folder)]] : [], [["?", "Choose…"]]); now: g.app.folder; onPicked: (v) => { if (v === "?") g.app.chooseFolder("default folder", (d) => g.app.folder = d); else g.app.folder = v } }
    }
    Part {
        visible: !g.ff
        icon: "package"; text: "container"
        Choices { columns: 4; model: R.containers.map(c => ({ text: c[1], raw: true, on: g.p.FileFormat === c[0], id: c[0] })); onPicked: (i, m) => g.app.put({ FileFormat: m.id }) }
        SwitchLine { visible: g.p.FileFormat === "av_mp4" || g.p.FileFormat === "av_mov"; name: "web optimized"; on: g.p.Optimize === true; onToggled: (v) => g.app.put({ Optimize: v }) }
        SwitchLine { visible: g.p.FileFormat === "av_mp4"; name: "iPod 5G compatible"; on: g.p.Mp4iPodCompatible === true; onToggled: (v) => g.app.put({ Mp4iPodCompatible: v }) }
        SwitchLine { name: "align audio and video start"; on: g.p.AlignAVStart === true; onToggled: (v) => g.app.put({ AlignAVStart: v }) }
        SwitchLine { name: "keep metadata"; on: g.p.MetadataPassthru === true; onToggled: (v) => g.app.put({ MetadataPassthru: v }) }
        SwitchLine { name: "chapter markers"; on: g.p.ChapterMarkers === true; onToggled: (v) => g.app.put({ ChapterMarkers: v }) }
        SwitchLine { visible: /x26[45]/.test(g.p.VideoEncoder || ""); name: "inline parameter sets (streaming)"; on: g.p.InlineParameterSets === true; onToggled: (v) => g.app.put({ InlineParameterSets: v }) }
    }
    Part {
        visible: g.ff
        icon: "sliders-horizontal"; text: g.kind ? g.kind.name : ""; key: "encode/ff"
        Pick { visible: g.has("standard"); name: "standard"; from: g.f.kind === "bluray" ? [["ntsc", "23.976 fps"], ["pal", "24 fps"]] : [["pal", "PAL, 25 fps"], ["ntsc", "NTSC, 29.97 fps"]]; now: g.f.standard; onPicked: (v) => g.putF({ standard: v }) }
        SwitchLine { visible: g.has("wide"); name: "widescreen (16:9)"; on: g.f.wide !== false; onToggled: (v) => g.putF({ wide: v }) }
        SlideLine { visible: g.has("mbps"); name: "bitrate"; from: 8; to: 35; value: g.f.mbps || 25; format: (v) => Math.round(v) + " Mbit/s"; onDone: (v) => g.putF({ mbps: Math.round(v) }) }
        Pick { visible: g.has("kbps"); name: "bitrate"; from: [64, 96, 128, 160, 192, 224, 256, 320].map(n => [n, n + " kbit/s"]); now: g.f.kbps; onPicked: (v) => g.putF({ kbps: v }) }
        Pick { visible: g.has("bits"); name: "bit depth"; from: [[16, "16-bit"], [24, "24-bit"], [32, "32-bit"]]; now: g.f.bits; onPicked: (v) => g.putF({ bits: v }) }
        Pick { visible: g.has("rate"); name: "sample rate"; from: [[0, "Same as source"], [44100, "44.1 kHz"], [48000, "48 kHz"], [96000, "96 kHz"]]; now: g.f.rate || 0; onPicked: (v) => g.putF({ rate: v }) }
        Pick { visible: g.has("mix"); name: "channels"; from: [[0, "Same as source"], [1, "Mono"], [2, "Stereo"]]; now: g.f.mix || 0; onPicked: (v) => g.putF({ mix: v }) }
        Pick { visible: g.has("loud"); name: "loudness"; from: [[0, "Off"], [-14, "-14 LUFS, streaming"], [-16, "-16 LUFS, podcast"], [-23, "-23 LUFS, broadcast"]]; now: g.f.loud || 0; onPicked: (v) => g.putF({ loud: v }) }
        Pick { visible: g.has("fps"); name: "frame rate"; from: [[0, "Same as source"], [1, "1 fps"], [5, "5 fps"], [10, "10 fps"], [15, "15 fps"], [20, "20 fps"], [25, "25 fps"], [30, "30 fps"]]; now: g.f.fps || 0; onPicked: (v) => g.putF({ fps: v }) }
        Pick { visible: g.has("width"); name: "maximum width"; from: [[0, "Source size"], [320, "320 px"], [480, "480 px"], [640, "640 px"], [720, "720 px"], [1280, "1280 px"], [1920, "1920 px"]]; now: g.f.width || 0; onPicked: (v) => g.putF({ width: v }) }
        SlideLine { visible: g.has("quality"); name: "quality"; from: 1; to: 100; value: g.f.quality || 80; onDone: (v) => g.putF({ quality: Math.round(v) }) }
        Pick { visible: g.kind !== null && g.kind.group !== "Images" && g.app.job !== null && g.app.job.src.audio.length > 1; name: "audio track"; from: g.app.job ? g.app.job.src.audio.map(t => [t.n, t.n + ": " + t.text]) : []; now: g.o.audio && g.o.audio.length ? g.o.audio[0].from : 1; onPicked: (v) => g.app.edit((o) => { o.audio = [{ from: v }] }) }
        Txt { visible: g.f.kind === "dvd" || g.f.kind === "bluray"; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "This makes the video file a disc needs. Menus and the disc folder are made by a disc authoring program." }
    }
    Part {
        icon: "clock"; text: "range"; key: "encode/range"
        Repeater {
            model: [["from", "start"], ["to", "end"]]
            delegate: Item {
                id: r
                required property var modelData
                readonly property real all: g.app.job ? g.app.job.src.seconds : 0
                width: parent.width; height: Theme.px(28)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(r.modelData[1]); font.pixelSize: Theme.fsSmall }
                ValueBox { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; height: Theme.px(26); size: Theme.fsSmall; name: r.modelData[1]; text: R.clock(g.o.range[r.modelData[0]] > 0 ? g.o.range[r.modelData[0]] : r.modelData[0] === "to" ? r.all : 0)
                    onTyped: (n, t) => { const v = R.readClock(t); if (isNaN(v) || v < 0 || v > r.all + 1) return; g.app.edit((o) => { const x = { from: o.range.from || 0, to: o.range.to || 0 }; x[r.modelData[0]] = r.modelData[0] === "to" && v >= r.all - 0.5 ? 0 : v; if (x.to > 0 && x.to <= x.from) return; o.range = x }) } }
            }
        }
        Pick { visible: g.app.job !== null && (g.app.job.src.chapters || []).length > 1; name: "first chapter"; from: [[0, "Off"]].concat(g.app.job ? (g.app.job.src.chapters || []).map((c, i) => [i + 1, (i + 1) + (c.name ? ": " + c.name : "")]) : []); now: g.o.range.chapters ? g.o.range.chapters[0] : 0; onPicked: (v) => g.app.edit((o, j) => { o.range = v ? { chapters: [v, Math.max(v, o.range.chapters ? o.range.chapters[1] : j.src.chapters.length)] } : {} }) }
        Pick { visible: !!g.o.range.chapters; name: "last chapter"; from: g.app.job ? (g.app.job.src.chapters || []).map((c, i) => [i + 1, (i + 1) + (c.name ? ": " + c.name : "")]) : []; now: g.o.range.chapters ? g.o.range.chapters[1] : 0; onPicked: (v) => g.app.edit((o) => { o.range = { chapters: [Math.min(v, o.range.chapters[0]), v] } }) }
        Pick { visible: g.app.job !== null && g.app.job.src.angles > 1; name: "angle"; from: Array.from({ length: g.app.job ? g.app.job.src.angles : 1 }, (x, i) => [i + 1, String(i + 1)]); now: g.o.angle || 1; onPicked: (v) => g.app.edit((o) => { o.angle = v }) }
    }
}
