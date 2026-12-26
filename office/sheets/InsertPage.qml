import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var t: app.sel.table || null
    // in the colors the sheet shows them in
    function shown(l) { const c = (x) => x ? String(app.sheet.shade(x)) : null; return { dark: true, head: c(l.head), headInk: l.headInk && l.headInk !== "#000000" ? l.headInk : String(Theme.textPrimary), one: c(l.one), two: c(l.two), line: c(l.line), edge: c(l.edge) } }
    function go(id, p, then) { app.run(id, p || {}, then); app.back() }
    Formula { app: page.app }
    Part {
        icon: "table"
        text: "table"
        context: page.t ? page.t.name : ""
        Txt { visible: !page.t; width: parent.width; wrapMode: Text.Wrap; text: "Turn the selection into a table you can sort, filter and extend."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { visible: !page.t; columns: 1; model: [{ text: "create table" }]; onPicked: page.go("home.formatAsTable", { style: "TableStyleMedium4" }) }
        SwitchLine { visible: !!page.t; name: "filter arrows"; on: !!page.t && page.t.arrows; onToggled: (v) => page.app.run("table.headerRow", { on: v }) }
        SwitchLine { visible: !!page.t; name: "total row"; on: !!page.t && page.t.totals; onToggled: (v) => page.app.run("table.totalRow", { on: v }) }
        Label { visible: !!page.t && page.t.totals && !!page.t.column; name: page.t && page.t.column ? "total of " + page.t.column : "" }
        Choices { visible: !!page.t && page.t.totals && !!page.t.column; columns: 3; model: [["sum", "sum"], ["average", "average"], ["count", "count"], ["max", "max"], ["min", "min"], ["none", "none"]].map(k => ({ text: k[0], k: k[1], on: !!page.t && String(page.t.total || "none").toLowerCase() === k[1] })); onPicked: (i, m) => page.go("table.totalFunction", { column: page.t.column, "function": m.k }) }
        SwitchLine { visible: !!page.t; name: "banded columns"; on: !!page.t && page.t.bandedColumns; onToggled: (v) => page.app.run("table.bandedColumns", { on: v }) }
        SwitchLine { visible: !!page.t; name: "first column"; on: !!page.t && page.t.firstColumn; onToggled: (v) => page.app.run("table.firstColumn", { on: v }) }
        SwitchLine { visible: !!page.t; name: "last column"; on: !!page.t && page.t.lastColumn; onToggled: (v) => page.app.run("table.lastColumn", { on: v }) }
        SwitchLine { visible: !!page.t; name: "banded rows"; on: !!page.t && page.t.bandedRows; onToggled: (v) => page.app.run("table.bandedRows", { on: v }) }
        Label { visible: !!page.t; name: "color" }
        Choices { id: family; visible: !!page.t; property string now: "Medium"; readonly property string worn: page.t ? (String(page.t.style).match(/Light|Medium|Dark/) || ["Medium"])[0] : "Medium"; onWornChanged: now = worn; Component.onCompleted: now = worn; columns: 3; model: ["Light", "Medium", "Dark"].map(k => ({ text: k.toLowerCase(), k: k, on: now === k })); onPicked: (i, m) => now = m.k }
        Choices {
            visible: !!page.t
            columns: 7
            faceH: Theme.px(30)
            property var looks: ({})
            Component.onCompleted: office.ask("looks", {}, (v) => { if (v) looks = v.table })
            model: Object.keys(looks).filter(k => k.indexOf("TableStyle" + family.now) === 0).map(k => ({ tip: k.replace("TableStyle", "").replace(/(\d)/, " $1").toLowerCase(), k: k, draw: ["table", page.shown(looks[k])], on: !!page.t && page.t.style === k }))
            onPicked: (i, m) => page.go("table.style", { style: m.k })
        }
        Field { id: tn; visible: !!page.t; width: parent.width; implicitHeight: Theme.px(28); icon: "tag"; placeholder: "Table name"; onAccepted: page.go("table.rename", { name: text.trim() }); onEscaped: page.app.back() }
        Binding { target: tn; property: "text"; value: page.t ? page.t.name : ""; when: !tn.input.activeFocus }
        Choices { visible: !!page.t; list: true; columns: 1; model: [{ text: "convert to cells", icon: "eraser" }]; onPicked: page.go("table.convertToRange") }
    }
    Part {
        id: pv
        readonly property var p: page.app.sel.pivot || null
        property var fields: []
        property string area: "rows"
        visible: p !== null
        icon: "squares-four"
        text: "pivot table"
        context: p ? p.name : ""
        readonly property string pid: p ? String(p.id) : ""
        onPidChanged: load()
        Component.onCompleted: load()
        function load() { if (p) office.run("pivot.fields", { pivot: p.id }, (v) => { if (v) fields = v.fields || v }) }
        function run(id, a) { page.app.run(id, Object.assign({ pivot: p.id, replace: true }, a)) }
        readonly property var here: !p ? [] : area === "values" ? p.values.map(v => ({ text: v.name, k: v.name })) : p[area].map(f => ({ text: f, k: f }))
        Choices { columns: 2; model: [["rows", "rows"], ["columns", "columns"], ["values", "values"], ["filters", "filters"]].map(k => ({ text: k[0] + (pv.p && pv.p[k[1]].length ? " · " + pv.p[k[1]].length : ""), k: k[1], on: pv.area === k[1] })); onPicked: (i, m) => pv.area = m.k }
        Repeater { model: pv.here; delegate: ListRow { required property var modelData; still: true; on: true; text: modelData.text; tools: SmallButton { icon: "trash"; tip: "remove field"; onClicked: pv.run("pivot.removeField", { field: modelData.k, area: pv.area }) } } }
        Label { name: "add field" }
        Choices { columns: 2; raw: true; model: pv.fields.map(f => ({ text: f.name || f })).filter(f => pv.area === "values" || !pv.here.some(h => h.k === f.text)); onPicked: (i, m) => pv.run("pivot.addField", { field: m.text, area: pv.area }) }
        Label { visible: pv.area === "values" && pv.here.length > 0; name: "summarize last value by" }
        Choices { visible: pv.area === "values" && pv.here.length > 0; columns: 3; model: [["sum", "sum"], ["average", "average"], ["count", "count"], ["max", "max"], ["min", "min"]].map(k => ({ text: k[0], k: k[1], on: !!pv.p && pv.p.values.length > 0 && String(pv.p.values[pv.p.values.length - 1].func).toLowerCase() === k[1] })); onPicked: (i, m) => pv.run("pivot.valueSettings", { field: pv.here[pv.here.length - 1].k, func: m.k }) }
        Choices { visible: pv.area === "values" && pv.here.length > 0; columns: 2; model: [["value", "normal"], ["% of total", "percentOfGrandTotal"], ["% of column", "percentOfColumnTotal"], ["% of row", "percentOfRowTotal"]].map(k => ({ text: k[0], k: k[1], on: !!pv.p && pv.p.values.length > 0 && String(pv.p.values[pv.p.values.length - 1].as).toLowerCase() === k[1].toLowerCase() })); onPicked: (i, m) => pv.run("pivot.valueSettings", { field: pv.here[pv.here.length - 1].k, showAs: m.k }) }
        SwitchLine { name: "grand totals for rows"; on: pv.p !== null && pv.p.totalRows; onToggled: (v) => pv.run("pivot.layout", { grandTotalsRows: v }) }
        SwitchLine { name: "grand totals for columns"; on: pv.p !== null && pv.p.totalCols; onToggled: (v) => pv.run("pivot.layout", { grandTotalsCols: v }) }
        SwitchLine { name: "subtotals"; on: pv.p !== null && pv.p.subtotals; onToggled: (v) => pv.run("pivot.layout", { subtotals: v }) }
        Choices { columns: 3; model: ["compact", "outline", "tabular"].map(k => ({ text: k === "tabular" ? "tabular" : k, k: k, on: pv.p !== null && String(pv.p.layout).toLowerCase() === k })); onPicked: (i, m) => pv.run("pivot.layout", { layout: m.k }) }
        Choices { list: true; columns: 1; model: [{ text: "refresh", icon: "arrows-clockwise", id: "pivot.refresh" }, { text: "delete pivot table", icon: "trash", id: "pivot.delete" }]; onPicked: (i, m) => page.app.run(m.id, { pivot: pv.p.id }) }
    }
    Part {
        icon: "rows"
        text: "rows & columns"
        Choices {
            list: true
            columns: 1
            model: [["row above", "rows-plus-top", "home.insertRows"], ["column left", "columns-plus-left", "home.insertColumns"], ["delete rows", "minus-circle", "home.deleteRows"], ["delete columns", "minus-circle", "home.deleteColumns"]].map(k => ({ text: k[0], icon: k[1], id: k[2] }))
            onPicked: (i, m) => page.go(m.id)
        }
        Label { name: "insert cells" }
        Choices { columns: 2; model: [["shift down", "down"], ["shift right", "right"]].map(k => ({ text: k[0], p: { shift: k[1] } })); onPicked: (i, m) => page.go("home.insertCells", m.p) }
        Label { name: "delete cells" }
        Choices { columns: 2; model: [["shift up", "up"], ["shift left", "left"]].map(k => ({ text: k[0], p: { shift: k[1] } })); onPicked: (i, m) => page.go("home.deleteCells", m.p) }
    }
    Part {
        fold: true
        icon: "clipboard"
        text: "paste special"
        Choices { columns: 2; model: [["values", { what: "values" }], ["formulas", { what: "formulas" }], ["formatting", { what: "formats" }], ["column widths", { what: "columnWidths" }], ["transpose", { what: "all", transpose: true }], ["paste link", { what: "all", link: true }], ["add", { what: "values", operation: "add" }], ["multiply", { what: "values", operation: "multiply" }]].map(k => ({ text: k[0], p: k[1] })); onPicked: (i, m) => page.go("edit.pasteSpecial", m.p) }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Works with cells copied in Sheets"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    }
    Part {
        id: rowOf
        fold: true
        icon: "list-numbers"
        text: "fill series"
        property int kind: 0
        Choices { columns: 4; model: ["linear", "growth", "days", "months"].map((t, i) => ({ text: t, on: rowOf.kind === i })); onPicked: (i) => rowOf.kind = i }
        NumBox { id: step; property real v: 1; name: rowOf.kind === 1 ? "multiply by" : "step"; value: String(v); onTyped: (n) => v = n }
        Choices { columns: 2; model: [{ text: "fill selection", enabled: page.app.sel.many === true }]; onPicked: page.go("edit.fillSeries", Object.assign({ type: ["linear", "growth", "date", "date"][rowOf.kind], step: step.v }, rowOf.kind > 1 ? { dateUnit: rowOf.kind === 2 ? "day" : "month" } : {})) }
    }
    Part {
        icon: "plus-circle"
        text: "insert"
        Choices {
            list: true
            columns: 2
            model: [
                { text: "chart", icon: "chart-line", run: () => { page.app.tool = "chart" } },
                { text: "picture…", icon: "image", run: () => page.app.choosePicture() },
                { text: "checkbox", icon: "check-square", run: () => page.go("insert.checkbox") },
                { text: "comment", icon: "chat-circle", run: () => { page.app.tool = "comment" } },
                { text: "pivot table", icon: "squares-four", tip: "summarizes this table on a new sheet", run: () => page.go("insert.pivotTable") }
            ]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        icon: "waveform"
        text: "sparkline"
        Field { id: src; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Data range"; text: page.app.sel.many ? page.app.sel.range : ""; onEscaped: page.app.back() }
        Field { id: into; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Location"; onEscaped: page.app.back() }
        Choices { columns: 3; faceH: Theme.px(36); model: [["line", "line"], ["column", "column"], ["win/loss", "winLoss"]].map(k => ({ text: k[0], k: k[1], draw: ["spark", k[1]], enabled: src.text.trim().length > 0 })); onPicked: (i, m) => page.go("insert.sparkline", { range: src.text.trim(), location: into.text.trim() || page.app.sel.cell, type: m.k }) }
    }
    Part {
        icon: "link"
        text: "link"
        context: page.app.sel.link ? "linked: " + page.app.sel.cell : ""
        Field { id: url; width: parent.width; implicitHeight: Theme.px(28); icon: "link"; placeholder: "Web or email address"; text: page.app.sel.link || ""; onAccepted: add(); onEscaped: page.app.back()
                function add() { let u = text.trim(); if (!u.length) return; if (!/^([a-z][a-z0-9+.-]*:|#|[^ ]*!)/i.test(u)) u = (u.indexOf("@") > 0 ? "mailto:" : "https://") + u; page.go("insert.link", { cell: page.app.sel.cell, url: u }) } }
        Choices { columns: 2; model: [{ text: "add link", enabled: url.text.trim().length > 0 }, { text: "remove link", enabled: !!page.app.sel.link }]; onPicked: (i) => i ? page.go("edit.clearHyperlinks") : url.add() }
    }
}
