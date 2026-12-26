import QtQuick
import Shade
import ShadeOffice

// The cells themselves: letters, where they stand, lines around, how large.
PanelPage {
    id: page
    required property var app
    readonly property var l: app.look
    function go(id, p) { app.run(id, p || {}); app.back() }
    Formula { app: page.app }
    Part {
        icon: "text-aa"
        text: "font"
        context: page.l.font || ""
        Choices {
            flat: true
            columns: 6
            model: [
                { icon: "text-b", tip: "bold (Ctrl+B)", on: page.l.bold === true, id: "home.bold" }, { icon: "text-italic", tip: "italic (Ctrl+I)", on: page.l.italic === true, id: "home.italic" },
                { icon: "text-underline", tip: "underline (Ctrl+U)", on: page.l.underline === true, id: "home.underline" }, { icon: "text-strikethrough", tip: "strikethrough (Ctrl+Shift+X)", on: page.l.strike === true, id: "home.strikethrough" },
                { icon: "text-superscript", tip: "superscript", on: page.l.sup === true, id: "home.superscript" }, { icon: "text-subscript", tip: "subscript", on: page.l.sub === true, id: "home.subscript" }
            ]
            onPicked: (i, m) => page.go(m.id)
        }
        FontField { app: page.app; current: page.l.font || ""; onUse: (f) => page.go("home.fontName", { name: f }) }
        SizeLine { app: page.app; size: page.l.size || 11; face: page.l.font || Theme.font; set: (pt) => ["home.fontSize", { size: pt }] }
        SlideLine { name: "rotation"; looks: "turn"; app: page.app; from: -90; to: 90; step: 5; resetTo: 0; value: -(page.l.rotation || 0); format: (v) => Math.round(-v) + "°"; parse: (n) => n.length ? -n[0] : NaN; act: (v) => ["home.orientation", { angle: Math.round(-v) }] }
    }
    Part {
        icon: "align-left"
        text: "alignment"
        Choices {
            columns: 3
            faceH: Theme.px(34)
            model: [0, 1, 2, 3, 4, 5, 6, 7, 8].map(i => [["Top", "Center", "Bottom"][Math.floor(i / 3)], ["Left", "Center", "Right"][i % 3]]).map(([v, h]) => ({ draw: ["cell", h, v], tip: (v === "Center" ? "middle" : v.toLowerCase()) + ", " + h.toLowerCase(), h: h, v: v, on: (page.l.h === "General" ? (page.app.sel.number ? "Right" : "Left") : page.l.h) === h && page.l.v === v }))
            onPicked: (i, m) => { if (page.l.h !== m.h) page.app.run("home.align" + m.h); if (page.l.v !== m.v) page.app.run("home.align" + (m.v === "Center" ? "Middle" : m.v)); page.app.back() }
        }
        SwitchLine { name: "shrink to fit"; on: page.l.shrink === true; onToggled: (v) => page.app.run("home.shrinkToFit", { on: v }) }
        SwitchLine { name: "wrap text"; on: page.l.wrap === true; onToggled: page.app.run("home.wrapText") }
        Choices {
            columns: 2
            model: [{ text: "merge & center", id: "home.mergeCenter", enabled: page.app.sel.many === true, on: page.app.sel.merged === true }, { text: "unmerge", id: "home.unmergeCells", enabled: page.app.sel.merged === true }, { text: "merge across", id: "home.mergeAcross", enabled: page.app.sel.many === true }, { text: "decrease indent", id: "home.decreaseIndent", enabled: page.l.indent > 0 }, { text: "increase indent", id: "home.increaseIndent" }]
            onPicked: (i, m) => page.go(m.id)
        }
    }
    Part {
        icon: "bounding-box"
        text: "borders"
        Choices {
            columns: 3
            faceH: Theme.px(40)
            model: [["all", "all"], ["outside", "outside"], ["none", "none"], ["bottom", "bottom"], ["top", "top"], ["double", "doubleBottom", "double"]].map(k => ({ text: k[0], k: k[1], draw: ["borders", k[2] || k[1], 3], on: page.l.lines === k[1] || page.l.lines === "all" && k[1] === "outside" && !page.app.sel.many }))
            onPicked: (i, m) => page.go("home.borders", { preset: m.k })
        }
    }
    Part {
        icon: "arrows-out-line-horizontal"
        text: "row & column size"
        context: page.app.sel.many ? "" : page.app.sel.cell
        SlideLine { name: "column width"; app: page.app; from: 8; to: 400; step: 1; value: page.app.sel.width || 64; format: (v) => String(Math.round(v)); act: (v) => ["home.columnWidth", { width: v }] }
        SlideLine { name: "row height"; app: page.app; from: 8; to: 160; step: 1; value: page.app.sel.height || 20; format: (v) => String(Math.round(v)); act: (v) => ["home.rowHeight", { height: v }] }
        Choices { columns: 2; model: [{ text: "autofit width", id: "home.autofitColumnWidth" }, { text: "autofit height", id: "home.autofitRowHeight" }]; onPicked: (i, m) => page.go(m.id) }
    }
    Part {
        icon: "=graphicstyle"
        text: "cell styles"
        Choices {
            columns: 3
            faceH: Theme.px(34)
            property var looks: ({})
            Component.onCompleted: office.ask("looks", {}, (v) => { if (v) looks = v.cell })
            model: [["normal", "Normal"], ["title", "Title"], ["heading", "Heading 1"], ["heading 2", "Heading 2"], ["total", "Total"], ["note", "Explanatory Text"], ["good", "Good"], ["bad", "Bad"], ["neutral", "Neutral"], ["input", "Input"], ["output", "Output"], ["check", "Check Cell"]].map(k => ({ text: k[0], k: k[1], quiet: ["Title", "Heading 1", "Heading 2", "Total", "Explanatory Text"].indexOf(k[1]) >= 0, look: looks[k[1]] || {}, on: page.l.style === k[1] }))
            face: Component {
                Rectangle {
                    readonly property var it: parent
                    readonly property var k: it.m.look
                    readonly property color ground: k.fill ? page.app.sheet.shade(k.fill) : Theme.solidRaised
                    readonly property color ink: page.app.sheet.readable(k.ink && k.ink !== "#000000" && !it.m.quiet ? k.ink : it.m.k === "Explanatory Text" ? Theme.textMuted : Theme.textPrimary, ground, Theme.textPrimary)
                    anchors.fill: parent; anchors.margins: 1
                    radius: Theme.rControl
                    color: k.fill ? ground : "transparent"
                    Text { id: t; anchors.centerIn: parent; text: "12.5"; color: parent.ink; font.family: page.l.font || Theme.font; font.pixelSize: Theme.px(Math.max(11, Math.min(18, parent.k.size || 11))); font.weight: parent.k.bold ? Font.Bold : Font.Normal; font.italic: parent.k.italic === true }
                    Rectangle { visible: !!parent.k.under && !parent.k.fill; x: Theme.px(10); width: parent.width - 2 * x; y: parent.height - Theme.px(5); height: 1; color: Theme.textMuted }
                    // its own color in the sheet
                    Rectangle { visible: it.m.quiet === true && !!parent.k.ink && parent.k.ink !== "#000000"; x: parent.width - width - Theme.px(6); y: Theme.px(6); width: Theme.px(7); height: width; radius: width / 2; color: parent.k.ink || "transparent"; border.width: 1; border.color: Theme.soft(Theme.textPrimary, 0.35) }
                }
            }
            onPicked: (i, m) => page.go("home.cellStyle", { name: m.k })
        }
        Choices { list: true; columns: 1; model: [{ text: "clear formatting", icon: "eraser" }]; onPicked: page.go("edit.clearFormats") }
    }
}
