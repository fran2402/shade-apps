import QtQuick
import Shade
import ShadeOffice

// How the paragraph stands: its edges, the room around it, whether it is in a list.
PanelPage {
    id: page
    required property var app
    readonly property var l: app.look
    readonly property var line: l.line || ({ rule: "multiple", value: 1 })
    function pt(v) { return +(v || 0).toFixed(1) + " pt" }
    // which of the lists below it is in, and which lines it has
    readonly property string kind: { const n = l.levels; if (!l.list || !n || !n.length) return ""; const [f, t] = n[0]; if (f === "bullet") return f; if (n[1] && n[1][1].indexOf("%1") >= 0) return "levels"; return f + " " + t.slice(-1) }
    readonly property string edged: { const b = l.borders || {}, k = ["top", "left", "bottom", "right"].filter(x => b[x]); return k.length === 4 ? "outside" : k.length === 1 ? k[0] : k.length ? "" : b.between ? "inside" : "none" }
    function para(p) { return app.paraCommand(p) }
    function go(id, p) { app.run(id, p || {}); app.back() }
    Part {
        icon: "paragraph"
        text: "paragraph"
        Choices {
            columns: 4
            model: [["left", "text-align-left", "align left"], ["center", "text-align-center", "center"], ["right", "text-align-right", "align right"], ["justify", "text-align-justify", "justify"]].map(a => ({ icon: a[1], tip: a[2], on: page.l.align === a[0], v: a[0] }))
            onPicked: (i, m) => { page.app.setPara({ align: m.v }); page.app.back() }
        }
        SlideLine { visible: page.line.rule !== "exactly"; name: "line spacing"; looks: "lines"; app: page.app; from: 0.8; to: 3; step: 0.05; value: page.line.rule === "multiple" ? page.line.value : 1; format: (v) => +v.toFixed(2) + " ×"; act: (v) => ["para.lineSpacing", { value: +v.toFixed(2) }] }
        SlideLine { visible: page.line.rule === "exactly"; name: "line spacing"; looks: "lines"; app: page.app; from: 6; to: 60; step: 0.5; value: page.line.value; format: (v) => page.pt(v); act: (v) => ["para.lineSpacing", { exactly: +v.toFixed(1) }] }
        SwitchLine { name: "exact line height"; on: page.line.rule === "exactly"; onToggled: (v) => page.app.run("para.lineSpacing", v ? { exactly: Math.round((page.app.fmt.size || 12) * 1.25) } : { value: 1.15 }) }
        Label { name: "spacing & indents" }
        SlideLine { name: "before"; app: page.app; from: 0; to: 48; step: 1; value: page.l.before || 0; format: (v) => page.pt(v); act: (v) => page.para({ spaceBefore: v }) }
        SlideLine { name: "after"; app: page.app; from: 0; to: 48; step: 1; value: page.l.after || 0; format: (v) => page.pt(v); act: (v) => page.para({ spaceAfter: v }) }
        SlideLine { name: "left indent"; app: page.app; from: 0; to: 216; step: 3; value: page.l.left || 0; format: (v) => page.pt(v); act: (v) => page.para({ indentLeft: v }) }
        SlideLine { name: "right indent"; app: page.app; from: 0; to: 216; step: 3; value: page.l.right || 0; format: (v) => page.pt(v); act: (v) => page.para({ indentRight: v }) }
        SlideLine { name: "first line"; app: page.app; from: -72; to: 72; step: 3; bipolar: true; value: page.l.first || 0; format: (v) => page.pt(v); act: (v) => page.para({ indentFirst: v }) }
    }
    Part {
        icon: "list-bullets"
        text: "list"
        context: page.l.list ? "active" : ""
        Choices {
            columns: 3
            faceH: Theme.px(50)
            model: [
                { draw: ["list", "•", "•", "•"], tip: "bullets", on: page.kind === "bullet", id: "para.bullets", p: {} }, { draw: ["list", "1.", "2.", "3."], tip: "numbers", on: page.kind === "decimal .", id: "para.numbering", p: { kind: "numbered" } },
                { draw: ["list", "1)", "2)", "3)"], tip: "numbers with parentheses", on: page.kind === "decimal )", id: "para.numbering", p: { kind: "numberedParen" } }, { draw: ["list", "a)", "b)", "c)"], tip: "lowercase letters", on: page.kind === "lowerLetter )", id: "para.numbering", p: { kind: "lowerLetter" } },
                { draw: ["list", "A.", "B.", "C."], tip: "uppercase letters", on: page.kind === "upperLetter .", id: "para.numbering", p: { kind: "upperLetter" } }, { draw: ["list", "i.", "ii.", "iii."], tip: "Roman numerals", on: page.kind === "lowerRoman .", id: "para.numbering", p: { kind: "lowerRoman" } },
                { draw: ["list", "1", "1.1", "1.1.1", [0, 1, 2]], tip: "multilevel list", on: page.kind === "levels", id: "para.multilevel", p: { kind: "legal" } }, { draw: ["list", "I.", "A.", "1.", [0, 1, 2]], tip: "outline", on: page.kind === "upperRoman .", id: "para.numbering", p: { kind: "outline" } }
            ]
            onPicked: (i, m) => page.go(m.id, m.p)
        }
        Choices {
            flat: true
            columns: 5
            model: [
                { icon: "text-outdent", tip: "decrease list level (Shift+Tab)", id: "para.promote", enabled: page.l.list === true && page.l.level > 0 }, { icon: "text-indent", tip: "increase list level", id: "para.demote", enabled: page.l.list === true },
                { icon: "arrow-counter-clockwise", tip: "restart numbering", id: "para.restartNumbering", enabled: page.l.list === true && page.l.numbered === true },
                { icon: "caret-left", tip: "decrease indent", id: "para.outdent" }, { icon: "caret-right", tip: "increase indent", id: "para.indent" }
            ]
            onPicked: (i, m) => page.go(m.id)
        }
    }
    Part {
        icon: "square-half"
        text: "borders"
        Choices {
            columns: 3
            faceH: Theme.px(40)
            model: [["none", "none"], ["bottom", "bottom"], ["top", "top"], ["left", "left"], ["outside", "outside"], ["inside", "inside"]].map(k => ({ text: k[0], draw: ["borders", k[1], k[1] === "inside" ? 2 : 1], k: k[1], on: page.edged === k[1] }))
            onPicked: (i, m) => page.go("para.borders", { kind: m.k })
        }
    }
    Part {
        fold: true
        icon: "paint-bucket"
        text: "shading"
        Inks { none: "none"; current: page.l.shading ? page.app.hex(page.l.shading) : ""; colors: ["#eef2e2", "#e7f0f2", "#e1e4f0", "#f3e9ee", "#f6ece1", "#f3dcd2", "#e9e9e6"]; onPicked: (c) => page.go("para.shading", { color: c.length ? c.slice(1) : null, paragraph: true }) }
    }
    Part {
        id: stops
        fold: true
        icon: "text-indent"
        text: "tab stops"
        context: (page.l.tabs || []).length ? String(page.l.tabs.length) : ""
        property string side: "left"
        property string lead: "none"
        readonly property real unit: Qt.locale().measurementSystem === Locale.MetricSystem ? 72 / 2.54 : 72
        function len(pt) { return +(pt / unit).toFixed(2) + (unit === 72 ? "″" : " cm") }
        Repeater { model: page.l.tabs || []; delegate: ListRow { required property var modelData; still: true; icon: "text-indent"; text: stops.len(modelData.pos); sub: String(modelData.align) + (modelData.leader && String(modelData.leader).toLowerCase() !== "none" ? ", " + String(modelData.leader).toLowerCase() : ""); tools: SmallButton { icon: "trash"; tip: "delete tab stop"; onClicked: page.go("para.tabs", { clear: [modelData.pos] }) } } }
        Choices { columns: 5; faceH: Theme.px(34); model: [["left", "left"], ["center", "center"], ["right", "right"], ["decimal", "decimal"], ["bar", "bar"]].map(k => ({ tip: k[1], k: k[0], draw: ["tab", k[0]], on: stops.side === k[0] })); onPicked: (i, m) => stops.side = m.k }
        Choices { columns: 4; faceH: Theme.px(26); model: [["none", "no leader"], ["dot", "dot leader"], ["hyphen", "dash leader"], ["underscore", "line leader"]].map(k => ({ tip: k[1], k: k[0], draw: ["lead", k[0]], on: stops.lead === k[0] })); onPicked: (i, m) => stops.lead = m.k }
        NumBox { name: "add at"; value: "–"; onTyped: (n) => { if (n > 0) page.go("para.tabs", { set: [{ pos: n * stops.unit, align: stops.side, leader: stops.lead }] }) } }
        Choices { visible: (page.l.tabs || []).length > 0; list: true; columns: 1; model: [{ text: "clear all tab stops", icon: "eraser" }]; onPicked: page.go("para.tabs", { clearAll: true }) }
    }
    Part {
        fold: true
        icon: "text-t"
        text: "drop cap"
        Choices { columns: 3; faceH: Theme.px(44); model: [["none", "none"], ["dropped", "dropped"], ["in margin", "margin"]].map(k => ({ text: k[0], k: k[1], draw: ["drop", k[1]], on: (page.l.dropCap > 1 ? page.l.dropMargin ? "margin" : "dropped" : "none") === k[1] })); onPicked: (i, m) => page.go("insert.dropCap", m.k === "none" ? { position: "none" } : { position: m.k, lines: page.l.dropCap > 1 ? page.l.dropCap : 3 }) }
        SlideLine { visible: page.l.dropCap > 1; name: "height"; app: page.app; from: 2; to: 10; step: 1; value: page.l.dropCap || 3; format: (v) => String(Math.round(v)); act: (v) => ["insert.dropCap", { position: page.l.dropMargin ? "margin" : "dropped", lines: Math.round(v) }] }
    }
    Part {
        fold: true
        icon: "sort-ascending"
        text: "sort"
        Choices { columns: 2; faceH: Theme.px(44); model: [{ text: "A to Z", draw: ["sort", "up"], d: false }, { text: "Z to A", draw: ["sort", "down"], d: true }]; onPicked: (i, m) => page.go("para.sort", { descending: m.d }) }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Sorts the selected paragraphs alphabetically"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    }
    Part {
        icon: "files"
        text: "pagination"
        SwitchLine { name: "keep with next"; on: page.l.keepNext === true; onToggled: (v) => page.app.run("para.keepNext", { value: v }) }
        SwitchLine { name: "keep lines together"; on: page.l.keepLines === true; onToggled: (v) => page.app.run("para.keepLines", { value: v }) }
        SwitchLine { name: "prevent single lines"; on: page.l.widow === true; onToggled: (v) => page.app.run("para.widowControl", { value: v }) }
        SwitchLine { name: "right-to-left text"; on: page.l.rtl === true; onToggled: (v) => page.app.run("para.rtl", { value: v }) }
        SwitchLine { name: "page break before"; on: page.l.pageBreak === true; onToggled: (v) => page.app.run("para.pageBreakBefore", { value: v }) }
    }
}
