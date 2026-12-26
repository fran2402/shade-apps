import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property string drawn: (office.state.tool && office.state.tool.kind || {}).preset || ""
    readonly property string kind: (office.state.tool && office.state.tool.kind || {}).kind || "select"
    property var icons: []
    readonly property var engine: office
    property var shapes: []
    readonly property string mid: { const a = Theme.solidRaised, b = Theme.textPrimary; return String(Qt.rgba(a.r * 0.7 + b.r * 0.3, a.g * 0.7 + b.g * 0.3, a.b * 0.7 + b.b * 0.3, 1)) }
    readonly property var groups: ({ "Lines": "lines", "Rectangles": "boxes", "Basic Shapes": "basic", "Block Arrows": "arrows", "Equation Shapes": "math", "Flowchart": "flow", "Stars and Banners": "stars", "Callouts": "callouts" })
    property string group: "Basic Shapes"
    // (the engine leaves the sign off these two, so it is written on a plain button)
    function button(kind, rect) {
        const at = rect ? { rect: rect } : {}, sign = { information: "i", help: "?" }[kind];
        return sign ? [["insert.actionButton", Object.assign({ kind: "custom" }, at)], ["text.set", { text: sign }], ["format.align", { align: "center" }], ["format.size", { size: rect ? 44 : 28 }], ["format.bold", {}], ["format.color", { color: "bg1" }]]
                    : [["insert.actionButton", Object.assign({ kind: kind }, at)]];
    }
    // only a line: drawn in the color; the others show what is inside them by a line in the ground's
    function open(s) { return s.category === "Lines" || /^(arc|(left|right)?(bracket|brace)(pair)?|.*callout[123]|.*tabs)$/i.test(s.name) }
    Component.onCompleted: office.ask("icons", {}, (v) => icons = v || [])
    Part {
        icon: "text-t"
        text: "text"
        Choices { columns: 1; model: [{ text: "draw a text box", on: page.kind === "textBox" }]; onPicked: page.app.view.draw("text") }
    }
    Part {
        icon: "shapes"
        text: "shapes"
        context: page.kind === "shape" ? "drag on the slide" : ""
        Choices {
            flat: true
            columns: 7
            model: [["rect", "rectangle", "rectangle"], ["roundRect", "square", "rounded rectangle"], ["ellipse", "circle", "ellipse"], ["triangle", "triangle", "triangle"], ["diamond", "diamond", "diamond"], ["hexagon", "hexagon", "hexagon"], ["star5", "star", "star"],
                    ["line", "line-segment", "line"], ["straightConnector1", "arrow-right", "arrow"], ["rightArrow", "arrow-fat-right", "block arrow"], ["wedgeRoundRectCallout", "chat-circle", "speech bubble"], ["cloud", "cloud", "cloud"], ["heart", "heart", "heart"], ["donut", "circle-notch", "ring"]].map(k => ({ k: k[0], icon: k[1], tip: k[2], on: page.drawn === k[0] }))
            onPicked: (i, m) => page.app.view.draw("shape", { preset: m.k })
        }
    }
    Part {
        fold: true
        icon: "shapes"
        text: "all shapes"
        onOpenChanged: load()
        Component.onCompleted: load()
        function load() { if (open && !page.shapes.length) office.run("shape.presets", {}, (v) => page.shapes = v || []) }
        Choices { columns: 4; model: Object.keys(page.groups).map(g => ({ text: page.groups[g], k: g, on: page.group === g })); onPicked: (i, m) => page.group = m.k }
        Choices {
            columns: 5
            faceH: Theme.px(36)
            model: page.shapes.filter(s => s.category === page.group).map(s => ({ tip: s.label, k: s.name, on: page.drawn === s.name, arg: { close: true, room: 1.3, run: [["shape.insert", { preset: s.name, rect: [430, 235, 100, 70] }], ["shape.line", { color: page.open(s) ? "accent1" : "bg1", width: page.open(s) ? 3 : 2 }]].concat(page.open(s) ? [["shape.fill", { none: true }]] : []) } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
            onPicked: (i, m) => page.app.view.draw("shape", { preset: m.k })
        }
    }
    Part {
        icon: "plus-circle"
        text: "insert"
        Choices {
            list: true
            columns: 2
            model: [
                { text: "picture…", icon: "image", run: () => page.app.choosePicture() },
                { text: "slide number", icon: "hash", run: () => page.app.go("insert.slideNumber") },
                { text: "current date", icon: "calendar-blank", tip: "updates automatically", run: () => page.app.go("insert.dateTime", { format: "datetime4", update: true }) },
                { text: "photo album…", icon: "images", tip: "one slide for each picture in a folder", run: () => page.app.chooseAlbum() }
            ]
            onPicked: (i, m) => m.run()
        }
        Label { name: "chart" }
        Choices { columns: 3; faceH: Theme.px(48); model: [["column", "column"], ["bar", "bar"], ["line", "line"], ["area", "area"], ["pie", "pie"], ["doughnut", "doughnut"], ["scatter", "scatter"], ["radar", "radar"]].map(k => ({ text: k[0], k: k[1], draw: ["chart", k[1]] })); onPicked: (i, m) => { page.app.go("insert.chart", { type: m.k }, () => page.app.tool = "object") } }
        Label { name: "diagram" }
        Choices { columns: 2; faceH: Theme.px(70); model: [["list", "list"], ["process", "process"], ["cycle", "cycle"], ["hierarchy", "hierarchy"], ["pyramid", "pyramid"], ["matrix", "matrix"], ["chevrons", "chevron"], ["step up", "stepUp"], ["radial", "radial"], ["timeline", "timeline"], ["Venn", "venn"], ["target", "target"], ["funnel", "funnel"], ["gears", "gear"], ["org chart", "orgChart"], ["grouped lists", "hBulletList"]].map(k => ({ text: k[0], k: k[1], arg: { close: true, run: [["insert.smartArt", { kind: k[1] }]] } })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("insert.smartArt", { kind: m.k }) }
    }
    Part {
        fold: true
        icon: "=characterstyles"
        text: "WordArt"
        Choices { columns: 3; faceH: Theme.px(46); model: Array.from({ length: 12 }, (_, i) => ({ k: i, tip: ["text color", "accent 1", "accent 2", "accent 4"][i % 4] + (i % 2 ? ", bold" : "") + (i % 3 === 2 ? ", outlined" : ""), arg: { close: true, ground: page.mid, run: [["insert.wordArt", { text: "Aa", style: i }], ["shape.sizePosition", { w: 110, h: 70, lockAspect: false }]] } })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("insert.wordArt", { text: "Your text", style: m.k }) }
    }
    Part {
        fold: true
        icon: "arrow-right"
        text: "action buttons"
        Choices { columns: 4; faceH: Theme.px(40); model: [["back", "back"], ["next", "forward"], ["first", "beginning"], ["last", "end"], ["home", "home"], ["return", "return"], ["info", "information"], ["help", "help"]].map(k => ({ text: k[0], k: k[1], arg: { close: true, room: 1.2, run: page.button(k[1], [440, 230, 80, 80]).concat([["shape.line", { color: "bg1", width: 2 }]]) } })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => { const go = (l) => l.length ? page.app.run(l[0][0], l[0][1], () => go(l.slice(1))) : page.app.back(); go(page.button(m.k)) } }
    }
    Part {
        fold: true
        icon: "text-aa"
        text: "symbols"
        Choices { columns: 8; raw: true; enabled: !!page.app.sel.text; model: Array.from("–—…•·×÷±≈≠≤≥∞√∑∫∂∆πµΩαβγθλσφ°′″←→↑↓↔✓✗★©®™€£¥§¶").map(c => ({ text: c })); onPicked: (i, m) => page.app.go("insert.symbol", { text: m.text }) }
        Txt { visible: !page.app.sel.text; width: parent.width; wrapMode: Text.Wrap; text: "Click in a text box first."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    }
    Part {
        icon: "table"
        text: "table"
        context: grid.told
        TableGrid { id: grid; across: 8; down: 6; onUse: (r, c) => page.app.go("insert.table", { rows: r, cols: c }) }
    }
    Part {
        icon: "pencil-simple"
        text: "drawing"
        Choices { id: pens; columns: 3; model: [["pen", "pen"], ["highlighter", "highlighter"], ["eraser", "eraser"]].map(k => ({ text: k[0], k: k[1], on: page.kind === "ink" && page.app.view.pen.mode === k[1] })); onPicked: (i, m) => pens.use({ mode: m.k, width: m.k === "highlighter" ? 14 : 3 })
                  function use(p) { page.app.view.pen = Object.assign({}, page.app.view.pen, p); page.app.view.draw("ink", page.app.view.pen) } }
        Inks { visible: page.kind === "ink" && page.app.view.pen.mode !== "eraser"; colors: ["#e0483a"].concat(page.app.hues.slice(0, 7)); current: page.app.view.pen.color; onPicked: (c) => pens.use({ color: c }) }
        SlideLine { visible: page.kind === "ink" && page.app.view.pen.mode !== "eraser"; name: "width"; from: 0.5; to: 40; step: 0.5; value: page.app.view.pen.width; format: (v) => +v.toFixed(1) + " pt"; onDone: (v) => pens.use({ width: v }) }
    }
    Part {
        icon: "smiley"
        text: "icons"
        Field { id: find; width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Search icons"; onAccepted: if (hits.model.length) page.app.go("insert.icon", { name: hits.model[0].k }); onEscaped: page.app.back() }
        Choices { id: hits; flat: true; columns: 7; model: page.icons.filter(i => !find.text.length || (i.label + " " + i.name + " " + i.category).toLowerCase().indexOf(find.text.trim().toLowerCase()) >= 0).slice(0, 42).map(i => ({ path: i.path, tip: i.label, k: i.name })); onPicked: (i, m) => page.app.go("insert.icon", { name: m.k }) }
    }
}
