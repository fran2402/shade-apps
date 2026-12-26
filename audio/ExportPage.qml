import QtQuick
import Shade
import ShadeOffice

// The session as a file to pass on: its format, its loudness, all of it or a part.
PanelPage {
    id: page
    required property var app
    property var d: Object.assign({ format: "wav", depth: "24", dither: true, kbps: 256, rate: 0, normalize: "", lufs: -14, ceiling: -1, range: "all", stems: false }, Store.value("audio/export", {}) || {})
    function put(o) { d = Object.assign({}, d, o); Store.setValue("audio/export", d) }
    readonly property var formats: [["wav", "WAV", "wav"], ["flac", "FLAC", "flac"], ["mp3", "MP3", "mp3"], ["aac", "AAC", "m4a"], ["alac", "ALAC", "m4a"], ["aiff", "AIFF", "aiff"]]
    readonly property var f: formats.find(x => x[0] === d.format) || formats[0]
    readonly property bool lossy: d.format === "mp3" || d.format === "aac"
    readonly property var depths: d.format === "flac" || d.format === "alac" ? [["16", "16-bit"], ["24", "24-bit"]] : [["16", "16-bit"], ["24", "24-bit"], ["32f", "32-bit float"]]
    readonly property string depth: depths.some(x => x[0] === d.depth) ? d.depth : "24"
    readonly property var targets: [["Streaming", -14, -1], ["Podcast", -16, -1], ["EBU R128", -23, -1], ["ATSC A/85", -24, -2]]
    readonly property real length: d.range === "sel" && app.ranged ? app.sel.end - app.sel.start : app.song.end
    readonly property real size: { const s = length / app.rate, hz = d.rate || app.rate; return lossy ? s * d.kbps * 125 : s * hz * 2 * (depth === "16" ? 2 : depth === "24" ? 3 : 4) * (d.format === "flac" || d.format === "alac" ? 0.6 : 1) }
    function sizeText(n) { return n > 1e9 ? (n / 1e9).toFixed(1) + " GB" : n > 1e6 ? (n / 1e6).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1e3)) + " KB" }
    function go() {
        const a = app, ext = f[2], o = { format: d.format, depth: depth, dither: d.dither && depth === "16", kbps: d.kbps, rate: d.rate, stereo: true, normalize: d.normalize, lufs: d.lufs, ceiling: d.ceiling, stems: d.stems };
        if (d.range === "sel" && a.ranged) { o.start = a.sel.start; o.end = a.sel.end }
        a.chooseSave(d.stems ? "export tracks" : "export audio", (a.doc.title || "Untitled").replace(/\//g, "-").replace(/\.(wav|flac|mp3|m4a|aiff?|ogg|opus|aac)$/i, "") + "." + ext, ["*." + ext], (p) => {
            if (p.slice(-ext.length - 1).toLowerCase() !== "." + ext) p += "." + ext;
            const start = (force) => a.engine.ask("export", Object.assign({}, o, { path: p, force: force }), (v, e) => {
                if (e === "exists") a.askFirst("Replace existing files?", "Files with the names of some tracks already exist in " + a.short(a.folderOf(p)) + ".", [{ text: "replace", kind: "danger", run: () => start(true) }]);
                else if (e.length) a.say("Could not export: " + a.plain(e), "warn");
            });
            start(false);
        });
    }
    component Pick: Item {
        id: pk
        property string name
        property alias options: dr.options
        property alias current: dr.current
        signal picked(int i, var v)
        width: parent ? parent.width : 0; height: Theme.px(31)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: pk.name; font.pixelSize: Theme.fsSmall }
        Drop { id: dr; anchors.right: parent.right; width: Theme.px(166); implicitWidth: 0; implicitHeight: Theme.px(27); searchable: false; onPicked: (i, v) => pk.picked(i, v) }
    }
    Part {
        icon: "file-audio"; text: "format"
        Choices { width: parent.width; raw: true; columns: 3; model: page.formats.map(x => ({ text: x[1], id: x[0], on: x[0] === page.d.format })); onPicked: (i, m) => page.put({ format: m.id }) }
        Pick { visible: page.lossy; name: "Bit rate"; options: (page.d.format === "mp3" ? [128, 192, 256, 320] : [96, 128, 192, 256, 320]).map(k => ({ text: k + " kbps", value: k })); current: page.d.kbps + " kbps"; onPicked: (i, v) => page.put({ kbps: v }) }
        Pick { visible: !page.lossy; name: "Bit depth"; options: page.depths.map(x => ({ text: x[1], value: x[0] })); current: page.depths.find(x => x[0] === page.depth)[1]; onPicked: (i, v) => page.put({ depth: v }) }
        Pick { name: "Sample rate"; options: [{ text: "As session", value: 0 }].concat([44100, 48000, 88200, 96000].map(r => ({ text: r / 1000 + " kHz", value: r }))); current: page.d.rate ? page.d.rate / 1000 + " kHz" : "As session"; onPicked: (i, v) => page.put({ rate: v }) }
        SwitchLine { visible: !page.lossy && page.depth === "16"; name: "dither"; on: page.d.dither; onToggled: (v) => page.put({ dither: v }) }
    }
    Part {
        icon: "=audionormalize"; text: "normalization"
        Seg { width: parent.width; fill: true; model: [{ text: "none" }, { text: "peak" }, { text: "loudness" }]; currentIndex: ["", "peak", "loudness"].indexOf(page.d.normalize); onActivated: (i) => page.put({ normalize: ["", "peak", "loudness"][i] }) }
        Pick { visible: page.d.normalize === "loudness"; name: "Target"; options: page.targets.map(x => ({ text: x[0] + " (" + String(x[1]).replace("-", "−") + ")", value: x })); current: { const x = page.targets.find(x => x[1] === page.d.lufs); return x ? x[0] + " (" + String(x[1]).replace("-", "−") + ")" : "Custom" } onPicked: (i, v) => page.put({ lufs: v[1], ceiling: v[2] }) }
        NumBox { visible: page.d.normalize === "loudness"; name: "integrated loudness"; value: page.app.dB(page.d.lufs) + " LUFS"; onTyped: (n) => page.put({ lufs: Math.max(-60, Math.min(-5, -Math.abs(n))) }) }
        NumBox { visible: page.d.normalize === "loudness"; name: "true peak limit"; value: page.app.dB(page.d.ceiling) + " dBTP"; onTyped: (n) => page.put({ ceiling: Math.max(-20, Math.min(0, -Math.abs(n))) }) }
    }
    Part {
        icon: "arrows-horizontal"; text: "range"
        Seg { width: parent.width; fill: true; enabled: page.app.ranged; model: [{ text: "entire session" }, { text: "selection" }]; currentIndex: page.d.range === "sel" && page.app.ranged ? 1 : 0; onActivated: (i) => page.put({ range: i ? "sel" : "all" }) }
        SwitchLine { name: "one file per track"; on: page.d.stems; onToggled: (v) => page.put({ stems: v }) }
        FactLine { name: "duration"; value: page.app.fmt(page.length, "decimal") }
        FactLine { visible: !page.d.stems; name: "estimated size"; value: page.sizeText(page.size) }
        Button { width: parent.width; kind: "primary"; icon: "export"; text: "export…"; enabled: page.length > 0; onClicked: page.go() }
    }
    Part {
        visible: page.app.jobs.length > 0
        icon: "queue"; text: "exports"
        Repeater {
            model: page.app.jobs.length
            delegate: ListRow {
                id: jr
                required property int index
                readonly property var j: page.app.jobs[index] || ({ id: 0, name: "", path: "", progress: 0, finished: true, error: null })
                icon: j.error ? "warning" : j.finished ? "check" : "export"
                text: j.name; note: j.error ? page.app.plain(j.error) : j.finished ? "Exported" : Math.round(j.progress * 100) + " %"
                onClicked: if (j.finished && !j.error) Os.detach(["shade-files", j.path])
                tip: j.finished && !j.error ? "show in files" : ""
                tools: SmallButton { visible: !jr.j.finished; icon: "x"; tip: "cancel export"; onClicked: page.app.ask("export.cancel", { id: jr.j.id }) }
            }
        }
    }
}
