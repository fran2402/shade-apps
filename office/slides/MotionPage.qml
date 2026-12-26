import QtQuick
import Shade
import ShadeOffice

// How what is chosen comes, stays and goes in the show, and in which order.
PanelPage {
    id: page
    required property var app
    property var all: []
    readonly property var engine: office
    property string kind: "entr"
    Component.onCompleted: office.run("animation.list", {}, (v) => all = v || [])
    readonly property bool can: (app.sel.boxes || []).length > 0
    readonly property var steps: app.slide.animations || []
    property int step: -1
    readonly property var s: steps[step] || null
    readonly property int picked: app.one ? app.one.id : -1
    readonly property var classes: ({ entr: "entrance", emph: "emphasis", exit: "exit", path: "path" })
    // what the show here can only fade or recolor, whatever PowerPoint makes of it
    readonly property var toward: ({ 0: "up", 45: "up and right", 90: "right", 135: "down and right", 180: "down", 225: "down and left", 270: "left", 315: "up and left" })
    readonly property var plainly: ["shape", "circle", "diamond", "blinds", "checkerboard", "dissolve", "randomBars", "wheel", "lineColor", "fontColor", "objectColor", "underline", "boldFlash"]
    function plain(id) { return plainly.indexOf(id.replace(/Out$/, "")) >= 0 }
    // names as short as their pictures are wide
    readonly property var shorter: ({ complementaryColor: "complementary", transparency: "transparency", diagonalDownRight: "down right", diagonalUpRight: "up right", decayingWave: "fading wave", figure8Horizontal: "horizontal 8", figure8Vertical: "vertical 8", rightTriangle: "triangle", curvedSquare: "soft square", crescentMoon: "moon", growShrink: "grow, shrink", shrinkTurn: "shrink, turn", grow: "grow, turn", checkerboard: "checkerboard", checkerboardOut: "checkerboard", randomBars: "random bars", randomBarsOut: "random bars", customPath: "straight line" })
    function tiles(late) { return all.filter(a => a["class"] === kind && plain(a.id) === late).map(a => ({ text: shorter[a.id] || a.label, k: a.id, arg: { strip: "effect", effect: a.id, "class": classes[kind] }, on: !!s && s.shape === picked && s.effect === a.id && s["class"] === classes[kind] })) }
    function put(m) { if (!can) { app.say("Select an object first"); return } app.go("animation.set", { effect: m.k, "class": classes[kind] }, () => { for (let i = steps.length - 1; i >= 0; i--) if (steps[i].shape === picked) { step = i; return } }) }
    // the step shown is one of what is chosen
    function follow() { if (picked < 0 && step < steps.length || step >= 0 && s && s.shape === picked) return; step = steps.findIndex(a => a.shape === picked) }
    onPickedChanged: follow()
    onStepsChanged: follow()
    function label(e) { const f = all.find(a => a.id === e); return f ? f.label : e }
    readonly property var starts: ({ onClick: "starts when you click", withPrevious: "starts with the previous animation", afterPrevious: "starts after the previous animation" })
    Part {
        icon: "sparkle"
        text: "animation order"
        context: page.steps.length ? String(page.steps.length) : ""
        Txt { visible: !page.steps.length; width: parent.width; wrapMode: Text.Wrap; text: "No animations on this slide."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.steps
            delegate: ListRow {
                id: r
                required property var modelData
                required property int index
                on: page.step === index
                number: String(index + 1)
                text: page.app.nameOf(modelData.shape)
                note: page.label(modelData.effect) + ", " + (page.starts[modelData.start] || "")
                onClicked: { page.step = index; office.run("selection.select", { id: modelData.shape }) }
                tools: [
                    SmallButton { icon: "arrow-up"; tip: "move up"; enabled: r.index > 0; onClicked: { page.app.run("animation.move", { index: r.index, to: r.index - 1 }); page.step = r.index - 1 } },
                    SmallButton { icon: "trash"; tip: "delete animation"; onClicked: page.app.run("animation.remove", { index: r.index }) }
                ]
            }
        }
    }
    Part {
        visible: page.s !== null
        icon: "clock"
        text: "timing"
        Choices { columns: 2; model: [["on click", "onClick"], ["with previous", "withPrevious"], ["after previous", "afterPrevious"]].map(k => ({ text: k[0], k: k[1], tip: page.starts[k[1]], on: !!page.s && page.s.start === k[1] })); onPicked: (i, m) => page.app.go("animation.timing", { index: page.step, start: m.k }) }
        TimeLine { name: "duration"; app: page.app; seconds: page.s ? page.s.durationMs / 1000 : 0.5; set: (v) => ["animation.timing", { index: page.step, duration: Math.round(v * 1000) }] }
        TimeLine { name: "delay"; app: page.app; sizes: [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.5, 2, 2.5, 3, 4, 5, 7, 10]; seconds: page.s ? page.s.delayMs / 1000 : 0; set: (v) => ["animation.timing", { index: page.step, delay: Math.round(v * 1000) }] }
        Choices { visible: !!page.s && (page.all.find(a => a.id === page.s.effect) || { options: [] }).options.length > 0; columns: 4; raw: true
                  model: { const turn = ({ "↑": 0, "↗": 45, "→": 90, "↘": 135, "↓": 180, "↙": 225, "←": 270, "↖": 315 }), w = { b: "↑", t: "↓", l: "→", r: "←", u: "↑", d: "↓", lb: "↗", lt: "↘", rb: "↖", rt: "↙", "in": "In", out: "Out", horz: "Across", vert: "Down" }; return page.s ? (page.all.find(a => a.id === page.s.effect) || { options: [] }).options.slice(0, 8).map(o => ({ text: w[o] in turn ? "" : w[o] || Theme.cap(String(o).replace(/([A-Z])/g, " $1").toLowerCase()), icon: w[o] in turn ? "arrow-up" : "", turn: turn[w[o]] || 0, tip: page.toward[turn[w[o]]] || "", k: o, on: page.s.option === o })) : [] }
                  onPicked: (i, m) => page.app.go("animation.options", { index: page.step, option: m.k }) }
        Choices { visible: !!page.s; columns: 2; model: [["all at once", "asOne"], ["by paragraph", "byParagraph"]].map(k => ({ text: k[0], k: k[1], on: !!page.s && page.s.textBuild === k[1] })); onPicked: (i, m) => page.app.go("animation.options", { index: page.step, textBuild: m.k }) }
    }
    Part {
        icon: "magic-wand"
        text: "add animation"
        context: page.can ? (page.app.one ? page.app.nameOf(page.app.one.id) : page.app.sel.boxes.length + " objects") : ""
        Txt { visible: !page.can; width: parent.width; wrapMode: Text.Wrap; text: "Select an object first."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { columns: 4; model: [["entrance", "entr"], ["emphasis", "emph"], ["path", "path"], ["exit", "exit"]].map(k => ({ text: k[0], k: k[1], on: page.kind === k[1] })); onPicked: (i, m) => page.kind = m.k }
        Choices { columns: 3; faceH: Theme.px(46); model: page.tiles(false); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
                  onPicked: (i, m) => page.put(m) }
        Label { visible: rest.visible; name: "simplified" }
        Txt { visible: rest.visible; width: parent.width; wrapMode: Text.Wrap; text: "These play in full in PowerPoint. Here they fade, open as a box or change color."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Choices { id: rest; visible: page.tiles(true).length > 0; columns: 3; faceH: Theme.px(46); model: page.tiles(true); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
                  onPicked: (i, m) => page.put(m) }
        Choices { visible: page.steps.length > 0; list: true; columns: 1; model: [{ text: "preview", icon: "play", tip: "Shift+F5" }, { text: "animation painter", icon: "paint-roller", enabled: page.can }, { text: "remove all animations", icon: "x" }]; onPicked: (i) => i === 2 ? page.app.go("animation.clear") : i ? page.app.go("animation.painter", { on: true }) : page.app.present(true) }
    }
}
