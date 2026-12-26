import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var c: app.chart
    function set(p) { app.run("chart.set", Object.assign({ chart: c.id }, p)); }
    readonly property var kinds: [["line", "chart-line", "Line"], ["column", "chart-bar", "Column"], ["bar", "chart-bar-horizontal", "Bar"], ["area", "mountains", "Area"], ["scatter", "chart-scatter", "Scatter"], ["pie", "chart-pie-slice", "Pie"], ["doughnut", "chart-donut", "Doughnut"], ["radar", "chart-polar", "Radar"], ["histogram", "waveform", "Histogram"]]
    readonly property var names: ({ line: "line", column: "column", bar: "bar", area: "area", scatter: "scatter", pie: "pie", doughnut: "doughnut", radar: "radar", histogram: "histogram" })
    Formula { app: page.app }
    Part {
        icon: "chart-line"
        text: page.c ? "selected chart" : "new chart"
        context: page.c ? "" : page.app.sel.many ? page.app.sel.range.split(",").pop() : page.app.sel.table ? page.app.sel.table.name : ""
        Choices {
            columns: 3
            faceH: Theme.px(50)
            model: page.kinds.map(k => ({ text: page.names[k[0]], draw: ["chart", k[0]], k: k[0], on: page.c !== null && page.c.type === k[2] }))
            onPicked: (i, m) => {
                if (page.c) page.app.run("chart.changeType", { chart: page.c.id, type: m.k });
                else page.app.run("insert.chart", { type: m.k }, (v) => { if (v && v.chart !== undefined) page.app.pickChart(v.chart) });
            }
        }
        Txt { visible: !page.c; width: parent.width; wrapMode: Text.Wrap; text: page.app.sel.many ? "Uses the selected cells, with names in the first row and column" : "Select the cells to chart, or click in a table"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices {
            id: few
            visible: page.c !== null && ["Line", "Column", "Bar", "Area"].indexOf(page.c.type) >= 0
            columns: 3
            faceH: Theme.px(44)
            model: [["clustered", "clustered"], ["stacked", "stacked"], ["100%", "stacked100"]].map(k => ({ text: k[0], draw: ["chart", page.c ? page.c.type.toLowerCase() : "column", k[1] === "stacked100" ? "percentStacked" : k[1]], k: k[1], on: page.c !== null && page.c.grouping === k[1] }))
            onPicked: (i, m) => page.set({ type: page.c.type.toLowerCase(), subtype: m.k })
        }
    }
    Part {
        visible: page.c !== null
        icon: "text-t"
        text: "chart elements"
        Field { id: title; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Title"; onAccepted: { page.set({ title: text }); page.app.back() } onEscaped: page.app.back() }
        Binding { target: title; property: "text"; value: page.c ? page.c.title || "" : ""; when: !title.input.activeFocus }
        Field { id: xt; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Horizontal axis title"; onAccepted: { page.set({ xTitle: text }); page.app.back() } onEscaped: page.app.back() }
        Binding { target: xt; property: "text"; value: page.c ? page.c.xTitle || "" : ""; when: !xt.input.activeFocus }
        Field { id: yt; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Vertical axis title"; onAccepted: { page.set({ yTitle: text }); page.app.back() } onEscaped: page.app.back() }
        Binding { target: yt; property: "text"; value: page.c ? page.c.yTitle || "" : ""; when: !yt.input.activeFocus }
        Label { name: "legend" }
        Choices { columns: 5; faceH: Theme.px(34); model: ["none", "top", "right", "bottom", "left"].map(k => ({ tip: k, k: k, draw: ["legend", k], on: page.c !== null && String(page.c.legend).toLowerCase() === k })); onPicked: (i, m) => page.set({ legend: m.k }) }
        SwitchLine { name: "data labels"; on: page.c !== null && page.c.labels === true; onToggled: (v) => page.set({ dataLabels: v }) }
        SwitchLine { name: "data table"; on: page.c !== null && page.c.table === true; onToggled: (v) => page.set({ dataTable: v }) }
        SwitchLine { name: "gridlines"; on: page.c !== null && page.c.grid === true; onToggled: (v) => page.set({ gridlines: v }) }
    }
    Part {
        visible: page.c !== null
        icon: "palette"
        text: "colors"
        Choices { columns: 2; model: [["colorful", "colorful"], ["one color", "monochrome"]].map(k => ({ text: k[0], k: k[1], on: page.c !== null && page.c.palette === k[1] })); onPicked: (i, m) => page.app.run("chart.changeColors", { chart: page.c.id, palette: m.k }) }
        Choices { id: which; property int at: 0; visible: page.c !== null && page.c.series.length > 1; columns: 3; raw: true; model: page.c ? page.c.series.map((s, i) => ({ text: s.name || String(i + 1), on: which.at === i })) : []; onPicked: (i) => at = i }
        Inks { readonly property var s: page.c ? page.c.series[Math.min(which.at, page.c.series.length - 1)] : null; current: s ? String(s.color).slice(0, 7).toLowerCase() : ""; colors: ["#b4c96a", "#6fbf9f", "#6fb3c9", "#93a0e0", "#d08fb8", "#e08a6a", "#d9b35a"]; onPicked: (c) => page.app.run("chart.formatSelection", { chart: page.c.id, series: Math.min(which.at, page.c.series.length - 1), color: c }) }
        Label { visible: trend.visible; name: "trendline" }
        Choices { id: trend; visible: page.c !== null && ["Line", "Column", "Bar", "Area", "Scatter"].indexOf(page.c.type) >= 0; columns: 2; model: [["none", ""], ["linear", "linear"], ["exponential", "exponential"], ["moving average", "movingAverage"]].map(k => ({ text: k[0], k: k[1], on: page.c !== null && String(page.c.trend || "").toLowerCase().replace(/[^a-z].*/, "") === k[1].toLowerCase() })); onPicked: (i, m) => page.app.run("chart.addElement", Object.assign({ chart: page.c.id, element: "trendline", on: m.k.length > 0 }, m.k.length ? { type: m.k } : {})) }
    }
    Part {
        visible: page.c !== null
        icon: "table"
        text: "chart data"
        context: page.c ? page.c.series.length + (page.c.series.length === 1 ? " series" : " series") : ""
        Repeater {
            model: page.c ? page.c.series : []
            delegate: Item {
                required property var modelData
                width: parent.width; height: Theme.px(22)
                Rectangle { id: dot; x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(9); height: width; radius: 2; color: modelData.color }
                Txt { anchors.left: dot.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: modelData.name || "–"; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall }
            }
        }
        Choices {
            list: true
            columns: 1
            model: [{ text: "use selected cells", icon: "selection", enabled: page.app.sel.many === true }, { text: "switch rows & columns", icon: "swap", tip: "swaps the series and the categories" }, { text: "delete chart", icon: "trash" }]
            onPicked: (i) => { if (i === 1) page.app.run("chart.switchRowColumn", { chart: page.c.id }); else if (!i) page.set({ range: page.app.sel.range }); else { const id = page.c.id; page.app.dropChart(); page.app.run("chart.delete", { chart: id }) } page.app.back() }
        }
    }
}
