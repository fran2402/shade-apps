import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The audio tracks that come out, each with its own encoder and filters.
PanelPage {
    id: g
    required property var app
    readonly property var o: app.out || ({ p: ({}), audio: [] })
    readonly property var tracks: o.audio || []
    readonly property var src: app.job ? app.job.src.audio : []
    function put(i, f) { app.edit((o) => { Object.assign(o.audio[i], f); o.changed = true }) }
    function add(n) { app.edit((o) => { o.audio.push({ from: n, encoder: R.sound("av_aac").into.indexOf(o.p.FileFormat) >= 0 ? "av_aac" : "opus", kbps: 160, quality: -1, mix: "stereo", rate: "auto", gain: 0, drc: 0, name: "", fx: {} }); o.changed = true }) }
    Txt { visible: !g.src.length; width: parent.width; wrapMode: Text.Wrap; text: "This video has no audio"; color: Theme.textMuted }
    Repeater {
        model: g.tracks.length
        delegate: Part {
            id: t
            required property int index
            readonly property var m: g.tracks[index] || ({ encoder: "av_aac", fx: ({}) })
            readonly property var e: R.sound(m.encoder)
            icon: "waveform"; text: "track " + (index + 1); key: "encode/track"
            tools: SmallButton { icon: "trash"; tip: "remove track"; onClicked: { const i = t.index; g.app.edit((o) => { o.audio.splice(i, 1); o.changed = true }) } }
            Pick { name: "source"; boxW: Theme.px(230); from: g.src.map(s => [s.n, s.n + ": " + s.text]); now: t.m.from; onPicked: (v) => g.put(t.index, { from: v }) }
            Pick { name: "codec"; boxW: Theme.px(230); from: Object.keys(R.sounds).filter(k => R.sound(k).into.indexOf(g.o.p.FileFormat) >= 0).map(k => [k, R.sound(k).name]).concat(/^copy:/.test(t.m.encoder) ? [[t.m.encoder, t.e.name]] : []); now: t.m.encoder; onPicked: (v) => g.put(t.index, { encoder: v }) }
            Pick { visible: t.e.rates === true; name: "bitrate"; boxW: Theme.px(230); from: [[0, t.m.quality >= 0 ? "Quality " + t.m.quality : "Automatic"]].concat([32, 48, 64, 80, 96, 128, 160, 192, 224, 256, 320, 384, 448, 640].map(n => [n, n + " kbit/s"])); now: t.m.kbps > 0 ? t.m.kbps : 0; onPicked: (v) => g.put(t.index, { kbps: v }) }
            Pick { visible: !t.e.copies; name: "mixdown"; boxW: Theme.px(230); from: R.mixes; now: t.m.mix || ""; onPicked: (v) => g.put(t.index, { mix: v }) }
            Pick { visible: !t.e.copies; name: "sample rate"; boxW: Theme.px(230); from: [["auto", "Same as source"], ["32", "32 kHz"], ["44.1", "44.1 kHz"], ["48", "48 kHz"], ["96", "96 kHz"], ["192", "192 kHz"]]; now: String(t.m.rate || "auto"); onPicked: (v) => g.put(t.index, { rate: v }) }
            SlideLine { visible: !t.e.copies; name: "gain"; from: -20; to: 20; step: 0.5; bipolar: true; value: t.m.gain || 0; format: (v) => (v > 0 ? "+" : "") + (+v.toFixed(1)) + " dB"; onDone: (v) => g.put(t.index, { gain: v }) }
            SlideLine { visible: !t.e.copies; name: "dynamic range compression"; from: 0; to: 4; step: 0.1; value: t.m.drc || 0; format: (v) => v < 1 ? "Off" : v.toFixed(1); onDone: (v) => g.put(t.index, { drc: v < 1 ? 0 : v }) }
            Field { width: parent ? parent.width : 0; placeholder: "Track name"; text: t.m.name || ""; onAccepted: g.put(t.index, { name: text.trim() }); input.onActiveFocusChanged: if (!input.activeFocus && text.trim() !== (t.m.name || "")) g.put(t.index, { name: text.trim() }) }
            Part {
                visible: !t.e.copies
                nested: true; fold: true; icon: "faders"; text: "audio filters"; key: "encode/fx"
                context: { const n = Object.keys(t.m.fx || {}).filter(k => t.m.fx[k]).length; return n ? n + " on" : "" }
                Repeater { model: R.soundFilters; delegate: Pick { required property var modelData; name: modelData[1]; from: modelData[2]; now: (t.m.fx || {})[modelData[0]] || ""; onPicked: (v) => { const f = Object.assign({}, t.m.fx); f[modelData[0]] = v; g.put(t.index, { fx: f }) } } }
            }
        }
    }
    Row {
        spacing: Theme.s2
        Button { id: more; visible: g.src.length > 0; compact: true; icon: "plus"; text: "add track"; onClicked: g.src.length === 1 ? g.add(g.src[0].n) : g.app.menuAt(more, 0, more.height, g.src.map(s => ({ text: s.n + ": " + s.text, raw: true, icon: "waveform", run: () => g.add(s.n) }))) }
        Button { visible: g.tracks.length > 0; compact: true; icon: "arrow-counter-clockwise"; text: "reset"; tip: "the tracks this preset chooses"; onClicked: g.app.edit((o, j) => { o.audio = R.tracks(j.src, o.p) }) }
    }
}
