import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// What a shape is filled with: one color, or a gradient with its stops and its angle. `bare`: as lines
// of another part; else a part of its own.
Column {
    id: f
    required property var app
    property bool bare: false
    property bool line: false               // of the outline, not of what it encloses
    readonly property var art: app.art
    readonly property bool some: art.count > 0
    function stops(l) { return l.map(s => ({ offset: s[0], color: s[1], opacity: s[2] === undefined ? 1 : s[2] })) }
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Section { visible: !f.bare; width: parent.width; height: Theme.px(26); icon: "=panelgradient"; text: "Gradient" }
    Txt { visible: !f.some; width: parent.width; wrapMode: Text.Wrap; text: "Select an object to edit its gradient. Drag with the Gradient tool to set its direction."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    ColorLine { visible: !f.bare && f.some; app: f.app; name: "fill"; canBeNone: true; current: f.app.fill; onPicked: (v, last) => f.app.setColor("fill", v, last) }
    readonly property var g: (line ? art.lineGradient : art.gradient) || null
    readonly property string plain: line ? app.stroke : app.fill
    readonly property bool turns: g !== null && ["linear", "conic", "diamond"].indexOf(g.kind) >= 0
    function edit(p, last) { app.live("vec:paint.editGradient", Object.assign({ stroke: line }, p), last === undefined ? true : last) }
    Drop {
        visible: f.some
        width: parent.width; implicitHeight: Theme.px(28)
        anchors.verticalCenter: undefined
        searchable: false
        readonly property var kinds: [["", "Solid Color"], ["linear", "Linear Gradient"], ["radial", "Radial Gradient"], ["conic", "Conic Gradient"], ["diamond", "Diamond Gradient"], ["freeform", "Freeform Gradient"]].map(o => ({ value: o[0], text: o[1] }))
        options: kinds
        current: (kinds.find(k => k.value === (f.g ? f.g.kind : "")) || { text: Theme.cap(f.g ? f.g.kind : "") }).text
        onPicked: (i, v) => {
            const st = f.g ? f.g.stops : null, first = st && st.length ? st[0][1] : f.plain.charAt(0) === "#" ? f.plain : "#61afef", put = f.line ? "paint.setStroke" : "paint.setFill";
            if (!v.length) f.app.vec(put, { color: first });
            else if (f.g) f.edit({ kind: v });
            else f.app.vec(put, { gradient: { kind: v, stops: [{ offset: 0, color: first }, { offset: 1, color: f.app.colors.back.toLowerCase() === first.toLowerCase() ? "#000000" : f.app.colors.back }] } });
        }
    }
    Column {
        id: ramp
        visible: f.some && f.g !== null
        width: parent.width
        spacing: Theme.px(5)
        Ramp { visible: !!f.g && f.g.kind !== "freeform"; app: f.app; stops: f.g ? f.g.stops : []; onChanged: (st, last) => f.edit({ stops: f.stops(st) }, last) }
        Spread { visible: !!f.g && f.g.kind === "freeform"; app: f.app; g: f.g; line: f.line }
        SlideLine { visible: f.turns; app: f.app; name: "angle"; from: -180; to: 180; resetTo: 0; bipolar: true; format: (v) => Math.round(v) + "°"; value: f.g ? f.g.angle || 0 : 0; act: (v) => ["vec:paint.editGradient", { stroke: f.line, angle: v }] }
        Offer {
            visible: !!f.g && f.g.kind !== "freeform"
            app: f.app
            readonly property bool again: !!f.g && !!f.g.spread && f.g.spread !== "pad"
            set: [{ key: "method", name: "Method", kind: "list", options: [["classic", "Classic"], ["perceptual", "Perceptual"], ["hue-clockwise", "Hue Clockwise"], ["hue-counterclockwise", "Hue Counterclockwise"]].map(o => ({ value: o[0], text: o[1] })) }, { key: "spread", name: "Spread", kind: "list", options: [["pad", "Pad"], ["repeat", "Repeat"], ["reflect", "Reflect"]].map(o => ({ value: o[0], text: o[1] })) }]
                .concat(again ? [{ key: "repeats", name: "Repeats", from: 1, to: 50, rest: 1 }] : []).concat(f.line ? [] : [{ key: "dither", name: "Dither", kind: "switch" }])
            values: ({ method: f.g ? f.g.method || "classic" : "classic", spread: f.g ? f.g.spread || "pad" : "pad", repeats: f.g ? f.g.repeats || 1 : 1, dither: !!f.g && f.g.dither === true })
            onChanged: (k, v, last) => f.edit({ [k]: v }, last)
        }
        Acts {
            readonly property string how: f.art.line ? f.art.line.gradientMode || "within" : "within"
            of: (f.line ? [["within", "Gradient Within Stroke"], ["along", "Gradient Along Stroke"], ["across", "Gradient Across Stroke"]].map(a => ({ text: a[1], on: how === a[0], run: () => f.edit({ strokeMode: a[0] }) })) : [])
                .concat(f.g && f.g.kind !== "freeform" ? [{ text: "Reverse Gradient", run: () => f.edit({ reverse: true }) }] : [])
                .concat(f.line ? [] : [{ text: "Edit with Gradient Tool", mark: "Free Transform", tip: "Drag on the canvas to set the direction", run: () => f.app.setTool("gradient") }])
            onPicked: (i, m) => m.run()
        }
    }
    Drop {
        id: ready
        property var all: []
        visible: f.some && all.length > 0
        width: parent.width; implicitHeight: Theme.px(28)
        anchors.verticalCenter: undefined
        placeholder: "Gradient Presets"
        options: all
        Component.onCompleted: f.app.engine.ask("peek", { id: "gradient.presets.list" }, (v, e) => { if (!e.length) all = v.presets.map(p => p.name) })
        onPicked: (i, v) => f.app.vec("gradient.presets.apply", { name: all[i], stroke: f.line })
    }
}
