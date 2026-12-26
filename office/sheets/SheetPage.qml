import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    function go(id, p) { app.run(id, p || {}); app.back() }
    readonly property var w: page.app.sheet.shown
    readonly property var froze: app.sel.freeze || [0, 0]
    // where it is held when that is neither the first row nor the first column alone
    readonly property string both: { const [r, c] = froze; if (!r && !c || r === 1 && !c || !r && c === 1) return ""; let n = c + 1, t = ""; while (n > 0) { t = String.fromCharCode(65 + (n - 1) % 26) + t; n = Math.floor((n - 1) / 26) } return t + (r + 1) }
    readonly property var prints: app.sel.print || ({ margins: [] })
    function apart(k) { const w = { narrow: [0.25, 0.25, 0.75, 0.75], normal: [0.7, 0.7, 0.75, 0.75], wide: [1, 1, 1, 1] }[k]; return prints.margins.length > 3 && w.every((x, i) => Math.abs(prints.margins[i] - x) < 0.01) }
    Formula { app: page.app }
    Part {
        icon: "eye"
        text: "view"
        SwitchLine { name: "gridlines"; on: page.w.lines !== false; onToggled: (v) => page.app.run("view.gridlines", { on: v }) }
        SwitchLine { name: "row & column headings"; on: page.w.headings !== false; onToggled: (v) => page.app.run("view.headings", { on: v }) }
        SwitchLine { name: "show zeros"; on: !page.app.sel.view || page.app.sel.view.zeros; onToggled: (v) => page.app.run("view.showZeros", { on: v }) }
        Label { name: "tab color" }
        Inks { none: "none"; current: page.app.sel.tab ? String(page.app.sel.tab).slice(0, 7).toLowerCase() : ""; colors: ["#b4c96a", "#6fbf9f", "#6fb3c9", "#93a0e0", "#d08fb8", "#e08a6a", "#d9b35a"]; onPicked: (c) => page.go("sheet.tabColor", { color: c || "none" }) }
        SlideLine { name: "zoom"; from: 40; to: 300; step: 5; value: Math.round(page.app.sheet.chosen * 100); format: (v) => Math.round(v) + "%"; onMoved: (v) => page.app.sheet.zoomBy(v / 100 / page.app.sheet.chosen) }
    }
    Part {
        icon: "push-pin"
        text: "freeze panes"
        Choices {
            columns: 4
            faceH: Theme.px(40)
            model: [{ text: "none", tip: "no frozen panes", draw: ["freeze", "none"], id: "view.unfreezePanes", on: !page.froze[0] && !page.froze[1], enabled: page.froze[0] + page.froze[1] > 0 }, { text: "row 1", tip: "freeze the first row", draw: ["freeze", "row"], id: "view.freezeTopRow", on: page.froze[0] === 1 && !page.froze[1] }, { text: "column A", tip: "freeze the first column", draw: ["freeze", "column"], id: "view.freezeFirstColumn", on: !page.froze[0] && page.froze[1] === 1 }, { text: page.both ? "at " + page.both : "at " + page.app.sel.cell, tip: page.both ? "freeze everything above and left of " + page.both : "freeze everything above and left of " + page.app.sel.cell, on: page.both.length > 0, draw: ["freeze", "both"], id: "view.freezePanes", p: { cell: page.app.sel.cell } }].concat(page.both && page.both !== page.app.sel.cell ? [{ text: "at " + page.app.sel.cell, tip: "freeze everything above and left of " + page.app.sel.cell, draw: ["freeze", "both"], id: "view.freezePanes", p: { cell: page.app.sel.cell } }] : [])
            onPicked: (i, m) => page.go(m.id, m.p)
        }
    }
    Part {
        icon: "printer"
        text: "page setup"
        Choices { columns: 2; faceH: Theme.px(48); model: [{ text: "portrait", k: "portrait", draw: ["paper", 0.72], on: page.prints.sideways === false }, { text: "landscape", k: "landscape", draw: ["paper", 1.4, 3], on: page.prints.sideways === true }]; onPicked: (i, m) => page.go("pageLayout.orientation", { orientation: m.k }) }
        Choices { columns: 3; raw: true; model: ["A4", "A3", "Letter"].map(t => ({ text: t, on: page.prints.paper === t })); onPicked: (i, m) => page.go("pageLayout.size", { paper: m.text }) }
        Choices { columns: 3; faceH: Theme.px(48); model: [{ text: "narrow", k: "narrow", draw: ["margins", 0.07, 0.07] }, { text: "normal", k: "normal", draw: ["margins", 0.14, 0.12] }, { text: "wide", k: "wide", draw: ["margins", 0.24, 0.17] }].map(m => Object.assign({ tip: m.text + " margins", on: page.apart(m.k) }, m)); onPicked: (i, m) => page.go("pageLayout.margins", { preset: m.k }) }
        SwitchLine { name: "fit to one page wide"; on: !!page.prints.fit && page.prints.fit[0] === 1; onToggled: (v) => page.app.run("pageLayout.scaleToFit", v ? { width: 1, height: 0 } : { scale: 100 }) }
        Choices {
            list: true
            columns: 1
            model: [
                { text: "set print area to selection", icon: "selection", enabled: page.app.sel.many === true, run: () => page.go("pageLayout.printArea", { range: page.app.sel.range }) },
                { text: "print…", icon: "printer", tip: "Ctrl+P", run: () => page.app.printOut() }
            ]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        id: more
        fold: true
        icon: "article"
        text: "print options"
        SwitchLine { name: "print gridlines"; on: page.prints.gridlines === true; onToggled: (v) => page.app.run("pageLayout.printGridlines", { on: v }) }
        SwitchLine { name: "print headings"; on: page.prints.headings === true; onToggled: (v) => page.app.run("pageLayout.printHeadings", { on: v }) }
        SwitchLine { name: "repeat first row"; on: !!page.prints.titleRows; onToggled: (v) => page.app.run("pageLayout.printTitles", { rows: v ? "1:1" : "", cols: page.prints.titleCols ? "A:A" : "" }) }
        SwitchLine { name: "repeat first column"; on: !!page.prints.titleCols; onToggled: (v) => page.app.run("pageLayout.printTitles", { rows: page.prints.titleRows ? "1:1" : "", cols: v ? "A:A" : "" }) }
        Label { name: "header & footer" }
        Repeater { model: [["header", "Header text"], ["footer", "Footer text"]]
                   delegate: Field { id: hf; required property var modelData; width: parent.width; implicitHeight: Theme.px(28); placeholder: modelData[1]; onAccepted: page.go("pageLayout.headerFooter", { [modelData[0]]: text.trim().length ? "&C" + text.trim() : "" }); onEscaped: page.app.back()
                                     Binding { target: hf; property: "text"; value: String(page.prints[hf.modelData[0]] || "").replace(/^&C/, ""); when: !hf.input.activeFocus } } }
        SwitchLine { name: "page numbers in footer"; on: String(page.prints.footer || "").indexOf("&P") >= 0; onToggled: (v) => page.app.run("pageLayout.headerFooter", { footer: v ? "&CPage &P of &N" : "" }) }
        Label { name: "page breaks" }
        Choices { columns: 3; model: [["insert", { insert: true }], ["remove", { remove: true }], ["reset all", { reset: true }]].map(k => ({ text: k[0], p: k[1] })); onPicked: (i, m) => page.go("pageLayout.breaks", Object.assign({ cell: page.app.sel.cell }, m.p)) }
    }
    Part {
        fold: true
        icon: "lock-simple"
        text: "protection"
        context: page.app.sel["protected"] ? "on" : ""
        Field { id: pw; width: parent.width; implicitHeight: Theme.px(28); input.echoMode: TextInput.Password; placeholder: "Password (optional)"; onEscaped: page.app.back() }
        SwitchLine { name: "protect sheet"; on: page.app.sel["protected"] === true; onToggled: (v) => page.app.run(v ? "review.protectSheet" : "review.unprotectSheet", pw.text.length ? { password: pw.text } : {}, () => pw.text = "") }
        SwitchLine { name: "allow editing selection"; on: page.app.look.locked === false; onToggled: (v) => page.app.run("home.lockCell", { on: !v }) }
    }
}
