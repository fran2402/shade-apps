import QtQuick
import Shade
import ShadeOffice

// What is cited: the document's own list of sources, cited with a click; and its notes and lists.
PanelPage {
    id: page
    required property var app
    readonly property var all: office.state.sources || []
    readonly property var notes: (office.state.section || {}).notes || ({})
    property bool adding: false
    function byline(x) { const n = (x.author || x.corporate || x.tag).split(";").map(a => a.split(",")[0].trim()).filter(a => a.length); return (n.length > 2 ? n[0] + " et al." : n.join(" & ")) + (x.year ? " " + x.year : "") }
    function add() {
        const a = who.text.trim(), t = title.text.trim();
        if (!a.length && !t.length) return;
        const base = ((a.split(/[,;\s]/)[0] || t.split(" ")[0]).normalize("NFD").replace(/[^A-Za-z0-9]/g, "") || "Source") + year.text.trim();
        let tag = base, n = 1;
        while (all.some(s => s.tag === tag)) tag = base + String.fromCharCode(97 + n++ - 1);
        app.run("references.sources", { add: { tag: tag, kind: journal.text.trim().length ? "JournalArticle" : "Book", author: a, title: t, year: year.text.trim(), journal: journal.text.trim(), doi: doi.text.trim() } }, () => {
            for (const f of [who, title, year, journal, doi]) f.text = "";
            adding = false;
            app.run("references.citation", { tag: tag });
            app.back();
        });
    }
    Part {
        icon: "books"
        text: "sources"
        context: page.all.length ? String(page.all.length) : ""
        tools: SmallButton { icon: page.adding ? "x" : "plus"; tip: page.adding ? "cancel" : "add source"; onClicked: { page.adding = !page.adding; if (page.adding) who.input.forceActiveFocus() } }
        Txt { visible: !page.all.length && !page.adding; width: parent.width; wrapMode: Text.Wrap; text: "Add a source, then click it to insert a citation."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Column {
            visible: page.adding
            width: parent.width
            spacing: Theme.px(4)
            component F: Field { width: parent.width; implicitHeight: Theme.px(28); onAccepted: page.add(); onEscaped: { page.adding = false; page.app.back() } }
            F { id: who; placeholder: "Authors" }
            F { id: title; placeholder: "Title" }
            F { id: journal; placeholder: "Journal (optional)" }
            Row { width: parent.width; spacing: Theme.px(4); F { id: year; width: Theme.px(70); placeholder: "Year" } F { id: doi; width: parent.width - Theme.px(74); placeholder: "DOI" } }
            Button { compact: true; kind: "primary"; text: "add & cite"; enabled: who.text.trim().length + title.text.trim().length > 0; onClicked: page.add() }
        }
        Repeater {
            model: page.all
            delegate: ListRow {
                required property var modelData
                text: page.byline(modelData)
                note: modelData.title
                tip: "insert citation"
                onClicked: { page.app.run("references.citation", { tag: modelData.tag }); page.app.back() }
                tools: SmallButton { icon: "trash"; tip: "delete source"; onClicked: page.app.run("references.sources", { remove: modelData.tag }) }
            }
        }
        Label { name: "citation style" }
        Choices { columns: 3; raw: true; model: ["APA", "MLA", "Chicago", "IEEE", "Harvard"].map(n => ({ text: n, on: String(page.app.doc.citeStyle || "").replace(" (Anglia)", "") === n })); onPicked: (i, m) => page.app.run("references.citationStyle", { style: m.text }) }
        Choices { list: true; columns: 1; model: [{ text: "insert bibliography", icon: "books" }]; onPicked: { page.app.run("references.bibliography", {}); page.app.back() } }
    }
    Part {
        icon: "asterisk"
        text: "footnotes & endnotes"
        Choices { list: true; columns: 1; model: [{ text: "footnote", icon: "asterisk", tip: "Ctrl+Alt+F", id: "references.footnote" }, { text: "endnote", icon: "note", id: "references.endnote" }]; onPicked: (i, m) => { page.app.run(m.id, {}); page.app.back() } }
        Label { name: "numbering" }
        Choices { columns: 5; raw: true; model: [["1", "decimal"], ["i", "lowerRoman"], ["I", "upperRoman"], ["a", "lowerLetter"], ["A", "upperLetter"]].map(k => ({ text: k[0], k: k[1], on: page.notes.numFmt === k[1] })); onPicked: (i, m) => page.app.run("references.noteOptions", { kind: "footnote", numFmt: m.k }) }
        Choices { columns: 3; model: [["continuous", "continuous"], ["per section", "eachSect"], ["per page", "eachPage"]].map(k => ({ text: k[0], k: k[1], on: page.notes.numRestart === k[1] })); onPicked: (i, m) => page.app.run("references.noteOptions", { kind: "footnote", numRestart: m.k }) }
        Choices { list: true; columns: 1; model: [{ text: "convert to endnotes", icon: "arrow-line-down", p: { to: "endnote" } }, { text: "convert to footnotes", icon: "arrow-line-up", p: { to: "footnote" } }]; onPicked: (i, m) => page.app.run("references.convertNotes", m.p) }
    }
    Part {
        fold: true
        icon: "magnifying-glass"
        text: "index"
        Field { id: entry; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Index entry"; onAccepted: { if (!text.trim().length && (office.state.sel || {}).empty !== false) { page.app.say("Select a word or type an index entry", "warn"); return } page.app.run("references.markEntry", text.trim().length ? { entry: text.trim() } : {}, () => { entry.text = ""; page.app.say("Index entry added", "done"); page.app.back() }) } onEscaped: page.app.back() }
        Choices { list: true; columns: 1; model: [{ text: "mark index entry", icon: "bookmark-simple" }, { text: "insert index", icon: "list-dashes" }, { text: "update index", icon: "arrows-clockwise" }]; onPicked: (i) => { if (i === 0) entry.accepted(); else { page.app.run(i === 1 ? "references.index" : "references.updateIndex", i === 1 ? { columns: 2, headings: true } : {}); page.app.back() } } }
    }
    Part {
        icon: "list-dashes"
        text: "figures & tables"
        Choices {
            list: true; columns: 1
            model: [{ text: "list of figures", icon: "images", id: "references.tableOfFigures", p: { label: "Figure" } }, { text: "list of tables", icon: "table", id: "references.tableOfFigures", p: { label: "Table" } }, { text: "update all fields", icon: "arrows-clockwise", id: "references.updateFields", p: { all: true } }]
            onPicked: (i, m) => { page.app.run(m.id, m.p); page.app.back() }
        }
    }
}
