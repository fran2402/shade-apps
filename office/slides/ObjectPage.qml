import QtQuick
import Shade
import ShadeOffice

// What is chosen on the slide: where it is, how it looks, what may be done with it; under it all
// that lies on the slide.
PanelPage {
    id: page
    required property var app
    readonly property var one: app.one
    readonly property var boxes: app.sel.boxes || []
    readonly property var b: boxes.length === 1 ? boxes[0] : null
    readonly property var worn: (one && one.worn) || ({})
    readonly property string ends: { const l = (one && one.line) || {}, is = (e) => e && (e.kind || e) !== "none" ? "1" : "0"; return is(l.head) + is(l.tail) }
    readonly property var fx: (one && one.effects) || ({})
    readonly property var icons: ({ text: "text-t", shape: "shapes", image: "image", group: "=group", line: "line-segment", table: "table", chart: "chart-line", media: "film-slate", ink: "pencil-simple", model: "cube", other: "shapes" })
    function hexOf(f) { if (!f) return ""; if (typeof f === "string") return f.charAt(0) === "#" ? f.toLowerCase() : ""; const c = f.color && f.color.base && f.color.base.rgb; return c ? "#" + [c.r, c.g, c.b].map(n => n.toString(16).padStart(2, "0")).join("") : "" }
    readonly property real opacityOf: { if (one && one.picture) return one.picture.alpha * 100; const m = one && one.paint && one.paint.color && (one.paint.color.mods || []).find(m => m.op === "alpha"); return m ? m.val / 1000 : 100 }
    property bool filling: true
    // what a diagram says is asked for when one is chosen
    property var art: null
    readonly property string artKey: one && one.kind === "group" ? one.id + ":" + JSON.stringify(office.state.doc.undo || "") + (office.state.objects || []).length : ""
    function readArt() { if (!artKey.length) { art = null; return } office.run("smartArt.nodes", {}, (v, e) => art = e.length ? null : v) }
    onArtKeyChanged: readArt()
    Component.onCompleted: readArt()
    // the table styles in the panel's colors
    readonly property var looks: { const ink = Theme.textPrimary, a = Theme.primary, b = Theme.accents[1], s = Theme.soft, on = String(Theme.primaryInk), line = s(ink, 0.45);
        return { "none": { dark: true, headInk: ink }, "grid": { dark: true, headInk: ink, line: line, edge: line }, "light1-accent1": { dark: true, headInk: a, one: s(a, 0.18), line: s(a, 0.3) },
                 "medium2-accent1": { dark: true, head: a, headInk: on, one: s(a, 0.32), two: s(a, 0.16) }, "medium2-accent2": { dark: true, head: b, headInk: on, one: s(b, 0.32), two: s(b, 0.16) }, "dark1-tx1": { dark: true, head: s(ink, 0.7), headInk: on, one: s(ink, 0.34), two: s(ink, 0.22) } } }
    readonly property bool turns: !tb && !art && !(one && one.chart)      // the file has no turned or mirrored tables and charts
    readonly property var tb: (one && one.table) || null
    readonly property var cell: { const c = app.sel.cells; return c ? [c[0], c[1]] : [0, 0] }
    readonly property var engine: office
    // an effect on a shape of the kind that is chosen
    // (stronger than it is put on, and with room round it: these are small pictures)
    function look(a, low) { return { close: true, room: 1.75, below: low || 0, run: [["shape.insert", { preset: "roundRect", rect: [430, 240, 100, 60] }], ["shape.effects", a]] } }
    Part {
        icon: page.one ? page.icons[page.one.kind] || "shapes" : "shapes"
        text: page.one ? page.app.nameOf(page.one.id) : page.boxes.length > 1 ? page.boxes.length + " objects" : "nothing selected"
        context: page.one && page.one.kind === "group" ? "group of " + page.one.count : ""
        Txt { visible: !page.boxes.length; width: parent.width; wrapMode: Text.Wrap; text: "Select an object on the slide, or draw a new shape."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices {
            visible: !page.boxes.length
            flat: true
            columns: 7
            model: [["rect", "rectangle", "rectangle"], ["roundRect", "square", "rounded rectangle"], ["ellipse", "circle", "ellipse"], ["triangle", "triangle", "triangle"], ["line", "line-segment", "line"], ["straightConnector1", "arrow-right", "arrow"], ["star5", "star", "star"]].map(k => ({ k: k[0], icon: k[1], tip: k[2], on: page.app.view.drawing && (office.state.tool.kind || {}).preset === k[0] }))
            onPicked: (i, m) => page.app.view.draw("shape", { preset: m.k })
        }
        Column {
            id: at
            visible: page.b !== null
            width: parent.width
            spacing: Theme.px(4)
            readonly property var v: page.b || ({ x: 0, y: 0, w: 1, h: 1, angle: 0 })
            readonly property var size: page.app.deck.size || [960, 540]
            component Line: SlideLine { app: page.app; step: 1; format: (v) => String(Math.round(v)) }
            Line { name: "horizontal"; from: -at.v.w; to: at.size[0]; value: at.v.x; act: (v) => ["shape.sizePosition", { x: v, lockAspect: false }] }
            Line { name: "vertical"; from: -at.v.h; to: at.size[1]; value: at.v.y; act: (v) => ["shape.sizePosition", { y: v, lockAspect: false }] }
            Line { name: "width"; from: 1; to: Math.max(at.size[0], at.v.w); value: at.v.w; act: (v) => ["shape.sizePosition", { w: v, lockAspect: false }] }
            Line { name: "height"; from: 1; to: Math.max(at.size[1], at.v.h); value: at.v.h; act: (v) => ["shape.sizePosition", { h: v, lockAspect: false }] }
            Line { name: "order"; visible: page.one !== null && page.one.order !== null && page.one.of > 1; from: 1; to: page.one && page.one.of > 1 ? page.one.of : 2; value: page.one && page.one.order !== null ? page.one.order + 1 : 1; format: (v) => Math.round(v) + " / " + (page.one ? page.one.of : 1); act: (v) => ["arrange.reorder", { id: page.one.id, index: Math.round(v) - 1 }] }
            Line { visible: !page.tb && !(page.one && page.one.chart); name: "rotation"; looks: "turn"; from: -180; to: 180; step: 5; resetTo: 0; value: at.v.angle > 180 ? at.v.angle - 360 : at.v.angle; format: (v) => Math.round(v) + "°"; act: (v) => ["shape.sizePosition", { rot: v, lockAspect: false }] }
        }
        // from what it was when the slider was taken hold of
        SlideLine { id: scale; visible: page.b !== null; name: "scale"; from: 10; to: 300; step: 1; value: 100; format: (v) => Math.round(v) + "%"; onDone: (v) => { if (Math.round(v) !== 100) page.app.run("shape.sizePosition", { scaleW: v, scaleH: v }); scale.value = 0; scale.value = 100 } }
        SlideLine { visible: page.one !== null && (page.one.kind === "shape" || page.one.kind === "text" && !!page.hexOf(page.one.fill) || page.one.kind === "image"); name: "opacity"; looks: "alpha"; app: page.app; from: 0; to: 100; step: 1; value: page.opacityOf; format: (v) => Math.round(v) + "%"
                    act: (v) => [page.one && page.one.kind === "image" ? "picture.adjust" : "shape.fill", { transparency: 1 - v / 100 }] }
    }
    Part {
        visible: page.boxes.length > 0
        icon: "align-left"
        text: "align"
        context: page.boxes.length > 1 ? "to selection" : "to slide"
        Choices {
            flat: true
            columns: 8
            model: [["align-left", "left", "left"], ["align-center-horizontal", "center", "center"], ["align-right", "right", "right"], ["align-top", "top", "top"], ["align-center-vertical", "middle", "middle"], ["align-bottom", "bottom", "bottom"], ["=horizontaldistributespace", "", "distribute horizontally"], ["=verticaldistributespace", "", "distribute vertically"]].map((k, i) => ({ icon: k[0], tip: k[2], edge: k[1], enabled: i < 6 || page.boxes.length > 2 }))
            onPicked: (i, m) => i < 6 ? page.app.go("arrange.align", { edge: m.edge, to: page.boxes.length > 1 ? "selection" : "slide" }) : page.app.go("arrange.distribute", { dir: i === 6 ? "horizontal" : "vertical", to: "selection" })
        }
    }
    Part {
        visible: page.boxes.length > 0 && !(page.one && ["image", "chart", "table"].indexOf(page.one.kind) >= 0)
        icon: "palette"
        text: "color"
        Choices { columns: 2; model: [{ text: "fill", on: page.filling }, { text: "outline", on: !page.filling }]; onPicked: (i) => page.filling = i === 0 }
        Inks {
            none: "none"
            colors: page.app.hues
            current: page.filling ? page.hexOf(page.one && page.one.fill) : page.hexOf(page.one && page.one.line && page.one.line.fill)
            onPicked: (c) => page.app.go(page.filling ? "shape.fill" : "shape.line", c.length ? { color: c } : { none: true })
        }
        SlideLine { visible: !page.filling; name: "thickness"; looks: "thick"; app: page.app; from: 0.25; to: 24; step: 0.25; value: (page.one && page.one.line && page.one.line.width) || 1; format: (v) => +v.toFixed(2) + " pt"; act: (v) => ["shape.line", { width: v }] }
        Choices { visible: !page.filling; columns: 3; faceH: Theme.px(26); model: [["solid", "solid"], ["dashed", "dash"], ["dotted", "dot"]].map(k => ({ tip: k[0], draw: ["dash", k[1]], k: k[1], on: !!page.one && !!page.one.line && ((page.one.line.dash || {}).name || "solid") === k[1] })); onPicked: (i, m) => page.app.go("shape.line", { dash: m.k }) }
        Choices { visible: !page.filling && page.one !== null && page.one.kind === "line"; columns: 3; faceH: Theme.px(26); model: [{ tip: "no arrow", draw: ["ends", 0], p: { head: "none", tail: "none" }, on: page.ends === "00" }, { tip: "arrow", draw: ["ends", 1], p: { head: "none", tail: "triangle" }, on: page.ends === "01" }, { tip: "arrows at both ends", draw: ["ends", 2], p: { head: "triangle", tail: "triangle" }, on: page.ends === "11" }]; onPicked: (i, m) => page.app.go("shape.line", m.p) }
    }
    Part {
        visible: page.one !== null && page.one.kind === "shape"
        fold: true
        icon: "=graphicstyle"
        text: "shape styles"
        Choices { columns: 6; faceH: Theme.px(30); model: Array.from({ length: 42 }, (_, i) => i).filter(i => i % 7 > 0).map(i => ({ k: i, tip: "style " + (i + 1), on: page.worn.quick === i, arg: { close: true, room: 1.1, run: [["shape.insert", { preset: "roundRect", rect: [430, 240, 100, 60] }], ["shape.quickStyle", { index: i }]] } })); face: Component { Film { shade: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("shape.quickStyle", { index: m.k }) }
        Label { name: "change shape" }
        Choices { flat: true; columns: 7; model: [["rect", "rectangle", "rectangle"], ["roundRect", "square", "rounded rectangle"], ["ellipse", "circle", "ellipse"], ["triangle", "triangle", "triangle"], ["diamond", "diamond", "diamond"], ["hexagon", "hexagon", "hexagon"], ["star5", "star", "star"], ["rightArrow", "arrow-fat-right", "block arrow"], ["wedgeRoundRectCallout", "chat-circle", "speech bubble"], ["cloud", "cloud", "cloud"], ["heart", "heart", "heart"], ["donut", "circle-notch", "ring"]].map(k => ({ k: k[0], icon: k[1], tip: k[2], on: !!page.one && !!page.one.geom && page.one.geom.name === k[0] })); onPicked: (i, m) => page.app.go("shape.change", { preset: m.k }) }
        Choices { list: true; columns: 1; model: [{ text: "set as default shape", icon: "push-pin" }]; onPicked: page.app.go("shape.setDefault", {}, () => page.app.say("New shapes will use this style", "done")) }
    }
    Part {
        id: act
        readonly property var what: page.one ? page.one.click : null
        readonly property string kind: what ? what.kind : "none"
        readonly property string to: { const s = kind === "slide" ? page.app.slides.findIndex(x => x.id === what.slide) : -1; return s < 0 ? "–" : String(s + 1) }
        visible: page.one !== null
        fold: true
        icon: "cursor-click"
        text: "click action"
        Choices { columns: 2; model: [["none", "none"], ["next slide", "next"], ["previous slide", "previous"], ["first slide", "first"], ["last slide", "last"], ["end show", "endShow"]].map(k => ({ text: k[0], k: k[1], on: act.kind === { none: "none", next: "nextSlide", previous: "previousSlide", first: "firstSlide", last: "lastSlide", endShow: "endShow" }[k[1]] })); onPicked: (i, m) => page.app.go("shape.action", { action: m.k }) }
        NumBox { name: "go to slide"; value: act.to; onTyped: (n) => { if (n >= 1 && n <= page.app.slides.length) page.app.go("shape.action", { action: "slide", slide: Math.round(n) - 1 }) } }
        Field { width: parent.width; implicitHeight: Theme.px(28); icon: "link"; placeholder: "Web address"; onEscaped: page.app.back(); onAccepted: { let u = text.trim(); if (!u.length) return; if (!/^[a-z][a-z0-9+.-]*:/i.test(u)) u = "https://" + u; page.app.go("shape.action", { action: "url", url: u }) } }
    }
    Part {
        id: dia
        visible: page.art !== null
        icon: "tree-structure"
        text: "diagram"
        readonly property var nodes: page.art ? page.art.nodes : []
        function run(id, p) { page.app.run(id, Object.assign({ id: page.art.id }, p), () => page.readArt()) }
        Repeater {
            model: dia.nodes.length
            delegate: Item {
                id: node
                required property int index
                readonly property var m: dia.nodes[index] || ({ text: "", level: 0 })
                width: parent.width; height: Theme.px(28)
                Field { id: say; x: Math.min(3, node.m.level) * Theme.px(12); width: parent.width - x - tl.width; implicitHeight: Theme.px(28); onAccepted: dia.run("smartArt.setNodes", { index: node.index, text: text }); onEscaped: page.app.back() }
                Binding { target: say; property: "text"; value: node.m.text; when: !say.input.activeFocus }
                Row { id: tl; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    SmallButton { icon: "caret-left"; tip: "move up a level"; enabled: node.m.level > 0; onClicked: dia.run("smartArt.promote", { index: node.index }) }
                    SmallButton { icon: "caret-right"; tip: "move down a level"; enabled: node.index > 0; onClicked: dia.run("smartArt.demote", { index: node.index }) }
                    SmallButton { icon: "trash"; tip: "delete"; enabled: dia.nodes.length > 1; onClicked: dia.run("smartArt.removeNode", { index: node.index }) } }
            }
        }
        Choices { list: true; columns: 1; model: [{ text: "add item", icon: "plus", id: "smartArt.addNode" }, { text: "convert to text", icon: "text-t", id: "smartArt.toText" }, { text: "convert to shapes", icon: "shapes", id: "smartArt.toShapes" }]; onPicked: (i, m) => dia.run(m.id, {}) }
        Label { name: "diagram type" }
        Choices { columns: 2; faceH: Theme.px(60); model: [["list", "list"], ["process", "process"], ["cycle", "cycle"], ["hierarchy", "hierarchy"], ["pyramid", "pyramid"], ["matrix", "matrix"], ["chevrons", "chevron"], ["step up", "stepUp"], ["radial", "radial"], ["timeline", "timeline"], ["Venn", "venn"], ["funnel", "funnel"]].map(k => ({ text: k[0], k: k[1], on: page.art !== null && page.art.kind === k[1], arg: { close: true, run: [["insert.smartArt", { kind: k[1] }]] } })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => dia.run("smartArt.layout", { kind: m.k }) }
        Label { name: "diagram style" }
        Choices { columns: 3; faceH: Theme.px(44); model: ["flat", "subtle", "intense", "outline", "polished", "inset"].map(k => ({ text: k, k: k, on: !!page.one && !!page.one.diagram && page.one.diagram.style === k, arg: { close: true, run: [["insert.smartArt", { kind: "process" }], ["smartArt.style", { style: k }]] } })); face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => dia.run("smartArt.style", { style: m.k }) }
        Choices { columns: 3; faceH: Theme.px(44); model: ["colorful", "accent1", "accent2", "accent3", "accent1Grad", "accent2Grad"].map(k => ({ tip: k === "colorful" ? "all theme colors" : k.replace("accent", "theme color ").replace("Grad", ", gradient"), k: k, on: !!page.one && !!page.one.diagram && page.one.diagram.colors === k, arg: { close: true, run: [["insert.smartArt", { kind: "process" }], ["smartArt.colors", { colors: k }]] } })); face: Component { Film { shade: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => dia.run("smartArt.colors", { colors: m.k }) }
    }
    Part {
        visible: page.boxes.length > 0 && !(page.one && (page.one.kind === "table" || page.one.kind === "chart"))
        icon: "=fx"
        text: "effects"
        Choices {
            faceH: Theme.px(50)
            columns: 3
            model: [
                { text: "shadow", on: !!page.fx.outerShadow, a: { shadow: "outer" }, arg: page.look({ shadow: "outer" }), z: { shadow: "none" } },
                { text: "glow", on: !!page.fx.glow, a: { glow: { color: page.hexOf(page.one && page.one.fill) || page.app.hues[0] || "#2e6fd8", radius: 12 } }, arg: page.look({ glow: { color: String(Theme.primary), radius: 16 } }), z: { glow: "none" } },
                { text: "inset", on: !!page.fx.innerShadow, a: { shadow: "inner" }, arg: page.look({ shadow: "inner" }), z: { shadow: "none" } },
                { text: "bevel", on: !!page.fx.bevel, a: { bevel: "circle" }, arg: page.look({ bevel: "circle" }), z: { bevel: "none" } },
                { text: "reflection", on: !!page.fx.reflection, a: { reflection: "half" }, arg: page.look({ reflection: "half" }, 0.2), z: { reflection: "none" } },
                { text: "soft edges", on: !!page.fx.softEdge, a: { softEdges: 8 }, arg: page.look({ softEdges: 8 }), z: { softEdges: 0 } }
            ]
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
            onPicked: (i, m) => page.app.go("shape.effects", m.on ? m.z : m.a)
        }
        SlideLine { visible: !!page.fx.glow; name: "glow size"; from: 1; to: 60; step: 1; value: page.fx.glow ? page.fx.glow.radius : 1; format: (v) => Math.round(v) + " pt"; app: page.app; act: (v) => ["shape.effects", { glow: { color: page.hexOf(page.fx.glow) || "#ffffff", radius: v } }] }
        SlideLine { visible: !!page.fx.softEdge; name: "edge size"; from: 1; to: 50; step: 1; value: page.fx.softEdge || 1; format: (v) => Math.round(v) + " pt"; app: page.app; act: (v) => ["shape.effects", { softEdges: v }] }
        Choices {
            list: true
            columns: 2
            model: [
                { text: "unite", icon: "=unite", enabled: page.boxes.length > 1, id: "shape.merge", p: { op: "union" } }, { text: "subtract", icon: "=minusfront", enabled: page.boxes.length > 1, id: "shape.merge", p: { op: "subtract" } },
                { text: "intersect", icon: "=intersect", enabled: page.boxes.length > 1, id: "shape.merge", p: { op: "intersect" } }, { text: "edit points", icon: "=editpath", enabled: page.one !== null && page.one.kind === "shape", id: "shape.editPoints" },
                page.one && page.one.kind === "group" ? { text: "ungroup", icon: "=ungroup", tip: "Ctrl+Shift+G", id: "arrange.ungroup" } : { text: "group", icon: "=group", tip: "Ctrl+G", enabled: page.boxes.length > 1, id: "arrange.group" }, { text: "duplicate", icon: "copy-simple", tip: "Ctrl+D", id: "edit.duplicate" },
                { text: "flip horizontal", icon: "flip-horizontal", enabled: page.turns, id: "arrange.flipHorizontal" }, { text: "flip vertical", icon: "flip-vertical", enabled: page.turns, id: "arrange.flipVertical" }
            ]
            onPicked: (i, m) => page.app.go(m.id, m.p)
        }
    }
    Part {
        id: chart
        readonly property var c: page.one ? page.one.chart || null : null
        property int row: 0
        readonly property var s: c && c.series.length ? c.series[Math.min(row, c.series.length - 1)] : null
        visible: c !== null
        icon: "chart-line"
        text: "chart"
        Choices { columns: 3; faceH: Theme.px(48); model: [["column", "column"], ["bar", "bar"], ["line", "line"], ["area", "area"], ["pie", "pie"], ["doughnut", "doughnut"], ["scatter", "scatter"], ["radar", "radar"]].map(k => ({ text: k[0], draw: ["chart", k[1]], k: k[1], on: !!chart.c && String(chart.c.type).toLowerCase() === k[1] })); onPicked: (i, m) => page.app.go("chart.type", { type: m.k }) }
        Field { id: ct; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Title"; onAccepted: page.app.go("chart.options", { title: text.trim() || null }); onEscaped: page.app.back() }
        Binding { target: ct; property: "text"; value: chart.c ? chart.c.title || "" : ""; when: !ct.input.activeFocus }
        SwitchLine { name: "legend"; on: !!chart.c && !!chart.c.legend; onToggled: (v) => page.app.run("chart.options", { legend: v ? "b" : null }) }
        SwitchLine { name: "data labels"; on: !!chart.c && chart.c.labels === true; onToggled: (v) => page.app.run("chart.options", { dataLabels: v }) }
        SwitchLine { name: "gridlines"; on: !!chart.c && chart.c.grid === true; onToggled: (v) => page.app.run("chart.options", { gridlines: v }) }
        Label { name: "chart data" }
        Choices { visible: !!chart.c && chart.c.series.length > 1; raw: true; columns: 3; model: chart.c ? chart.c.series.map((s, i) => ({ text: s.name || String(i + 1), on: i === chart.row })) : []; onPicked: (i) => chart.row = i }
        Repeater {
            model: chart.c ? Math.min(40, chart.c.categories.length) : 0
            delegate: NumBox {
                required property int index
                name: chart.c ? chart.c.categories[index] || String(index + 1) : ""
                value: chart.s && chart.s.values[index] !== null && chart.s.values[index] !== undefined ? String(+chart.s.values[index].toFixed(6)) : "–"
                onTyped: (n) => { const all = chart.c.series.map(s => ({ name: s.name, values: s.values.slice() })); all[Math.min(chart.row, all.length - 1)].values[index] = n; page.app.run("chart.data", { categories: chart.c.categories, series: all }) }
            }
        }
        Choices { list: true; columns: 1; model: [{ text: "use copied cells", icon: "clipboard", tip: "copy them in Sheets, with names in the first row and column" }]; onPicked: chart.take() }
        function take() {
            const rows = String(office.clipboard().text || "").replace(/\r/g, "").split("\n").filter(l => l.trim().length).map(l => l.split("\t"));
            const num = (t) => { const n = Number(String(t).replace(/[,\s$€£%]/g, "")); return String(t).trim().length && !isNaN(n) ? n : null };
            if (rows.length < 2 || rows[0].length < 2 || rows[1].slice(1).every(t => num(t) === null)) { page.app.say("Copy a table first, with names in its first row and column", "warn"); return }
            page.app.go("chart.data", { categories: rows.slice(1).map(r => r[0]), series: rows[0].slice(1).map((n, i) => ({ name: n, values: rows.slice(1).map(r => num(r[i + 1])) })) });
        }
    }
    Part {
        visible: page.one !== null && page.one.kind === "table"
        icon: "table"
        text: "table"
        Choices {
            list: true
            columns: 2
            model: [["row above", "rows-plus-top", "table.insertRowAbove"], ["row below", "rows-plus-bottom", "table.insertRowBelow"], ["column left", "columns-plus-left", "table.insertColumnLeft"], ["column right", "columns-plus-right", "table.insertColumnRight"], ["delete row", "minus-circle", "table.deleteRow"], ["delete column", "minus-circle", "table.deleteColumn"], ["equal rows", "rows", "table.distributeRows"], ["equal columns", "columns", "table.distributeColumns"]].map(k => ({ text: k[0], icon: k[1], id: k[2] }))
            onPicked: (i, m) => page.app.go(m.id)
        }
        Label { name: "cell color" }
        Inks { none: "none"; current: !page.tb || !page.tb.cell ? "?" : page.app.inkOf(page.tb.cell.fill && page.tb.cell.fill.kind === "none" ? null : page.tb.cell.fill); colors: page.app.hues; onPicked: (c) => page.app.go("table.cellFill", c.length ? { color: c } : { none: true }) }
        Label { name: "cell alignment" }
        Choices { columns: 3; faceH: Theme.px(26); model: ["top", "middle", "bottom"].reduce((l, v) => l.concat(["left", "center", "right"].map(h => ({ tip: v + ", " + h, v: v, h: h, on: !!page.tb && !!page.tb.cell && (page.tb.cell.anchor || "top") === v && (page.tb.cell.align || "left") === h, draw: ["cell", Theme.cap(h), v === "middle" ? "Center" : Theme.cap(v)] }))), []); onPicked: (i, m) => page.app.go("table.cellAlign", { anchor: m.v, align: m.h }) }
        SlideLine { visible: page.tb !== null; name: "width"; app: page.app; from: 12; to: 600; step: 1; value: page.tb ? page.tb.cols[page.cell[1]] || 60 : 60; format: (v) => Math.round(v) + " pt"; act: (v) => ["table.columnWidth", { col: page.cell[1], width: Math.round(v) }] }
        SlideLine { visible: page.tb !== null; name: "height"; app: page.app; from: 8; to: 300; step: 1; value: page.tb ? page.tb.rows[page.cell[0]] || 40 : 40; format: (v) => Math.round(v) + " pt"; act: (v) => ["table.rowHeight", { row: page.cell[0], height: Math.round(v) }] }
        Choices { columns: 2; model: [{ text: "merge cells", enabled: !!page.app.sel.cells && (page.app.sel.cells[0] !== page.app.sel.cells[2] || page.app.sel.cells[1] !== page.app.sel.cells[3]) }, { text: "split cell", tip: "splits a merged cell", enabled: !!page.tb && !!page.tb.cell && page.tb.cell.merged === true }]; onPicked: (i) => { const c = page.app.sel.cells || [0, 0, 0, 0]; i ? page.app.go("table.split", { cell: [c[0], c[1]] }) : page.app.go("table.merge", { from: [c[0], c[1]], to: [c[2], c[3]] }) } }
        Label { name: "cell margins" }
        Choices { columns: 4; model: [["none", "none"], ["narrow", "narrow"], ["normal", "normal"], ["wide", "wide"]].map(k => ({ text: k[0], k: k[1], on: !!page.tb && !!page.tb.cell && String(page.tb.cell.margins || [7.2, 7.2, 3.6, 3.6]) === String({ none: [0, 0, 0, 0], narrow: [3.6, 3.6, 3.6, 3.6], normal: [7.2, 7.2, 3.6, 3.6], wide: [14.4, 14.4, 14.4, 14.4] }[k[1]]) })); onPicked: (i, m) => page.app.go("table.cellMargins", { preset: m.k }) }
        Label { name: "borders" }
        Choices { columns: 4; faceH: Theme.px(30); model: [["all", "all"], ["outside", "outside"], ["inside", "inside"], ["none", "none"], ["top", "top"], ["bottom", "bottom"], ["left", "left"], ["right", "right"]].map(k => ({ tip: k[0], k: k[1], draw: ["borders", k[1]], on: !!page.tb && page.tb.lines === k[1] })); onPicked: (i, m) => page.app.go("table.borders", { which: m.k }) }
        Label { name: "table options" }
        Repeater { model: [["header row", "headerRow"], ["total row", "totalRow"], ["first column", "firstColumn"], ["last column", "lastColumn"], ["banded rows", "bandedRows"], ["banded columns", "bandedColumns"]]; delegate: SwitchLine { required property var modelData; name: modelData[0]; on: page.tb !== null && page.tb[modelData[1]] === true; onToggled: (v) => page.app.run("table.options", { [modelData[1]]: v }) } }
        Label { name: "table style" }
        Choices { columns: 2; faceH: Theme.px(56); model: [["none", "none"], ["grid", "grid"], ["light", "light1-accent1"], ["accent 1", "medium2-accent1"], ["accent 2", "medium2-accent2"], ["dark", "dark1-tx1"]].map(k => ({ text: k[0], k: k[1], on: !!page.tb && (page.tb.style || "none") === k[1], draw: ["table", page.looks[k[1]]] })); onPicked: (i, m) => page.app.go("table.style", { style: m.k }) }
    }
    Part {
        icon: "stack"
        text: "objects"
        Txt { visible: !(office.state.objects || []).length; text: "No objects on this slide"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: office.state.objects || []
            delegate: ListRow {
                id: r
                required property var modelData
                on: page.boxes.some(b => b.id === modelData.id)
                indent: Math.min(4, modelData.level) * Theme.px(12)
                icon: page.icons[modelData.kind] || "shapes"
                text: page.app.nameOf(modelData.id)
                sub: modelData.kind === "group" ? "group" : modelData.locked ? "locked" : modelData.hidden ? "hidden" : ""
                ink: modelData.hidden ? Theme.textFaint : Theme.textPrimary
                onClicked: (m) => { const ids = page.boxes.map(b => b.id), had = ids.indexOf(modelData.id) >= 0, more = m && (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)); page.app.go("edit.select", { ids: !more ? [modelData.id] : had ? ids.filter(i => i !== modelData.id) : ids.concat([modelData.id]) }) }
                tools: [
                    SmallButton { icon: r.modelData.hidden ? "eye-slash" : "eye"; tip: r.modelData.hidden ? "show" : "hide"; onClicked: page.app.run("shape.visible", { visible: r.modelData.hidden, ids: [r.modelData.id] }) },
                    SmallButton { icon: r.modelData.locked ? "lock" : "lock-open"; tip: r.modelData.locked ? "unlock" : "lock"; onClicked: page.app.run("shape.lock", { locked: !r.modelData.locked, ids: [r.modelData.id] }) }
                ]
            }
        }
    }
    Part {
        visible: page.one !== null
        icon: "tag"
        text: "name & alt text"
        Field { id: nm; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Name"; onAccepted: page.app.go("shape.rename", { id: page.one.id, name: text.trim() }); onEscaped: page.app.back() }
        Binding { target: nm; property: "text"; value: page.one ? page.app.nameOf(page.one.id) : ""; when: !nm.input.activeFocus }
        Field { id: alt; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Alt text"; onAccepted: page.app.go("shape.altText", { text: text.trim() }); onEscaped: page.app.back() }
        Binding { target: alt; property: "text"; value: page.one ? page.one.alt || "" : ""; when: !alt.input.activeFocus }
    }
}
