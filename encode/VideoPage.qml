import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The encoder: how good, how fast, for what.
PanelPage {
    id: g
    required property var app
    readonly property var p: app.out && !R.isFf(app.out.p) ? app.out.p : ({ VideoEncoder: "x264" })
    readonly property var e: R.encoder(p.VideoEncoder)
    readonly property string way: !e.q ? "" : p.xTarget > 0 ? "size" : p.VideoQualityType === 1 ? "rate" : "quality"
    // its values as they are written elsewhere
    function word(t) { return t === "" || t === "none" ? "None" : t === "auto" ? "Automatic" : ({ stillimage: "Still image", fastdecode: "Fast decode", zerolatency: "Zero latency", psnr: "PSNR", ssim: "SSIM", "ms-ssim": "MS-SSIM", vq: "Visual quality", iq: "Still image", vmaf: "VMAF", lt: "422 LT", standard: "422", hq: /prores/.test(p.VideoEncoder) ? "422 HQ" : "HQ", proxy: "422 Proxy", "4444": "4444", "4444xq": "4444 XQ", lb: "LB", sq: "SQ", hqx: "HQX" })[t] || Theme.cap(t) }
    function list(l) { return (l || []).map(t => [t, word(t)]) }
    Part {
        icon: "film-strip"; text: "encoder"
        Pick { name: "codec"; from: Object.keys(R.encoders).concat(Array.from(g.app.cards)).filter(k => R.encoder(k).into.indexOf(g.p.FileFormat) >= 0).map(k => [k, R.encoder(k).name]); now: g.p.VideoEncoder; onPicked: (v) => g.app.edit((o) => { o.p = R.useEncoder(o.p, v); o.changed = true }) }
        SlideLine {
            readonly property var l: g.e.presets || []
            visible: l.length > 1
            name: "speed"; from: 0; to: Math.max(1, l.length - 1); value: Math.max(0, l.indexOf(g.p.VideoPreset))
            format: (v) => { const t = l[Math.round(v)] || ""; return /^-?\d+$/.test(t) ? "Preset " + t : g.word(t) }
            parse: (n) => NaN
            onDone: (v) => g.app.put({ VideoPreset: l[Math.round(v)] })
        }
        Pick { visible: (g.e.tunes || []).length > 1; name: "tune"; from: g.list(g.e.tunes); now: g.p.VideoTune || ""; onPicked: (v) => g.app.put({ VideoTune: v }) }
        Pick { visible: (g.e.profiles || []).length > 1; name: "profile"; from: g.list(g.e.profiles); now: g.p.VideoProfile || "auto"; onPicked: (v) => g.app.put({ VideoProfile: v }) }
        Pick { visible: (g.e.levels || []).length > 1; name: "level"; from: g.list(g.e.levels); now: g.p.VideoLevel || "auto"; onPicked: (v) => g.app.put({ VideoLevel: v }) }
    }
    Part {
        visible: !!g.e.q
        icon: "gauge"; text: "rate control"
        Choices { columns: 3; model: [{ text: "quality", id: "quality" }, { text: "bitrate", id: "rate" }, { text: "file size", id: "size" }].map(m => Object.assign(m, { on: g.way === m.id }))
            onPicked: (i, m) => g.app.put(m.id === "quality" ? { VideoQualityType: 2, xTarget: 0 } : m.id === "rate" ? { VideoQualityType: 1, xTarget: 0, VideoAvgBitrate: g.p.VideoAvgBitrate > 0 ? g.p.VideoAvgBitrate : 6000 } : { xTarget: 100 }) }
        SlideLine {
            visible: g.way === "quality"
            readonly property var q: g.e.q || [0, 51, 0.5, 21]
            readonly property bool up: q[0] > q[1]
            name: "quality"; from: Math.min(q[0], q[1]); to: Math.max(q[0], q[1]); step: q[2]; value: g.p.VideoQualitySlider || 0
            format: (v) => String(+v.toFixed(1)); onDone: (v) => g.app.put({ VideoQualitySlider: v })
        }
        Txt { visible: g.way === "quality"; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: g.e.q && g.e.q[0] > g.e.q[1] ? "Higher is better and larger" : "Lower is better and larger. " + (g.e.q ? g.e.q[3] : 21) + " is a good start." }
        NumBox { visible: g.way === "rate"; name: "average bitrate, kbit/s"; value: String(g.p.VideoAvgBitrate || 0); onTyped: (n) => { if (n >= 50) g.app.put({ VideoAvgBitrate: Math.round(n) }) } }
        NumBox { visible: g.way === "size"; name: "file size, MB"; value: String(g.p.xTarget || 0); onTyped: (n) => { if (n >= 1) g.app.put({ xTarget: n }) } }
        Txt { visible: g.way === "size" && g.app.job !== null; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: g.way === "size" && g.app.job ? "That is " + R.kbpsFor(g.app.job.src, g.app.out) + " kbit/s for the video, in several passes" : "" }
        SwitchLine { visible: g.way === "rate" && g.e.passes === true; name: "multi-pass"; on: g.p.VideoMultiPass === true; onToggled: (v) => g.app.put({ VideoMultiPass: v }) }
        SwitchLine { visible: (g.way === "size" || g.way === "rate" && g.p.VideoMultiPass === true) && g.e.turbo === true; name: "fast first pass"; on: g.p.VideoTurboMultiPass === true; onToggled: (v) => g.app.put({ VideoTurboMultiPass: v }) }
    }
    Part {
        icon: "timer"; text: "frame rate"
        Pick { name: "frame rate"; from: [["auto", "Same as source"]].concat(["5", "10", "12", "15", "20", "23.976", "24", "25", "29.97", "30", "48", "50", "59.94", "60", "72", "75", "90", "100", "120"].map(x => [x, x + " fps"])); now: g.p.VideoFramerate; onPicked: (v) => g.app.put({ VideoFramerate: v, VideoFramerateMode: v === "auto" && g.p.VideoFramerateMode === "pfr" ? "vfr" : g.p.VideoFramerateMode }) }
        Pick { name: "mode"; from: [["cfr", "Constant"], ["vfr", "Variable"]].concat(g.p.VideoFramerate !== "auto" ? [["pfr", "Peak, variable"]] : []); now: g.p.VideoFramerateMode; onPicked: (v) => g.app.put({ VideoFramerateMode: v }) }
    }
    Part {
        icon: "terminal-window"; text: "encoder options"; fold: true; key: "encode/options"
        Field { width: parent.width; placeholder: "option=value:option=value"; text: g.p.VideoOptionExtra || ""; onAccepted: g.app.put({ VideoOptionExtra: text.trim() }); input.onActiveFocusChanged: if (!input.activeFocus && text.trim() !== (g.p.VideoOptionExtra || "")) g.app.put({ VideoOptionExtra: text.trim() }) }
    }
}
