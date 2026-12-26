import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    function go(id, p, then) { app.run(id, p || {}, then); app.back() }
    readonly property var shown: { const q = find.text.trim().toLowerCase(), all = app.sheet.functions; return q.length ? all.filter(f => f.name.toLowerCase().indexOf(q) >= 0 || (f.description || "").toLowerCase().indexOf(q) >= 0).sort((a, b) => (b.name.toLowerCase().indexOf(q) === 0) - (a.name.toLowerCase().indexOf(q) === 0)) : all }
    function use(f) {
        const t = f.name + "(";
        if (app.editing && app.draft.charAt(0) === "=") { app.put(t, app.caret, app.caret) } else app.begin("=" + t, "cell");
    }
    Formula { app: page.app }
    Part {
        icon: "sigma"
        text: "AutoSum"
        Choices {
            columns: 3
            model: [["sum", "sum"], ["average", "average"], ["count", "count"], ["max", "max"], ["min", "min"]].map(k => ({ text: k[0], k: k[1], tip: k[1] === "sum" ? "below or beside the numbers (Alt+=)" : "" }))
            onPicked: (i, m) => page.go("formulas.autoSum", { "function": m.k })
        }
    }
    Part {
        icon: "function"
        text: "functions"
        context: page.shown.length + ""
        Field { id: find; width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Search functions"; onAccepted: if (page.shown.length) page.use(page.shown[0]); onEscaped: { text = ""; page.app.back() } }
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, Theme.px(38) * 7)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: page.shown
            SmoothScroll { flickable: list }
            C.ScrollBar.vertical: Scroll {}
            delegate: ListRow { required property var modelData; text: modelData.name; note: modelData.description || modelData.signature || " "; tip: modelData.signature || ""; onClicked: page.use(modelData) }
        }
        Txt { visible: !page.shown.length; text: "No functions found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
    }
    Part {
        icon: "tag"
        text: "name selection"
        context: page.app.sel.many ? page.app.sel.range.split(",").pop() : page.app.sel.cell
        Field { id: nm; width: parent.width; implicitHeight: Theme.px(28); icon: "tag"; placeholder: "Name"; onAccepted: page.go("formulas.defineName", { name: text.trim(), refersTo: "=" + page.app.sel.range }, () => nm.text = ""); onEscaped: page.app.back() }
    }
    Part {
        id: known
        icon: "bookmark-simple"
        text: "named ranges"
        readonly property var all: office.state.names || []
        context: String(all.length || "")
        Txt { visible: !known.all.length; text: "No named ranges"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater { model: known.all; delegate: ListRow { required property var modelData; text: modelData.name; note: modelData.formula; onClicked: page.app.goTo(modelData.name); tools: SmallButton { icon: "trash"; tip: "delete name"; onClicked: page.app.run("formulas.deleteName", { name: modelData.name }) } } }
        Choices { list: true; columns: 1; model: [{ text: "create from first row", icon: "rows", enabled: page.app.sel.many === true }]; onPicked: page.go("formulas.createFromSelection", { top: true }) }
    }
    Part {
        id: check
        icon: "check-circle"
        text: "formula auditing"
        property var steps: []
        property var bad: null
        Choices { columns: 2; model: [{ text: "precedents", tip: "select the cells this formula uses", id: "formulas.selectPrecedents" }, { text: "dependents", tip: "select the formulas that use this cell", id: "formulas.selectDependents" }]; onPicked: (i, m) => page.go(m.id, { allowEmpty: true }, (v) => { if (!v) page.app.say(i ? "No formulas use " + page.app.sel.cell : page.app.sel.cell + " doesn't use any other cells", "warn") }) }
        Choices { list: true; columns: 1; model: [{ text: "evaluate formula", icon: "list-numbers", enabled: page.app.sel.formula === true }, { text: "find errors", icon: "warning" }]
                  onPicked: (i) => { if (i) page.app.run("formulas.errorChecking", {}, (v) => { check.bad = Array.isArray(v) ? v : (v && (v.errors || v.cells)) || [] }); else page.app.run("formulas.evaluateFormula", { cell: page.app.sel.cell }, (v) => check.steps = Array.isArray(v) ? v : (v && v.steps) || []) } }
        Repeater { model: check.steps.slice(0, 30); delegate: ListRow { required property var modelData; required property int index; still: true; number: String(index + 1); text: typeof modelData === "string" ? modelData : modelData.expression || modelData.formula || modelData.text || ""; sub: typeof modelData === "string" ? "" : String(modelData.value !== undefined ? modelData.value : modelData.result !== undefined ? modelData.result : "") } }
        Txt { visible: check.bad !== null && !check.bad.length; text: "No errors on this sheet"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater { model: check.bad || []; delegate: ListRow { required property var modelData; text: modelData.cell || String(modelData); sub: modelData.error || ""; ink: Theme.red; onClicked: page.app.goTo(modelData.cell || String(modelData)) } }
        SwitchLine { name: "show formulas"; on: !!page.app.sel.view && page.app.sel.view.formulas; onToggled: (v) => page.app.run("formulas.showFormulas", { on: v }) }
    }
    Part {
        icon: "arrow-right"
        text: "go to"
        Field { width: parent.width; implicitHeight: Theme.px(28); placeholder: "Cell or name (Ctrl+L)"; onAccepted: page.app.goTo(text.trim()); onEscaped: page.app.back() }
        Label { name: "select all" }
        Choices { columns: 2; model: [["blanks", "blanks"], ["formulas", "formulas"], ["constants", "constants"], ["errors", "errors"], ["current region", "currentRegion"], ["last cell", "lastCell"], ["conditional", "conditionalFormats"], ["comments", "comments"]].map(k => ({ text: k[0], k: k[1], tip: k[1] === "conditionalFormats" ? "cells with conditional formatting" : "" })); onPicked: (i, m) => page.go("edit.goToSpecial", { kind: m.k }) }
    }
}
