import QtQuick
import Shade
import ShadeOffice

// What the document is made of, and where in it the caret is.
PanelPage {
    id: s
    required property var app
    readonly property var heads: office.state.outline || []
    readonly property var here: office.state.place || ({ heading: null, page: 0 })
    readonly property var pages: office.state.pages || []
    function num(i) { return i === null || i === undefined || !pages[i] ? "" : String(pages[i][2]) }
    // what is cited in the part the caret is in, each once
    readonly property var cited: {
        const all = office.state.cites || [], src = office.state.sources || [], out = [], seen = {};
        const from = here.heading === null || here.heading === undefined ? -1 : heads[here.heading] ? heads[here.heading].pos.path[0] : -1;
        const next = heads[(here.heading === null || here.heading === undefined ? -1 : here.heading) + 1], to = next ? next.pos.path[0] : 1e9;
        for (const c of all) {
            if (c.pos.path[0] < from || c.pos.path[0] >= to || seen[c.tag]) continue;
            seen[c.tag] = true;
            out.push(Object.assign({ pos: c.pos }, src.find(x => x.tag === c.tag) || { tag: c.tag, title: "", author: c.tag, year: "" }));
        }
        return out;
    }
    function byline(x) {
        const names = (x.author || x.corporate || x.tag).split(";").map(a => a.split(",")[0].trim()).filter(a => a.length);
        return (names.length > 2 ? names[0] + " et al." : names.join(" & ")) + (x.year ? " " + x.year : "");
    }
    Part {
        icon: "list-dashes"
        text: "outline"
        context: s.pages.length ? s.num(s.here.page) + " / " + s.pages.length : ""
        Txt { visible: !s.heads.length; width: parent.width; wrapMode: Text.Wrap; text: "Headings appear here. Press Ctrl+1, 2 or 3 to add one."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: s.heads
            delegate: ListRow {
                required property var modelData
                required property int index
                on: s.here.heading === index
                indent: Math.min(4, modelData.level) * Theme.px(12)
                strong: modelData.level === 0 || on
                number: modelData.number.replace(/\.$/, "")
                text: modelData.text
                sub: s.num(modelData.page)
                onClicked: s.app.goTo(modelData.pos)
            }
        }
    }
    Part {
        visible: (office.state.sources || []).length > 0
        icon: "books"
        text: "citations"
        tools: SmallButton { icon: "plus"; tip: "add citation"; onClicked: s.app.showTool("sources") }
        Txt { visible: !s.cited.length; width: parent.width; wrapMode: Text.Wrap; text: "No citations in this section"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater { model: s.cited; delegate: ListRow { required property var modelData; text: s.byline(modelData); note: modelData.title || modelData.tag; onClicked: s.app.goTo(modelData.pos) } }
    }
    Part {
        visible: (office.state.figures || []).length > 0
        icon: "images"
        text: "figures"
        Repeater {
            model: office.state.figures || []
            delegate: ListRow {
                required property var modelData
                icon: modelData.kind === "Table" ? "table" : modelData.kind === "Equation" ? "function" : "image"
                strong: false
                text: modelData.text.replace(/^(Figure|Table|Equation)\s+/, "")
                sub: s.num(modelData.page)
                onClicked: s.app.goTo(modelData.pos)
            }
        }
    }
    Part {
        icon: "text-t"
        text: "word count"
        context: (office.state.words || 0).toLocaleString(Qt.locale(), "f", 0)
    }
}
