import QtQuick
import Shade
import ShadeOffice
import ShadeWrite

// shade write: a document on WordCraft's engine. The paper is in Paper.qml, a page per tool beside it.
Suite {
    id: win
    app: "write"
    appName: "Writer"
    noun: "document"
    suffix: "docx"
    canLock: true
    openGlobs: ["*.docx", "*.docm", "*.dotx", "*.doc", "*.odt", "*.rtf", "*.md", "*.txt", "*.html"]
    exports: [
        { text: "PDF", ext: "pdf", icon: "file-pdf", run: (p, then) => win.run("file.exportPdf", { path: p }, then) },
        { text: "PNG (this page)", ext: "png", icon: "image", run: (p, then) => win.run("file.exportPng", { path: p, page: ((office.state.place || {}).page || 0) + 1, scale: 3 }, then) },
        ...[["OpenDocument", "odt"], ["rich text", "rtf"], ["web page", "html"], ["Markdown", "md"], ["plain text", "txt"]].map(k => ({ text: k[0], ext: k[1], icon: "file-text", run: (p, then) => win.run("file.save", { path: p, copy: true }, then) }))
    ]
    starts: [
        { text: "blank document", icon: "file", arg: {} },
        { text: "letter", icon: "envelope-simple", arg: { template: "letter" } },
        { text: "report", icon: "article", arg: { template: "report" } },
        { text: "Résumé", icon: "user", arg: { template: "resume" } }
    ]
    tools: [
        { key: "font", icon: "text-aa", tip: "font & styles", page: fontPage },
        { key: "paragraph", icon: "paragraph", tip: "paragraph & lists", page: paragraphPage },
        { key: "styles", icon: "=paragraphstyles", tip: "headings & numbering", page: stylePage },
        { key: "color", icon: "palette", tip: "color & paper", page: colorPage },
        { key: "insert", icon: "plus-circle", tip: "insert", page: insertPage },
        { key: "equation", icon: "function", tip: "equations", page: equationPage },
        { key: "object", icon: "image", tip: "pictures & shapes", page: objectPage },
        { key: "sources", icon: "books", tip: "references", page: sourcesPage },
        { key: "review", icon: "chat-circle-text", tip: "comments & changes", page: reviewPage },
        { key: "setup", icon: "file", tip: "page setup", page: setupPage }
    ]
    side: Component { Outline { app: win } }
    finder: ({
        find: (text, o, then) => office.ask("find", Object.assign({ text: text }, o), (v, e) => then(v && !e.length ? v.count : 0)),
        step: (by) => office.ask("findStep", { by: by }),
        replace: (text, by, all, o, then) => win.run(all ? "edit.replaceAll" : "edit.replace", Object.assign({ text: text, "with": by }, o), (v) => then(v && (v.count !== undefined ? v.count : v.replaced) || 0))
    })
    Component.onCompleted: { office.ask("paper", { color: Store.value("write/paper", "cream") }); for (const w of words) office.run("review.addToDictionary", { word: w }) }
    typing: paper.typing
    offer: () => paper.offerHere()
    leaveTool: () => paper.leaveTool()

    readonly property alias paper: paper
    readonly property var fmt: office.state.format || ({})
    readonly property var look: (office.state.para || {}).look || ({})
    readonly property var object: (office.state.sel || {}).object || null
    readonly property bool cited: false
    function set(props) { run("format.set", { props: props }) }
    function paraCommand(props) { return ["para.set", { props: props }] }
    function setPara(props) { run("para.set", { props: props }) }
    function hex(c) { return !c || c === "auto" || c === "Auto" ? "" : c.Rgb || typeof c === "object" ? "#" + Array.from(c.Rgb || c).map(n => n.toString(16).padStart(2, "0")).join("") : "#" + String(c).replace("#", "").toLowerCase() }
    function goTo(pos) { office.ask("go", { pos: pos }); back() }

    // copied cells as a chart takes them: names across the top and down the side, numbers in it
    function copiedTable() {
        const rows = String(office.clipboard().text || "").replace(/\r/g, "").split("\n").filter(l => l.trim().length).map(l => l.split("\t"));
        const num = (t) => { const n = Number(String(t).replace(/[,\s$€£%]/g, "")); return String(t).trim().length && !isNaN(n) ? n : null };
        if (rows.length < 2 || rows[0].length < 2 || rows[1].slice(1).every(t => num(t) === null)) { say("Copy a table first, with names in its first row and column", "warn"); return null }
        return { categories: rows.slice(1).map(r => r[0]), series: rows[0].slice(1).map((n, i) => ({ name: n, values: rows.slice(1).map(r => num(r[i + 1])) })) };
    }
    readonly property var caretCell: (office.state.para || {}).cell || [0, 0]

    // ── the clipboard
    function copy(cut) { run(cut ? "edit.cut" : "edit.copy", {}, (v) => { if (v && v.text !== undefined) office.toClipboard(v) }) }
    function paste(plain) { const c = office.clipboard(); if (Object.keys(c).length) office.ask("paste", Object.assign(c, { plain: plain === true })) }
    function insertPicture(p) { run("insert.picture", { path: p }, () => office.ask("mark", {}, () => { tool = "object"; back() })) }
    function choosePicture() { choose("open", ["--title", "insert picture", "--accept", "insert", "--filters", JSON.stringify([{ name: "Pictures", globs: ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.svg", "*.bmp", "*.tif", "*.tiff"] }]), Os.home + "/Pictures"], insertPicture) }
    onPictureDropped: (p) => insertPicture(p)

    // choosing a picture brings its tools, and leaving it what was out before
    property string toolBefore: ""
    onObjectChanged: {
        if (object && tool !== "object") { toolBefore = tool; tool = "object" }
        else if (!object && toolBefore.length) { if (tool === "object") tool = toolBefore; toolBefore = "" }
    }
    readonly property bool inEquation: ((office.state.caret || {}).equation || null) !== null
    property string toolBeforeEq: ""
    onInEquationChanged: {
        if (inEquation && tool !== "equation") { toolBeforeEq = tool; tool = "equation" }
        else if (!inEquation && toolBeforeEq.length) { if (tool === "equation") tool = toolBeforeEq; toolBeforeEq = "" }
    }

    Component { id: fontPage; FontPage { app: win } }
    Component { id: paragraphPage; ParagraphPage { app: win } }
    Component { id: stylePage; StylePage { app: win } }
    Component { id: colorPage; ColorPage { app: win } }
    Component { id: insertPage; InsertPage { app: win } }
    Component { id: equationPage; EquationPage { app: win } }
    Component { id: objectPage; ObjectPage { app: win } }
    Component { id: sourcesPage; SourcesPage { app: win } }
    Component { id: reviewPage; ReviewPage { app: win } }
    Component { id: setupPage; SetupPage { app: win } }

    Shortcut { sequences: Keymap.cut; onActivated: win.copy(true) }
    Shortcut { sequences: Keymap.copy; onActivated: win.copy(false) }
    Shortcut { sequences: Keymap.paste; onActivated: win.paste() }
    Shortcut { sequence: "Ctrl+Shift+V"; onActivated: win.paste(true) }
    Shortcut { sequences: Keymap.selectAll; onActivated: win.run("select.all") }
    Shortcut { sequences: Keymap.bold; onActivated: win.run("format.bold") }
    Shortcut { sequences: Keymap.italic; onActivated: win.run("format.italic") }
    Shortcut { sequences: Keymap.underline; onActivated: win.run("format.underline") }
    Shortcut { sequences: Keymap.strike; onActivated: win.run("format.strikethrough") }
    Shortcut { sequences: Keymap.link; onActivated: win.showTool("insert") }
    Shortcut { sequences: Keymap.heading(1); onActivated: win.run("styles.apply", { style: "Heading1" }) }
    Shortcut { sequences: Keymap.heading(2); onActivated: win.run("styles.apply", { style: "Heading2" }) }
    Shortcut { sequences: Keymap.heading(3); onActivated: win.run("styles.apply", { style: "Heading3" }) }
    Shortcut { sequence: "Ctrl+Alt+N"; onActivated: win.run("styles.apply", { style: "Normal" }) }
    Shortcut { sequence: "Ctrl+Alt+M"; onActivated: paper.comment() }
    Shortcut { sequence: "Ctrl+Alt+F"; onActivated: win.run("references.footnote", {}) }
    Shortcut { sequence: "Alt+="; onActivated: win.run("insert.equation", {}) }
    Shortcut { sequence: "Ctrl+Shift+E"; onActivated: win.run("review.trackChanges") }
    Shortcut { sequence: "Ctrl+Shift+."; onActivated: win.run("format.growFont") }
    Shortcut { sequence: "Ctrl+Shift+,"; onActivated: win.run("format.shrinkFont") }
    Shortcut { sequences: Keymap.zoomIn; onActivated: paper.zoomBy(1.15) }
    Shortcut { sequences: Keymap.zoomOut; onActivated: paper.zoomBy(1 / 1.15) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: paper.chosen = 0 }
    Shortcut { sequences: Keymap.zoomPage; onActivated: paper.wholePage() }

    Paper { id: paper; anchors.fill: parent; app: win }
}
