import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var l: app.look
    function rule(r) { app.run("home.conditionalFormat", { rule: r }); app.back() }
    function numberOr(t) { const n = Number(t.replace(",", ".")); return t.trim().length && !isNaN(n) ? String(n) : t.trim() }
    Formula { app: page.app }
    Part {
        icon: "drop-half"
        text: "fill color"
        Inks { none: "none"; current: page.l.fill || ""; shown: page.app.sheet.shade; colors: ["#c4d79b", "#92cdb8", "#92c5dd", "#a5b0e6", "#d9a3c4", "#eaa58c", "#f0d68a", "#e6ebd5", "#d9e9e4", "#dbe8ec", "#e1e4f0", "#eedfe7", "#f3dcd2", "#f7efcf"]; onPicked: (c) => { page.app.run("home.fillColor", { color: c || "none" }); page.app.back() } }
    }
    Part {
        icon: "=textfillcolor"
        text: "text color"
        Inks { none: "automatic"; current: page.l.color && page.l.color !== "#000000" ? page.l.color.slice(0, 7) : ""; colors: ["#b4c96a", "#6fbf9f", "#6fb3c9", "#93a0e0", "#d08fb8", "#e08a6a", "#d9b35a"]; onPicked: (c) => { page.app.run("home.fontColor", { color: c || "auto" }); page.app.back() } }
    }
    Part {
        icon: "chart-bar-horizontal"
        text: "conditional formatting"
        context: page.app.sel.many ? page.app.sel.range.split(",").pop() : page.app.sel.cell
        Choices {
            columns: 3
            faceH: Theme.px(52)
            model: [
                { text: "data bars", tip: "data bars", draw: ["rule", "bars"], r: { type: "dataBar", color: "#7f9a3a" } }, { text: "color scale", tip: "color scale", draw: ["rule", "scale"], r: { type: "colorScale", colors: ["#eaa58c", "#f0d68a", "#a3cf8a"] } },
                { text: "icon set", tip: "icon set", draw: ["rule", "signs"], r: { type: "iconSet", set: "3Triangles" } }, { text: "duplicates", tip: "duplicate values", draw: ["rule", "twice"], r: { type: "duplicate", preset: "yellowFill" } },
                { text: "top 10", tip: "ten largest values", draw: ["rule", "top"], r: { type: "top10", rank: 10, preset: "greenFill" } }, { text: "bottom 10", tip: "ten smallest values", draw: ["rule", "low"], r: { type: "top10", rank: 10, bottom: true, preset: "lightRedFill" } },
                { text: "above average", tip: "above average", draw: ["rule", "mean"], r: { type: "aboveAverage", preset: "greenFill" } }, { text: "errors", tip: "errors", draw: ["rule", "errors"], r: { type: "errors", preset: "lightRedFill" } }
            ]
            onPicked: (i, m) => page.rule(m.r)
        }
        Label { name: "highlight cells" }
        Choices { id: op; property int at: 0; columns: 4; model: [[">", "greater"], ["<", "less"], ["=", "equal"], ["contains", ""]].map((k, i) => ({ text: k[0], tip: ["greater than", "less than", "equal to", "text containing"][i], k: k[1], on: at === i })); onPicked: (i) => at = i }
        Field { id: val; width: parent.width; implicitHeight: Theme.px(28); placeholder: op.at === 3 ? "Text" : "Value or =cell"; onAccepted: mark.go("#c4d79b"); onEscaped: page.app.back() }
        Inks {
            id: mark
            shown: page.app.sheet.shade
            colors: ["#c4d79b", "#92cdb8", "#92c5dd", "#f0d68a", "#eaa58c", "#d9a3c4"]
            current: "-"
            function go(c) { if (!val.text.trim().length) { val.input.forceActiveFocus(); return } const style = { fill: c }; page.rule(op.at === 3 ? { type: "containsText", text: val.text.trim(), style: style } : { type: "cellIs", operator: op.model[op.at].k, value: page.numberOr(val.text), style: style }) }
            onPicked: (c) => go(c)
        }
        Choices { visible: (office.state.rules || 0) > 0; list: true; columns: 1; model: [{ text: "clear rules", icon: "eraser" }]; onPicked: { page.app.run("home.clearRules", { range: page.app.sel.range }); page.app.back() } }
    }
}
