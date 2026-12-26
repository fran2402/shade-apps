import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Image Trace: a pixel layer as shapes, on a vector layer of its own over it.
PanelPage {
    id: page
    required property var app
    readonly property bool can: app.kind === "pixels" || app.kind === "smart"
    property var presets: []
    property string preset: "Default"
    property var p: ({ mode: "color", colors: 8, paths: 50, corners: 75, noise: 25 })
    property bool hide: true
    property bool working: false
    function put(k, v) { p = Object.assign({}, p, { [k]: v }) }
    Component.onCompleted: app.engine.ask("peek", { id: "imageTrace.presets" }, (v, e) => { if (!e.length) { presets = v.presets; use("Default") } })
    function use(name) { const x = presets.find(x => x.name === name); if (x) { preset = name; p = Object.assign({}, x.params) } }
    function trace() {
        working = true;
        app.settleFilter();
        const a = app;      // (the panel may be closed by the time it is done)
        a.engine.ask("trace", { preset: preset, params: p, hide: hide }, (v, e) => { if (e.length) a.say(a.plain(e), "warn"); working = false });
    }
    Part {
        icon: "=paneltrace"
        text: "Image Trace"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: page.can ? "Converts the layer to editable paths on a new vector layer." : "Select a pixel layer or Smart Object to trace."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Label { name: "Preset" }
        Drop {
            anchors.verticalCenter: undefined
            width: parent.width; implicitWidth: 0; implicitHeight: Theme.px(28)
            options: page.presets.map(x => x.name)
            current: page.preset
            onPicked: (i) => page.use(page.presets[i].name)
        }
        Label { name: "Mode" }
        Seg {
            id: ways
            readonly property var all: ["color", "grayscale", "blackAndWhite"]
            width: parent.width; implicitHeight: Theme.px(28); fill: true
            model: [{ text: "Color" }, { text: "Grayscale" }, { text: "B & W" }]
            onActivated: (i) => page.put("mode", all[i])
            Binding { target: ways; property: "currentIndex"; value: ways.all.indexOf(page.p.mode) }
        }
        SlideLine { visible: page.p.mode === "blackAndWhite"; name: "Threshold"; from: 1; to: 255; step: 1; resetTo: 128; value: page.p.threshold === undefined ? 128 : page.p.threshold; onDone: (v) => page.put("threshold", Math.round(v)) }
        SlideLine { visible: page.p.mode !== "blackAndWhite"; name: "Colors"; from: 2; to: 64; step: 1; resetTo: 8; value: page.p.colors || 8; onDone: (v) => { page.put("colors", Math.round(v)); page.put("palette", "limited") } }
        SlideLine { name: "Paths"; from: 0; to: 100; step: 1; resetTo: 50; format: (v) => Math.round(v) + "%"; value: page.p.paths === undefined ? 50 : page.p.paths; onDone: (v) => page.put("paths", Math.round(v)) }
        SlideLine { name: "Corners"; from: 0; to: 100; step: 1; resetTo: 75; format: (v) => Math.round(v) + "%"; value: page.p.corners === undefined ? 75 : page.p.corners; onDone: (v) => page.put("corners", Math.round(v)) }
        SlideLine { name: "Noise"; from: 1; to: 100; step: 1; resetTo: 25; format: (v) => Math.round(v) + " px"; value: page.p.noise === undefined ? 25 : page.p.noise; onDone: (v) => page.put("noise", Math.round(v)) }
        SwitchLine { name: "Ignore White"; on: page.p.ignoreWhite === true; onToggled: (v) => page.put("ignoreWhite", v) }
        SwitchLine { name: "Create Live Shapes"; on: page.p.shapes === true; onToggled: (v) => page.put("shapes", v) }
        SwitchLine { visible: page.p.mode !== "blackAndWhite"; name: "Trace Gradients"; on: page.p.gradients === true; onToggled: (v) => page.put("gradients", v) }
        SwitchLine { name: "Hide Source Layer"; on: page.hide; onToggled: (v) => page.hide = v }
        Button { anchors.right: parent.right; kind: "primary"; icon: "=paneltrace"; text: page.working ? "Tracing…" : "Trace"; enabled: page.can && !page.working; onClicked: page.trace() }
    }
}
