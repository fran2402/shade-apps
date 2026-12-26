import QtQuick
import Shade
import ShadeOffice

// Headings and the other styles as what they are: changed here, changed everywhere they are used.
PanelPage {
    id: page
    required property var app
    readonly property var engine: office
    readonly property string numbered: { const n = (office.state.doc || {}).headings; if (!n || !n.length) return ""; const t = n[0][1]; return /^Chapter/.test(t) ? "chapter" : /^Article/.test(t) ? "article" : n[0][0] === "upperRoman" ? "outlineHeadings" : n[1] && n[1][1].indexOf("%1") >= 0 ? "headings" : "" }
    readonly property var styles: office.state.styles || []
    readonly property var now: styles.find(s => s.id === app.fmt.style) || null
    function go(id, p) { app.run(id, p || {}); app.back() }
    Part {
        icon: "=paragraphstyles"
        text: "styles"
        context: page.now ? page.now.name : ""
        StyleList { app: page.app; onUse: (id) => page.go("styles.apply", { style: id }) }
        Choices {
            list: true
            columns: 1
            model: [{ text: "update style to match", icon: "paint-roller", tip: "applies the selected formatting to everything in this style", enabled: page.now !== null }]
            onPicked: page.app.run("styles.updateToMatch", { style: page.now.id }, () => page.app.say("“" + page.now.name + "” updated", "done"))
        }
        Choices { visible: page.now !== null && page.now.own === true; list: true; columns: 1; model: [{ text: "delete this style", icon: "trash" }]; onPicked: page.go("styles.delete", { style: page.now.id }) }
        Field { id: name; width: parent.width; implicitHeight: Theme.px(28); placeholder: "New style name"; onAccepted: if (text.trim().length) page.app.run("styles.create", { name: text.trim(), fromSelection: true }, () => { name.text = ""; page.app.back() }); onEscaped: page.app.back() }
    }
    Part {
        icon: "list-numbers"
        text: "heading numbering"
        Choices {
            columns: 2
            faceH: Theme.px(54)
            model: [[["1", "1.1", "1.1.1"], "headings", "numbers"], [["Chapter 1", "1.1", "1.1.1"], "chapter", "chapters"], [["Article I.", "1.01", "(a)"], "article", "articles"], [["I.", "A.", "1."], "outlineHeadings", "outline"]].map(k => ({ text: k[2], draw: ["list"].concat(k[0], [[0, 1, 2]]), k: k[1], on: page.numbered === k[1] }))
            onPicked: (i, m) => page.go("list.multilevelPreset", { preset: m.k })
        }
    }
    Part {
        icon: "list-dashes"
        text: "table of contents"
        Choices {
            list: true
            columns: 1
            model: [{ text: "insert table of contents", icon: "list-dashes", id: "references.toc", p: { title: "Contents", levels: 3 } }, { text: "update", icon: "arrows-clockwise", id: "references.updateToc", p: {} }, { text: "remove", icon: "trash", id: "references.removeToc", p: {} }]
            onPicked: (i, m) => page.go(m.id, m.p)
        }
    }
    Part {
        icon: "swatches"
        text: "document formatting"
        Label { name: "paragraph spacing" }
        Choices { columns: 3; faceH: Theme.px(44); model: [["none", "none", 0], ["compact", "compact", 0.2], ["tight", "tight", 0.35], ["open", "open", 0.55], ["relaxed", "relaxed", 0.75], ["double", "double", 1]].map(k => ({ text: k[0], k: k[1], draw: ["gap", k[2]], on: (office.state.doc || {}).spacing === k[1] })); onPicked: (i, m) => page.go("design.paragraphSpacing", { value: m.k }) }
        Choices { list: true; columns: 2; model: [{ text: "smaller text", icon: "minus", d: -10 }, { text: "larger text", icon: "plus", d: 10 }]; onPicked: (i, m) => page.go("design.scaleFontSizes", { percent: m.d }) }
        Label { name: "style set" }
        Choices {
            columns: 2
            faceH: Theme.px(95)
            // ("shaded" is left out: its headings come out in the color they stand on)
            model: [["plain", "default"], ["bold", "basic"], ["underlined", "lines"], ["italic", "casual"], ["centered", "centered"], ["capitals", "minimalist"]].map(k => ({ text: k[0], k: k[1], on: (office.state.doc || {}).styleSet === k[1], arg: { run: [["design.styleSet", { name: k[1] }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("design.styleSet", { name: m.k })
        }
    }
}
