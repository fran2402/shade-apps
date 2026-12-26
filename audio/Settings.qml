import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Where the sound goes and comes from, how playing behaves, plug-ins of other makers.
Popup {
    id: c
    required property var app
    property var all: []
    property var d: ({})
    property bool looking: false
    readonly property var sys: all.find(s => s.name === d.system) || all.find(s => s.is_default) || all[0] || ({ name: "", outputs: [], inputs: [] })
    function read() { app.ask("devices", {}, (v) => { c.all = Array.from(v.systems); c.d = v.config }) }
    function start(at) { read(); open() }
    function put(o) { const n = Object.assign({}, d, o); for (const k in n) if (n[k] === null || n[k] === undefined) delete n[k]; d = n; Store.setValue("audio/device", n); app.ask("device", n) }
    function nameOf(x) { return typeof x === "string" ? x : x.name }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 3) : 0
    width: Theme.px(480)
    padding: Theme.s3
    background: Frost { follow: c; deep: true }
    component Pick: Item {
        id: pk
        property string name
        property alias options: dr.options
        property alias current: dr.current
        signal picked(var v)
        width: parent ? parent.width : 0; height: Theme.px(34)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: pk.name; font.pixelSize: Theme.fsSmall }
        Drop { id: dr; anchors.right: parent.right; width: Theme.px(270); implicitWidth: 0; implicitHeight: Theme.px(28); onPicked: (i, v) => pk.picked(v) }
    }
    contentItem: Column {
        spacing: Theme.s2
        Part {
            icon: "speaker-high"; text: "audio hardware"
            Pick { visible: c.all.length > 1; name: "Audio system"; options: c.all.map(s => s.name); current: c.sys.name; onPicked: (v) => c.put({ system: v, output: null, input: null }) }
            Pick { name: "Output"; options: [{ text: "System default", value: null }].concat(Array.from(c.sys.outputs).map(o => ({ text: c.nameOf(o), value: c.nameOf(o) }))); current: c.d.output || "System default"; onPicked: (v) => c.put({ output: v }) }
            Pick { name: "Input"; options: [{ text: "System default", value: null }].concat(Array.from(c.sys.inputs).map(o => ({ text: c.nameOf(o), value: c.nameOf(o) }))); current: c.d.input || "System default"; onPicked: (v) => c.put({ input: v }) }
            Pick { name: "Buffer size"; options: [{ text: "Automatic", value: null }].concat([128, 256, 512, 1024, 2048].map(n => ({ text: n + " samples", value: n }))); current: c.d.buffer ? c.d.buffer + " samples" : "Automatic"; onPicked: (v) => c.put({ buffer: v }) }
            FactLine { name: "device sample rate"; value: c.app.deck.rate ? c.app.deck.rate / 1000 + " kHz" : "Not in use" }
        }
        Part { icon: "play"; text: "playback"; SwitchLine { name: "return playhead on stop"; on: !c.app.stayOnStop; onToggled: (v) => c.app.stayOnStop = !v } }
        Part {
            icon: "plug"; text: "plug-ins"
            FactLine { name: "CLAP and VST3"; value: c.looking ? "Scanning…" : c.app.hosted.length ? c.app.hosted.length + " found" : "None loaded" }
            Button { compact: true; enabled: !c.looking; icon: "magnifying-glass"; text: "scan for plug-ins"; onClicked: { c.looking = true; c.app.engine.ask("hosted", { again: true }, (v, e) => { c.looking = false; if (e.length) c.app.say(c.app.plain(e), "warn"); else { c.app.hosted = Array.from(v).filter(p => !p.is_instrument); if (!c.app.hosted.length) c.app.say("No plug-ins found") } }) } }
        }
    }
}
