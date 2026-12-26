import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    function go(id, p, then) { app.run(id, p || {}, then); app.back() }
    readonly property var t: office.state.table || null
    readonly property var engine: office
    function rgb(c) { return !c ? "" : typeof c === "string" ? "#" + c.replace("#", "").toLowerCase() : "#" + Array.from(c).map(n => n.toString(16).padStart(2, "0")).join("") }
    readonly property string lined: { const b = t && t.borders; if (!b) return ""; const is = (x) => !!x && String(x.style).toLowerCase() !== "none", out = ["top", "left", "bottom", "right"].map(k => is(b[k])), mid = [is(b.between), is(b.inside_v || b.insideV)]; const all = (l, v) => l.every(x => x === v); return all(out, true) && all(mid, true) ? "all" : all(out, true) && all(mid, false) ? "outside" : all(out, false) && all(mid, true) ? "inside" : all(out, false) && all(mid, false) ? "none" : "" }
    readonly property var tlook: (t && t.look) || ({})
    function pick(title, globs, then) { app.choose("open", ["--title", title, "--accept", "insert", "--filters", JSON.stringify([{ name: "Files", globs: globs }]), app.here], then) }
    Part {
        visible: page.t !== null
        icon: "table"
        text: "selected table"
        Choices {
            list: true
            columns: 2
            model: [["row above", "rows-plus-top", "table.insertRowAbove"], ["row below", "rows-plus-bottom", "table.insertRowBelow"], ["column left", "columns-plus-left", "table.insertColumnLeft"], ["column right", "columns-plus-right", "table.insertColumnRight"],
                    ["delete row", "minus-circle", "table.deleteRow"], ["delete column", "minus-circle", "table.deleteColumn"], ["merge cells", "arrows-merge", "table.merge"], ["split cell", "columns", "table.split"],
                    ["equal columns", "=horizontaldistributespace", "table.distributeColumns"], ["delete table", "trash", "table.deleteTable"]].map(k => ({ text: k[0], icon: k[1], id: k[2] }))
            onPicked: (i, m) => page.go(m.id)
        }
        Label { name: "borders" }
        Choices { columns: 4; faceH: Theme.px(38); model: [["all", "all"], ["outside", "outside"], ["inside", "inside"], ["none", "none"]].map(k => ({ text: k[0], k: k[1], draw: ["borders", k[1], 3], on: page.lined === k[1] })); onPicked: (i, m) => page.go("table.borders", { kind: m.k }) }
        Label { name: "cell color" }
        Inks { none: "none"; current: { const s = page.t && page.t.cell && page.t.cell.shading; return !page.t ? "?" : page.rgb(s) } colors: ["#f1f1ea", "#e6ebd5", "#d9e9e4", "#dbe8ec", "#e1e4f0", "#eedfe7", "#f3dcd2"]; onPicked: (c) => page.go("table.shading", { color: c.length ? c.slice(1) : null }) }
        Label { name: "cell alignment" }
        Choices { columns: 3; faceH: Theme.px(26); model: ["top", "center", "bottom"].reduce((l, v) => l.concat(["Left", "Center", "Right"].map(h => ({ tip: (v === "center" ? "middle" : v) + ", " + h.toLowerCase(), k: v === "center" && h === "Center" ? "center" : v + h, on: !!page.t && !!page.t.cell && String(page.t.cell.valign || "top").toLowerCase().replace("middle", "center") === v && String(((office.state.para || {}).look || {}).align || "left").toLowerCase() === h.toLowerCase(), draw: ["cell", h, v.charAt(0).toUpperCase() + v.slice(1)] }))), []); onPicked: (i, m) => page.go("table.cellAlign", { value: m.k }) }
        SlideLine { name: "width"; app: page.app; from: 12; to: 468; step: 1; value: (page.t && page.t.columnWidth) || 72; format: (v) => Math.round(v) + " pt"; act: (v) => ["table.columnWidth", { width: Math.round(v) }] }
        SlideLine { name: "height"; app: page.app; from: 8; to: 200; step: 1; value: (page.t && page.t.row && page.t.row.height) || 16; format: (v) => Math.round(v) + " pt"; act: (v) => ["table.rowHeight", { height: Math.round(v), rule: "atLeast" }] }
        SwitchLine { name: "repeat header row"; on: !!(page.t && page.t.row && page.t.row.header); onToggled: (v) => page.app.run("table.repeatHeader", { value: v }) }
    }
    Part {
        visible: page.t !== null
        fold: true
        icon: "swatches"
        text: "table styles"
        Choices {
            columns: 3
            faceH: Theme.px(44)
            model: [["grid", "TableGrid"], ["light", "GridTable1Light"], ["plain", "PlainTable1"], ["blue", "GridTable4AccentBlue"], ["green", "GridTable4AccentGreen"], ["orange", "GridTable4AccentOrange"], ["purple", "GridTable4AccentPurple"], ["blue list", "ListTable3AccentBlue"], ["green list", "ListTable3AccentGreen"], ["orange list", "ListTable3AccentOrange"], ["purple list", "ListTable3AccentPurple"], ["none", "TableNormal"]].map(k => ({ text: k[0], k: k[1], on: page.t !== null && page.t.style === k[1], arg: { put: true, aspect: 1.8, run: [["insert.table", { rows: 4, cols: 3, style: k[1] }], ["table.properties", { width: 130 }]] } }))
            face: Component { Film { accent: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("table.style", { style: m.k })
        }
        SwitchLine { name: "header row"; on: page.tlook.headerRow === true; onToggled: (v) => page.app.run("table.look", { headerRow: v }) }
        SwitchLine { name: "total row"; on: page.tlook.totalRow === true; onToggled: (v) => page.app.run("table.look", { totalRow: v }) }
        SwitchLine { name: "first column"; on: page.tlook.firstColumn === true; onToggled: (v) => page.app.run("table.look", { firstColumn: v }) }
        SwitchLine { name: "banded rows"; on: page.tlook.bandedRows === true; onToggled: (v) => page.app.run("table.look", { bandedRows: v }) }
        SwitchLine { name: "banded columns"; on: page.tlook.bandedColumns === true; onToggled: (v) => page.app.run("table.look", { bandedColumns: v }) }
    }
    Part {
        id: more
        visible: page.t !== null
        fold: true
        icon: "sliders-horizontal"
        text: "table options"
        Label { name: "table width" }
        Choices { columns: 3; model: [["fit text", "contents"], ["fit page", "window"], ["fixed", "fixed"]].map(k => ({ text: k[0], k: k[1], on: !!page.t && (page.t.fixed ? "fixed" : page.t.widthPct === 100 ? "window" : page.t.widthPct || page.t.width ? "" : "contents") === k[1] })); onPicked: (i, m) => page.go("table.autofit", { mode: m.k }) }
        Label { name: "table alignment" }
        Choices { columns: 3; model: [["left", "align-left"], ["center", "align-center-horizontal"], ["right", "align-right"]].map(k => ({ icon: k[1], tip: k[0], k: k[0], on: page.t !== null && (page.t.align || "left") === k[0] })); onPicked: (i, m) => page.go("table.properties", { align: m.k }) }
        Label { name: "sort rows" }
        Choices { columns: 2; faceH: Theme.px(40); model: [{ text: "ascending", draw: ["sort", "up"], d: false }, { text: "descending", draw: ["sort", "down"], d: true }]; onPicked: (i, m) => page.go("table.sort", { column: (page.app.caretCell || [0, 0])[1], descending: m.d, header: page.tlook.headerRow === true }) }
        Label { name: "formula" }
        Choices { columns: 3; model: [["sum", "SUM"], ["average", "AVERAGE"], ["count", "COUNT"]].map(k => ({ text: k[0], k: k[1], tip: "of the cells above" })); onPicked: (i, m) => page.go("table.formula", { formula: "=" + m.k + "(ABOVE)" }) }
        Choices {
            list: true
            columns: 2
            model: [{ text: "equal rows", icon: "=verticaldistributespace", id: "table.distributeRows" }, { text: "split table", icon: "split-vertical", id: "table.splitTable" }, { text: "text direction", icon: "=verticaltype", id: "table.textDirection" }, { text: "convert to text", icon: "text-t", id: "table.toText", p: { separator: "tab" } }]
            onPicked: (i, m) => page.go(m.id, m.p)
        }
    }
    Part {
        icon: "table"
        text: "new table"
        context: grid.told
        TableGrid { id: grid; across: 10; down: 6; onUse: (r, c) => page.go("insert.table", { rows: r, cols: c }) }
        Choices { list: true; columns: 1; model: [{ text: "convert text to table", icon: "text-columns", tip: "one row per paragraph, columns split at tabs", enabled: (office.state.sel || {}).empty === false }]; onPicked: page.go("table.fromText", { separator: "tab" }) }
    }
    Part {
        icon: "plus-circle"
        text: "insert"
        Choices {
            tall: true
            columns: 3
            model: [
                { text: "picture…", icon: "image", run: () => page.app.choosePicture() },
                { text: "equation", icon: "function", tip: "Alt+=", run: () => page.go("insert.equation", {}) },
                { text: "text box", icon: "textbox", run: () => page.go("insert.textBox", { text: "Text" }) },
                { text: "footnote", icon: "asterisk", tip: "Ctrl+Alt+F", run: () => page.go("references.footnote", {}) },
                { text: "page break", icon: "split-vertical", tip: "Ctrl+Enter", run: () => page.go("insert.pageBreak") },
                { text: "blank page", icon: "file", run: () => page.go("insert.blankPage") },
                { text: "cover page", icon: "article", tip: "adds a title page", run: () => page.go("insert.coverPage", { title: page.app.doc.title || "Title" }) },
                { text: "from file…", icon: "file-plus", run: () => page.pick("insert the text of another file", ["*.docx", "*.odt", "*.rtf", "*.md", "*.txt", "*.html"], (p) => page.go("insert.textFromFile", { path: p })) },
                { text: "signature", icon: "pen-nib", run: () => page.go("insert.signatureLine", {}) },
                { text: "line", icon: "minus", tip: "horizontal line", run: () => page.go("insert.horizontalLine") },
                { text: "date", icon: "calendar-blank", run: () => page.go("insert.dateTime", { update: false }) },
                { text: "page number", icon: "hash", tip: "at the bottom of every page", run: () => page.go("insert.pageNumber", { position: "bottom", align: "center" }) },
                { text: "header", icon: "arrow-line-up", run: () => page.go("insert.editHeader") },
                { text: "footer", icon: "arrow-line-down", run: () => page.go("insert.editFooter") }
            ]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        fold: true
        icon: "chart-line"
        text: "chart"
        Choices { columns: 3; faceH: Theme.px(48); model: [["column", "column"], ["stacked", "columnStacked"], ["bar", "bar"], ["stacked bar", "barStacked"], ["line", "line"], ["area", "area"], ["pie", "pie"], ["doughnut", "doughnut"], ["scatter", "scatter"]].map(k => ({ text: k[0], k: k[1], draw: ["chart", k[1].replace("Stacked", ""), k[1].indexOf("Stacked") > 0 ? "stacked" : "clustered"] })); onPicked: (i, m) => page.go("insert.chart", { type: m.k, legend: "bottom" }) }
    }
    Part {
        fold: true
        icon: "tree-structure"
        text: "diagram"
        Choices {
            columns: 2
            faceH: Theme.px(66)
            model: [["list", "basicList"], ["process", "process"], ["cycle", "cycle"], ["hierarchy", "hierarchy"], ["pyramid", "pyramid"], ["radial", "radial"], ["matrix", "matrix"], ["Venn", "venn"]].map(k => ({ text: k[0], k: k[1], arg: { put: true, aspect: 1.8, run: [["insert.smartArt", { layout: k[1] }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("insert.smartArt", { layout: m.k })
        }
    }
    Part {
        id: deco
        fold: true
        icon: "=characterstyles"
        text: "WordArt"
        property string bent: ""
        Field { id: said; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Your text"; onEscaped: page.app.back() }
        Label { name: "shape" }
        Choices {
            columns: 4
            faceH: Theme.px(34)
            model: [["", "straight"], ["textArchUp", "arch up"], ["textArchDown", "arch down"], ["textWave1", "wave"], ["textSlantUp", "slant up"], ["textInflate", "inflate"], ["textChevron", "chevron"], ["textCircle", "circle"]].map(k => ({ tip: k[1], k: k[0], on: deco.bent === k[0], arg: { put: true, aspect: 1.7, run: [["insert.wordArt", Object.assign({ text: "Words", style: "solid" }, k[0].length ? { transform: k[0] } : {})]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => deco.bent = m.k
        }
        Label { name: "style" }
        Choices {
            columns: 2
            faceH: Theme.px(44)
            model: ["solid", "outlined", "hollow", "gradient", "shadowed", "glowing", "reflected", "sunset"].map(k => ({ text: k, k: k, arg: { word: "Words", aspect: 2.6, run: [["format.textEffects", { style: k }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("insert.wordArt", Object.assign({ text: said.text.trim() || "Your text", style: m.k }, deco.bent.length ? { transform: deco.bent } : {}))
        }
    }
    Part {
        id: pics
        fold: true
        icon: "smiley"
        text: "icons"
        property var all: []
        readonly property string q: look.text.trim().toLowerCase()
        readonly property var found: all.filter(x => !q.length || x.name.toLowerCase().indexOf(q) >= 0 || x.keywords.some(k => k.indexOf(q) === 0))
        onOpenChanged: load()
        Component.onCompleted: load()
        function load() { if (open && !all.length) office.run("insert.icon", {}, (v) => { if (v) all = v.icons }) }
        Field { id: look; width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Search icons"; onEscaped: page.app.back() }
        Txt { visible: pics.all.length > 0 && !pics.found.length; text: "No icons found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices {
            columns: 6
            faceH: Theme.px(34)
            model: pics.found.slice(0, 36).map(x => ({ tip: x.name, k: x.id, arg: { put: true, aspect: 1, run: [["insert.icon", { id: x.id }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("insert.icon", { id: m.k, size: 48 })
        }
    }
    Part {
        id: refs
        fold: true
        icon: "bookmark-simple"
        text: "cross-references"
        property var targets: ({})
        property string to: "heading"
        property string show: "text"
        readonly property var found: targets[to] || []
        function load() { if (open) office.ask("places", {}, (v) => { if (v) targets = v }) }
        onOpenChanged: load()
        Component.onCompleted: load()
        Connections { target: page.app; function onDocChanged() { late.restart() } }
        Timer { id: late; interval: 400; onTriggered: refs.load() }
        Label { name: "new bookmark" }
        Field { id: bm; width: parent.width; implicitHeight: Theme.px(28); icon: "bookmark-simple"; placeholder: "Bookmark name"; onAccepted: { const n = text.trim().replace(/\s+/g, "_"); if (n.length) page.app.run("insert.bookmark", { name: n }, () => { bm.text = ""; refs.load(); page.app.back() }) } onEscaped: page.app.back() }
        Label { name: "insert reference to" }
        Choices { columns: 3; model: [["heading", "heading"], ["bookmark", "bookmark"], ["figure", "figure"], ["table", "table"], ["equation", "equation"]].map(k => ({ text: k[0], k: k[1], on: refs.to === k[1] })); onPicked: (i, m) => refs.to = m.k }
        Choices { columns: 4; model: [["text", "text"], ["page", "page"], ["number", "number"], ["above", "aboveBelow"]].map(k => ({ text: k[0], k: k[1], tip: k[1] === "aboveBelow" ? "“above” or “below”" : "", on: refs.show === k[1] })); onPicked: (i, m) => refs.show = m.k }
        Txt { visible: !refs.found.length; text: "None in this document"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: refs.found
            delegate: ListRow {
                required property var modelData
                strong: false
                text: modelData.text
                tip: "insert reference"
                onClicked: page.go("insert.crossReference", { to: refs.to, target: modelData.target, show: refs.show })
                tools: SmallButton { visible: refs.to === "bookmark"; icon: "trash"; tip: "delete bookmark"; onClicked: page.app.run("insert.deleteBookmark", { name: modelData.target }, () => refs.load()) }
            }
        }
    }
    Part {
        fold: true
        icon: "calendar-blank"
        text: "fields"
        Choices {
            list: true
            columns: 2
            model: [{ text: "current date", icon: "calendar-blank", id: "insert.dateField" }, { text: "current time", icon: "clock", id: "insert.timeField" }].concat([["title", "Title"], ["author", "Author"], ["subject", "Subject"], ["keywords", "Keywords"]].map(k => ({ text: k[0], tip: "document " + k[0], icon: "tag", id: "insert.docProperty", p: { name: k[1] } })))
            onPicked: (i, m) => page.go(m.id, m.p)
        }
        Label { name: "date as text" }
        Choices { columns: 2; raw: true; model: ["d MMMM yyyy", "MMMM d, yyyy", "yyyy-MM-dd", "M/d/yyyy"].map(f => ({ text: Qt.formatDate(new Date(), f), f: f })); onPicked: (i, m) => page.go("insert.dateTime", { format: m.f, update: false }) }
    }
    Part {
        icon: "link"
        text: "link"
        context: (office.state.letters || {}).link ? "linked" : ""
        Field { id: url; width: parent.width; implicitHeight: Theme.px(28); icon: "link"; placeholder: "Web or email address"; text: (office.state.letters || {}).link || ""; onAccepted: add(); onEscaped: page.app.back()
                function add() { let u = text.trim(); if (!u.length) return; if (!/^[a-z][a-z0-9+.-]*:/i.test(u)) u = (u.indexOf("@") > 0 ? "mailto:" : "https://") + u; page.go("insert.link", { url: u }) } }
        Choices { columns: 2; model: [{ text: "add link", enabled: url.text.trim().length > 0 }, { text: "remove link", enabled: !!(office.state.letters || {}).link }]; onPicked: (i) => i ? page.go("insert.removeLink") : url.add() }
    }
    Part {
        icon: "shapes"
        text: "shape"
        Choices {
            flat: true
            columns: 7
            model: [["rectangle", "rectangle", "rectangle"], ["roundedRectangle", "square", "rounded rectangle"], ["ellipse", "circle", "ellipse"], ["triangle", "triangle", "triangle"], ["line", "line-segment", "line"], ["arrow", "arrow-right", "arrow"], ["star", "star", "star"]].map(k => ({ icon: k[1], tip: k[2], k: k[0] }))
            onPicked: (i, m) => page.go("insert.shape", { kind: m.k, width: 144, height: m.k === "line" || m.k === "arrow" ? 0 : 96, fill: m.k === "line" || m.k === "arrow" ? undefined : "E6EBD5", stroke: "4F5A12" })
        }
    }
    Part {
        icon: "hash"
        text: "symbol"
        Choices {
            columns: 8
            raw: true
            model: ["–", "—", "…", "·", "×", "÷", "±", "≈", "≠", "≤", "≥", "→", "←", "↔", "°", "′", "″", "µ", "§", "¶", "†", "‡", "•", "✓", "©", "®", "™", "€", "£", "½", "¼", "∞"].map(c => ({ text: c }))
            onPicked: (i, m) => page.go("insert.symbol", { char: m.text })
        }
    }
}
