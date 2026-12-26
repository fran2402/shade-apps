import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var s: office.state.section || ({ pageW: 612, pageH: 792, columns: { count: 1, space: 36 } })
    readonly property bool metric: Qt.locale().measurementSystem === Locale.MetricSystem
    readonly property real unit: metric ? 72 / 2.54 : 72
    function len(pt) { return +(pt / unit).toFixed(2) + (metric ? " cm" : "″") }
    readonly property var sizes: [["A4", 595.3, 841.9], ["A5", 419.5, 595.3], ["Letter", 612, 792], ["Legal", 612, 1008]]
    function is(w, h) { const a = Math.min(s.pageW, s.pageH), b = Math.max(s.pageW, s.pageH); return Math.abs(a - w) < 1.5 && Math.abs(b - h) < 1.5 }
    readonly property var presets: ({ normal: [72, 72], narrow: [36, 36], moderate: [72, 54], wide: [72, 144] })
    function apart(k) { const [v, h] = presets[k], near = (a, b) => Math.abs(Math.abs(a) - b) < 0.6; return near(s.marginTop, v) && near(s.marginBottom, v) && near(s.marginLeft, h) && near(s.marginRight, h) }
    Part {
        icon: "file"
        text: "paper size"
        context: page.len(page.s.pageW) + " × " + page.len(page.s.pageH)
        Choices { columns: 4; raw: true; faceH: Theme.px(52); model: page.sizes.map(k => ({ text: k[0], on: page.is(k[1], k[2]), k: k[0], draw: ["paper", page.s.landscape ? k[2] / k[1] : k[1] / k[2]] })); onPicked: (i, m) => page.app.run("layout.size", { name: m.k }) }
        Choices { columns: 2; faceH: Theme.px(52); model: [{ text: "portrait", on: !page.s.landscape, k: "portrait", draw: ["paper", 0.72] }, { text: "landscape", on: page.s.landscape === true, k: "landscape", draw: ["paper", 1.4, 3] }]; onPicked: (i, m) => page.app.run("layout.orientation", { value: m.k }) }
        Pairs { model: [{ name: "W", value: page.len(page.s.pageW) }, { name: "H", value: page.len(page.s.pageH) }]; onTyped: (i, v) => page.app.run("layout.size", i ? { width: page.s.pageW, height: v * page.unit } : { width: v * page.unit, height: page.s.pageH }) }
    }
    Part {
        icon: "frame-corners"
        text: "margins"
        PageBox { app: page.app; s: page.s; len: page.len; unit: page.unit }
        Choices { columns: 4; faceH: Theme.px(52); model: [["normal", "normal", 0.17, 0.12], ["narrow", "narrow", 0.07, 0.06], ["medium", "moderate", 0.12, 0.12], ["wide", "wide", 0.27, 0.12]].map(k => ({ text: k[0], k: k[1], draw: ["margins", k[2], k[3]], on: page.apart(k[1]) })); onPicked: (i, m) => page.app.run("layout.margins", { preset: m.k }) }
    }
    Part {
        icon: "columns"
        text: "columns"
        Choices { columns: 4; faceH: Theme.px(52); model: [1, 2, 3, 4].map(n => ({ tip: n === 1 ? "one column" : n + " columns", draw: ["columns", n], on: page.s.columns.count === n, n: n })); onPicked: (i, m) => page.app.run("layout.columns", { count: m.n }) }
        SlideLine { visible: page.s.columns.count > 1; name: "spacing"; app: page.app; from: 0; to: 108; step: 3; value: page.s.columns.space; format: (v) => page.len(v); parse: (n) => n.length ? n[0] * page.unit : NaN; act: (v) => ["layout.columns", { count: page.s.columns.count, space: v }] }
    }
    Part {
        icon: "hash"
        text: "header & footer"
        Choices {
            list: true; columns: 1
            model: [{ text: "edit header", icon: "arrow-line-up", tip: "or double-click the top margin", id: "insert.editHeader", p: {} }, { text: "edit footer", icon: "arrow-line-down", id: "insert.editFooter", p: {} },
                    { text: "page numbers", icon: "hash", id: "insert.pageNumber", p: { position: "bottom", align: "center" } }]
            onPicked: (i, m) => { page.app.run(m.id, m.p); page.app.back() }
        }
        SwitchLine { name: "different odd & even pages"; on: page.app.doc.oddEven === true; onToggled: (v) => page.app.run("layout.differentOddEven", { value: v }) }
        SwitchLine { name: "different first page"; on: page.s.titlePage === true; onToggled: page.app.run("layout.differentFirstPage", {}) }
    }
    Part {
        fold: true
        icon: "number-circle-one"
        text: "page numbering"
        Choices { columns: 5; raw: true; model: [["1", "decimal"], ["i", "lowerRoman"], ["I", "upperRoman"], ["a", "lowerLetter"], ["A", "upperLetter"]].map(k => ({ text: k[0], k: k[1], on: page.s.pageNumFormat === k[1] })); onPicked: (i, m) => page.app.run("layout.pageNumberFormat", { format: m.k }) }
        Choices { columns: 3; model: [["left", "text-align-left"], ["center", "text-align-center"], ["right", "text-align-right"]].map(k => ({ icon: k[1], tip: "bottom " + k[0], k: k[0], on: String(page.s.numberAt || "") === k[0] })); onPicked: (i, m) => { page.app.run("insert.pageNumber", { position: "bottom", align: m.k }); page.app.back() } }
        SwitchLine { name: "continue numbering"; on: page.s.pageNumStart === null; onToggled: (v) => page.app.run("layout.pageNumberFormat", { start: v ? null : 1 }) }
        NumBox { visible: page.s.pageNumStart !== null; name: "start at"; value: String(page.s.pageNumStart); onTyped: (n) => page.app.run("layout.pageNumberFormat", { start: Math.max(0, Math.round(n)) }) }
    }
    Part {
        id: edge
        fold: true
        icon: "square"
        text: "page border"
        readonly property var b: page.s.pageBorders && (page.s.pageBorders.top || page.s.pageBorders.left) || null
        readonly property string kind: b ? String(b.style) : "none"
        function put(p) { return ["design.pageBorders", Object.assign({ kind: "box", style: kind === "none" ? "single" : kind, width: b ? b.width : 1, color: b && b.color ? page.app.hex(b.color).slice(1) || "1F1F1B" : "1F1F1B" }, p)] }
        Choices { columns: 3; faceH: Theme.px(56); model: [["none", "none"], ["single", "single"], ["double", "double"], ["thick", "thick"], ["dashed", "dashed"], ["dotted", "dotted"]].map(k => ({ text: k[0], k: k[1], draw: ["frame", k[1]], on: edge.kind === k[1] })); onPicked: (i, m) => { const a = edge.put(m.k === "none" ? { kind: "none" } : { style: m.k }); page.app.run(a[0], a[1]) } }
        SlideLine { visible: edge.b !== null; name: "thickness"; app: page.app; from: 0.25; to: 6; step: 0.25; value: edge.b ? edge.b.width : 1; format: (v) => +v.toFixed(2) + " pt"; act: (v) => edge.put({ width: v }) }
        Inks { visible: edge.b !== null; current: edge.b && edge.b.color ? page.app.hex(edge.b.color) : ""; onPicked: (c) => { const a = edge.put({ color: c.slice(1) }); page.app.run(a[0], a[1]) } }
    }
    Part {
        id: behind
        fold: true
        icon: "drop-half"
        text: "watermark"
        readonly property var w: page.app.doc.watermark || null
        function put(p) { page.app.run("design.watermark", Object.assign({ text: w ? w.text : "DRAFT", diagonal: w ? w.diagonal : true, color: w ? w.color : "C8C8C0" }, p)) }
        Choices { columns: 2; raw: true; model: ["DRAFT", "COPY", "CONFIDENTIAL", "SAMPLE"].map(t => ({ text: t, on: behind.w !== null && behind.w.text === t })); onPicked: (i, m) => behind.put({ text: m.text }) }
        Field { id: mark; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Custom text"; onAccepted: if (text.trim().length) { behind.put({ text: text.trim() }); page.app.back() } onEscaped: page.app.back() }
        SwitchLine { visible: behind.w !== null; name: "diagonal"; on: behind.w !== null && behind.w.diagonal; onToggled: (v) => behind.put({ diagonal: v }) }
        Inks { visible: behind.w !== null; colors: ["#c8c8c0", "#d9e0c0", "#c4dbd6", "#c6d8e0", "#dccbd6", "#edc9bb"]; current: behind.w ? "#" + String(behind.w.color).toLowerCase() : ""; onPicked: (c) => behind.put({ color: c.slice(1) }) }
        Choices { visible: behind.w !== null; list: true; columns: 1; model: [{ text: "remove watermark", icon: "trash" }]; onPicked: page.app.run("design.watermark", { remove: true }) }
    }
    Part {
        fold: true
        icon: "align-center-vertical"
        text: "vertical alignment"
        Choices { columns: 4; faceH: Theme.px(52); model: [["top", "top"], ["middle", "center"], ["justified", "justify"], ["bottom", "bottom"]].map(k => ({ text: k[0], k: k[1], draw: ["stand", k[1]], on: String(page.s.valign).toLowerCase() === k[1] })); onPicked: (i, m) => page.app.run("layout.verticalAlign", { value: m.k }) }
    }
    Part {
        icon: "split-vertical"
        text: "breaks"
        Choices { columns: 2; faceH: Theme.px(48); model: [["page", "page"], ["column", "column"], ["new section", "nextPage"], ["continuous section", "continuous"]].map(k => ({ text: k[0], k: k[1], draw: ["break", k[1]] })); onPicked: (i, m) => { page.app.run("layout.break", { kind: m.k }); page.app.back() } }
    }
    Part {
        icon: "=compositionhyphenation"
        text: "line numbers & hyphens"
        SwitchLine { name: "hyphenation"; on: page.app.doc.hyphens === true; onToggled: (v) => page.app.run("layout.hyphenation", { value: v }) }
        SwitchLine { name: "line numbers"; on: !!page.s.lineNumbers; onToggled: (v) => page.app.run("layout.lineNumbers", { value: v ? "continuous" : "none" }) }
        SlideLine { visible: !!page.s.lineNumbers; name: "show every"; app: page.app; from: 1; to: 20; step: 1; value: page.s.lineNumbers ? page.s.lineNumbers.countBy || 1 : 1; format: (v) => Math.round(v) === 1 ? "line" : Math.round(v) + " lines"; act: (v) => ["layout.lineNumbers", { value: "continuous", countBy: Math.round(v) }] }
    }
}
