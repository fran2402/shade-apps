import QtQuick
import Shade
import ShadeOffice

// How this slide comes after the one before.
PanelPage {
    id: page
    required property var app
    property var all: []
    readonly property var engine: office
    readonly property var shorter: ({ randomBar: "random bars", pageCurlDouble: "page curl", checker: "checkerboard", flythrough: "fly through", ferris: "Ferris wheel" })
    readonly property var toward: ({ 0: "up", 45: "up and right", 90: "right", 135: "down and right", 180: "down", 225: "down and left", 270: "left", 315: "up and left" })
    Component.onCompleted: office.run("transition.list", {}, (v) => all = v || [])
    readonly property var t: app.slide.transition || null
    readonly property var kind: all.find(k => k.id === (t ? t.kind : "none")) || ({ options: [] })
    readonly property var cats: { const out = []; for (const k of all) { let c = out.find(c => c.name === k.category); if (!c) out.push(c = { name: k.category, list: [] }); c.list.push(k) } return out }
    Part {
        icon: "cards-three"
        text: "transition"
        context: String(page.app.slide.index + 1)
        TimeLine { enabled: page.t !== null; name: "duration"; app: page.app; seconds: page.t ? page.t.durationMs / 1000 : 1; set: (v) => ["transition.timing", { duration: Math.round(v * 1000) }] }
        Choices {
            visible: page.kind.options.length > 1
            columns: page.kind.options.length > 4 || page.kind.options.every(o => String(o).length < 3) ? 4 : 2
            raw: true
            // (an arrow for a direction)
            model: { const turn = ({ "↑": 0, "↗": 45, "→": 90, "↘": 135, "↓": 180, "↙": 225, "←": 270, "↖": 315 }), w = { u: "↑", d: "↓", l: "←", r: "→", lu: "↖", ru: "↗", ld: "↙", rd: "↘", "in": "In", out: "Out", vert: "Down", horz: "Across" }; return page.kind.options.map(o => ({ text: w[o] in turn ? "" : w[o] || Theme.cap(String(o || "default").replace(/([A-Z])/g, " $1").toLowerCase()), icon: w[o] in turn ? "arrow-up" : "", turn: turn[w[o]] || 0, tip: page.toward[turn[w[o]]] || "", k: o, on: !!page.t && page.t.option === o })) }
            onPicked: (i, m) => page.app.go("transition.options", { option: m.k })
        }
        SwitchLine { name: "advance on click"; on: !page.t || page.t.advanceOnClick !== false; onToggled: (v) => page.app.run("transition.timing", { onClick: v }) }
        SwitchLine { name: "advance automatically"; on: !!page.t && page.t.advanceAfterMs !== null && page.t.advanceAfterMs !== undefined; onToggled: (v) => page.app.run("transition.timing", { after: v ? Math.max(3000, Math.round(((page.app.slides[page.app.slide.index] || {}).seconds || 5) * 1000)) : null }) }
        SlideLine { visible: !!page.t && page.t.advanceAfterMs !== null && page.t.advanceAfterMs !== undefined; name: "after"; from: 0; to: 120; step: 1; value: page.t && page.t.advanceAfterMs ? page.t.advanceAfterMs / 1000 : 0; format: (v) => Math.round(v) + " s"; onDone: (v) => page.app.run("transition.timing", { after: Math.round(v * 1000) }) }
        Choices { list: true; columns: 1; model: [{ text: "apply to all slides", icon: "stack" }, { text: "preview", icon: "play", tip: "Shift+F5" }]; onPicked: (i) => i ? page.app.present(true) : page.app.go("transition.applyAll") }
    }
    Repeater {
        model: page.cats
        delegate: Part {
            id: c
            required property var modelData
            icon: "sparkle"
            text: ({ "Subtle": "subtle", "Exciting": "exciting", "Dynamic Content": "dynamic content" })[modelData.name] || modelData.name
            Choices { columns: 3; faceH: Theme.px(46); model: c.modelData.list.map(k => ({ text: page.shorter[k.id] || k.label.charAt(0) + k.label.slice(1).toLowerCase(), k: k.id, arg: { strip: "change", kind: k.id }, on: (page.t ? page.t.kind : "none") === k.id })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("transition.set", { kind: m.k }) }
        }
    }
}
