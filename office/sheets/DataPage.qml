import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    function go(id, p, then) { app.run(id, p || {}, then); app.back() }
    readonly property bool numbers: app.sel.number === true || (office.state.stats || {}).numeric > 0
    // the chosen cells, or of the table one stands in: this column, or for how columns go together all of it
    function study(tool) {
        const t = app.sel.table, m = !app.sel.many && t && tool !== "correlation" ? /^[A-Z]+(\d+):[A-Z]+(\d+)$/.exec(t.range) : null;
        const range = m ? app.sel.col + m[1] + ":" + app.sel.col + m[2] : block;
        if (!range.length) { app.say("Select the numbers first", "warn"); return }
        // (a first row that is words names the columns)
        office.run("data.analysisToolPak", { tool: tool, range: range }, (v, e) => {
            if (/non-numeric/.test(e)) go("data.analysisToolPak", { tool: tool, range: range, labels: true });
            else if (e.length) app.say(e, "warn"); else app.back();
        });
    }
    readonly property string block: app.sel.many ? app.sel.range.split(",").pop() : app.sel.table ? app.sel.table.range : ""
    readonly property bool filters: !!app.sel.table || !!app.sel.filter
    Formula { app: page.app }
    Part {
        icon: "sort-ascending"
        text: "sort"
        context: "by column " + page.app.sel.col
        Choices { columns: 2; faceH: Theme.px(48); model: [{ text: page.numbers ? "ascending" : "A to Z", draw: ["sort", "up"], id: "data.sortAscending" }, { text: page.numbers ? "descending" : "Z to A", draw: ["sort", "down"], id: "data.sortDescending" }]; onPicked: (i, m) => page.go(m.id, page.app.sel.many ? { range: page.app.sel.range } : {}) }
    }
    Part {
        icon: "funnel"
        text: "filter"
        context: page.app.sel.table ? page.app.sel.table.name : ""
        SwitchLine { visible: !page.app.sel.table; name: "filter arrows"; on: !!page.app.sel.filter; onToggled: page.app.run("data.filter") }
        Label { visible: page.filters; name: "show rows where " + page.app.sel.col + " is" }
        Choices { id: op; visible: page.filters; property int at: 0; columns: 4; model: [[">", "greater than"], ["<", "less than"], ["=", "equal to"], ["<>", "not equal to"]].map((k, i) => ({ text: k[0], tip: k[1], on: at === i })); onPicked: (i) => at = i }
        Field { visible: page.filters; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Value"; onAccepted: page.go("data.filterBy", { column: page.app.sel.col, custom: { op: op.model[op.at].text, value: text.trim() } }); onEscaped: page.app.back() }
        Choices {
            visible: page.filters
            columns: 3
            faceH: Theme.px(48)
            model: [{ text: "top 10", tip: "ten largest values", draw: ["rule", "top"], p: { top: { count: 10 } } }, { text: "above average", tip: "above average", draw: ["rule", "mean"], p: { aboveAverage: true } }, { text: "show all", tip: "clear filter", draw: ["rule", "none"], p: null }]
            onPicked: (i, m) => m.p ? page.go("data.filterBy", Object.assign({ column: page.app.sel.col }, m.p)) : page.go("data.clearFilter")
        }
    }
    Part {
        id: keys
        fold: true
        icon: "stack"
        text: "custom sort"
        property var list: [{ column: page.app.sel.col, order: "asc" }]
        function put(i, p) { const l = list.slice(); l[i] = Object.assign({}, l[i], p); list = l }
        Repeater {
            model: keys.list.length
            delegate: Item {
                id: line
                required property int index
                readonly property var m: keys.list[index] || ({})
                width: parent.width; height: Theme.px(28)
                Field { id: col; width: Theme.px(76); implicitHeight: Theme.px(28); placeholder: "B"; text: line.m.column || ""; onAccepted: { keys.put(line.index, { column: text.trim().toUpperCase() }); page.app.back() } onEscaped: page.app.back()
                        input.onEditingFinished: keys.put(line.index, { column: text.trim().toUpperCase() }) }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    SmallButton { icon: line.m.order === "asc" ? "sort-ascending" : "sort-descending"; tip: line.m.order === "asc" ? "ascending" : "descending"; onClicked: keys.put(line.index, { order: line.m.order === "asc" ? "desc" : "asc" }) }
                    SmallButton { icon: "trash"; tip: "remove level"; enabled: keys.list.length > 1; onClicked: { const l = keys.list.slice(); l.splice(line.index, 1); keys.list = l } } }
            }
        }
        SwitchLine { id: heads; name: "header row"; on: true; onToggled: (v) => heads.on = v }
        Choices { columns: 2; model: [{ text: "add level", enabled: keys.list.length < 6 }, { text: "sort", enabled: keys.list.every(k => /^[A-Z]{1,3}$/.test(k.column)) }]; onPicked: (i) => { if (i) page.go("data.sort", Object.assign({ header: heads.on, keys: keys.list }, page.block.length ? { range: page.block } : {})); else keys.list = keys.list.concat([{ column: "", order: "asc" }]) } }
    }
    Part {
        id: folds
        fold: true
        icon: "tree-structure"
        text: "group & subtotal"
        Choices { columns: 2; model: [{ text: "group rows", id: "data.group", p: { by: "rows" } }, { text: "group columns", id: "data.group", p: { by: "cols" } }, { text: "collapse", id: "data.hideDetail", enabled: page.app.sel.groups === true }, { text: "expand", id: "data.showDetail", enabled: page.app.sel.groups === true }, { text: "ungroup rows", id: "data.ungroup", p: { by: "rows" }, enabled: page.app.sel.groups === true }, { text: "ungroup columns", id: "data.ungroup", p: { by: "cols" }, enabled: page.app.sel.groups === true }]; onPicked: (i, m) => page.go(m.id, m.p) }
        Label { visible: page.app.sel.groups === true; name: "outline level" }
        Choices { visible: page.app.sel.groups === true; columns: 4; raw: true; model: ["1", "2", "3", "all"].map((t, i) => ({ text: Theme.cap(t), n: i === 3 ? 8 : i + 1 })); onPicked: (i, m) => page.go("data.showLevels", { rows: m.n, cols: m.n }) }
        Label { name: "subtotal at each change in" }
        Field { id: per; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Group by column"; onEscaped: page.app.back() }
        Field { id: over; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Total columns"; onEscaped: page.app.back() }
        Choices { columns: 3; model: [["sum", "sum"], ["average", "average"], ["count", "count"], ["max", "max"], ["min", "min"]].map(k => ({ text: k[0], k: k[1], enabled: per.text.trim().length > 0 && over.text.trim().length > 0 })); onPicked: (i, m) => page.go("data.subtotal", Object.assign({ groupBy: per.text.trim().toUpperCase(), columns: over.text.toUpperCase().split(/[ ,]+/).filter(x => x.length), "function": m.k, header: true }, page.block.length ? { range: page.block } : {})) }
    }
    Part {
        fold: true
        icon: "target"
        text: "what-if analysis"
        Label { name: "goal seek" }
        Field { id: goal; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Set cell"; onEscaped: page.app.back() }
        Field { id: want; width: parent.width; implicitHeight: Theme.px(28); placeholder: "To value"; onEscaped: page.app.back() }
        Field { id: by; width: parent.width; implicitHeight: Theme.px(28); placeholder: "By changing cell"; onEscaped: page.app.back() }
        Choices { columns: 1; model: [{ text: "solve", enabled: goal.text.trim().length > 0 && by.text.trim().length > 0 && want.text.trim().length > 0 && !isNaN(Number(want.text)) }]; onPicked: page.go("data.goalSeek", { set: goal.text.trim(), to: Number(want.text), changing: by.text.trim() }, (v) => page.app.say(v && v.converged ? by.text.trim().toUpperCase() + " is now " + +Number(v.value).toPrecision(8) : "No solution found", v && v.converged ? "done" : "warn")) }
        Label { name: "scenarios" }
        Repeater { model: cases.all; delegate: ListRow { required property var modelData; text: modelData.name; sub: modelData.changing; tip: "apply scenario"; onClicked: page.go("data.scenarioShow", { name: modelData.name }); tools: SmallButton { icon: "trash"; tip: "delete scenario"; onClicked: page.app.run("data.scenarioDelete", { name: modelData.name }, () => cases.load()) } } }
        Field { id: cases; property var all: []; function load() { office.run("data.scenarioManager", {}, (v) => { if (v) all = v.scenarios }) } Component.onCompleted: load(); width: parent.width; implicitHeight: Theme.px(28); placeholder: "New scenario name"; onEscaped: page.app.back()
                onAccepted: if (text.trim().length) page.go("data.scenarioAdd", { name: text.trim(), changing: page.app.sel.range, replace: true }, () => { cases.text = ""; cases.load() }) }
        Choices { visible: cases.all.length > 0; list: true; columns: 1; model: [{ text: "scenario summary", icon: "table" }]; onPicked: page.go("data.scenarioSummary") }
    }
    Part {
        fold: true
        icon: "chart-line"
        text: "data analysis"
        Choices {
            list: true
            columns: 1
            model: [{ text: "forecast", icon: "chart-line", tip: "on a new sheet; needs dates in the first column and numbers in the second", id: "data.forecastSheet" }, { text: "descriptive statistics", icon: "list-numbers", tip: "average, spread and more, on a new sheet", id: "data.analysisToolPak", p: { tool: "descriptive" } }, { text: "correlation", icon: "chart-scatter", tip: "compares the columns, on a new sheet", id: "data.analysisToolPak", p: { tool: "correlation" } }, { text: "histogram", icon: "waveform", tip: "shows how the values are distributed", id: "data.analysisToolPak", p: { tool: "histogram" } }]
            onPicked: (i, m) => i ? page.study(m.p.tool) : page.go(m.id, page.block.length ? { range: page.block } : {})
        }
    }
    Part {
        icon: "broom"
        text: "data cleanup"
        Choices {
            columns: 2
            faceH: Theme.px(48)
            model: [
                { text: "remove duplicates", tip: "remove duplicate rows", draw: ["tidy", "twice"], run: () => page.go("data.removeDuplicates", {}, (v) => page.app.say(v && v.removed ? (v.removed === 1 ? "1 duplicate row removed" : v.removed + " duplicate rows removed") : "No duplicate rows found", "done")) },
                { text: "split at commas", tip: "split text into columns at commas", draw: ["tidy", "commas"], run: () => page.go("data.textToColumns", { delimiters: [","] }) },
                { text: "split at spaces", tip: "split text into columns at spaces", draw: ["tidy", "spaces"], run: () => page.go("data.textToColumns", { delimiters: [" "], treatConsecutive: true }) },
                { text: "flash fill", tip: "fill in the rest from your examples", draw: ["tidy", "like"], run: () => page.go("data.flashFill") },
                { text: "fill down", tip: "fill down (Ctrl+D)", draw: ["tidy", "down"], run: () => page.go("edit.fillDown") },
                { text: "text to numbers", tip: "convert numbers stored as text", draw: ["tidy", "like"], run: () => page.go("formulas.convertToNumber", {}, (v) => page.app.say((v && v.converted || 0) + " converted to numbers", "done")) }
            ]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        icon: "shield-check"
        text: "data validation"
        QtObject {
            id: rule
            readonly property var now: page.app.sel.allows || null
            readonly property string key: page.app.sel.cell + JSON.stringify(now)
            readonly property int kind: !now ? 0 : now.kind === "List" ? 1 : (now.kind === "Decimal" || now.kind === "Whole") && now.op === "Between" ? 2 : now.kind === "Date" && now.op === "Between" ? 3 : -1
            function show() { kindBox.at = Qt.binding(() => rule.kind); one.text = kind > 0 ? page.said(now.a, kind) : ""; two.text = kind > 1 ? page.said(now.b, kind) : "" }
            onKeyChanged: show()
            Component.onCompleted: show()
        }
        context: page.app.sel.many ? page.app.sel.range.split(",").pop() : page.app.sel.cell
        // (what the cell allows now, until another kind is chosen)
        Choices { id: kindBox; property int at: rule.kind; columns: 2; model: ["any value", "list", "number", "date"].map((t, i) => ({ text: t, on: kindBox.at === i })); onPicked: (i) => { at = i; if (!i && page.app.sel.allows) page.go("data.validation", { type: "any", clear: true }) } }
        Txt { visible: rule.kind < 0 && kindBox.at < 0; width: parent.width; wrapMode: Text.Wrap; text: "This cell has a different type of rule. Choosing one here replaces it."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Field { id: one; visible: kindBox.at > 0; width: parent.width; implicitHeight: Theme.px(28); placeholder: ["", "Values, separated by commas", "From", "Start date"][Math.max(0, kindBox.at)]; onAccepted: page.allow(); onEscaped: page.app.back() }
        Field { id: two; visible: kindBox.at > 1; width: parent.width; implicitHeight: Theme.px(28); placeholder: "To"; onAccepted: page.allow(); onEscaped: page.app.back() }
        Choices { visible: kindBox.at > 0; columns: 1; model: [{ text: "apply", enabled: one.text.trim().length > 0 && (kindBox.at === 1 || two.text.trim().length > 0) }]; onPicked: page.allow() }
        Choices { list: true; columns: 1; model: [{ text: "find invalid cells", icon: "warning" }]; onPicked: page.app.run("data.circleInvalid", {}, (v) => { const l = (v && v.invalid) || []; if (l.length) page.app.goTo(l[0]); page.app.say(l.length ? l.length + (l.length === 1 ? " invalid cell: " : " invalid cells: ") + l.slice(0, 5).join(", ") : "All cells are valid", l.length ? "warn" : "done") }) }
    }
    // a rule's formula as it is typed: a list without its quotes, a date as a date
    function said(f, kind) { const t = String(f || "").replace(/^"(.*)"$/, "$1"); if (kind !== 3 || !/^=?\d+(\.\d+)?$/.test(t)) return t; const d = new Date(Date.UTC(1899, 11, 30) + Number(t.replace("=", "")) * 86400000); return (d.getUTCMonth() + 1) + "/" + d.getUTCDate() + "/" + d.getUTCFullYear() }
    function allow() {
        const a = one.text.trim(), b = two.text.trim();
        if (!a.length || kindBox.at < 1 || (kindBox.at > 1 && !b.length)) return;
        go("data.validation", kindBox.at === 1 ? { type: "list", formula1: a.charAt(0) === "=" ? a : a.split(",").map(x => x.trim()).join(",") } : { type: kindBox.at === 2 ? "decimal" : "date", operator: "between", formula1: a, formula2: b });
    }
}
