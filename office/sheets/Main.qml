import QtQuick
import Shade
import ShadeOffice
import ShadeSheets

// shade sheets: a workbook on GridCraft's engine. The cells are in Sheet.qml, a page per tool beside
// it. What is being typed into a cell is kept here: the cell and the formula box show the same words.
Suite {
    id: win
    app: "sheets"
    appName: "Sheets"
    noun: "workbook"
    suffix: "xlsx"
    openGlobs: ["*.xlsx", "*.xlsm", "*.xltx", "*.xls", "*.ods", "*.csv", "*.tsv"]
    exports: [
        { text: "PDF", ext: "pdf", icon: "file-pdf", run: (p, then) => win.run("file.exportPdf", { path: p }, then) },
        { text: "CSV", ext: "csv", icon: "file-text", run: (p, then) => win.run("file.exportCsv", { path: p }, then) }
    ]
    starts: [{ text: "blank workbook", icon: "file", arg: {} }]
    tools: [
        { key: "number", icon: "hash", tip: "number format", page: numberPage },
        { key: "look", icon: "text-aa", tip: "cell format", page: lookPage },
        { key: "color", icon: "circle-half", tip: "color & conditional formatting", page: colorPage },
        { key: "insert", icon: "plus-circle", tip: "insert", page: insertPage },
        { key: "chart", icon: "chart-line", tip: "charts", page: chartPage },
        { key: "function", icon: "function", tip: "functions & named ranges", page: functionPage },
        { key: "data", icon: "funnel", tip: "sort & filter", page: dataPage },
        { key: "comment", icon: "chat-circle-text", tip: "comments", page: commentPage },
        { key: "sheet", icon: "eye", tip: "view & page setup", page: sheetPage }
    ]
    side: Component { Contents { app: win } }
    property var sought: ({})
    finder: ({
        whole: "whole cell",
        find: (text, o, then) => { win.sought = { what: text, matchCase: o.matchCase, wholeCell: o.wholeWord }; office.ask("find", Object.assign({}, win.sought), (v, e) => then(v && !e.length ? v.count : 0)) },
        step: (by) => office.ask("find", Object.assign({ back: by < 0 }, win.sought)),
        replace: (text, by, all, o, then) => win.run("edit.replace", { what: text, "with": by, matchCase: o.matchCase, wholeCell: o.wholeWord, all: all }, (v) => then(v && (v.count !== undefined ? v.count : v.replaced) || 0))
    })
    typing: sheet.typing
    offer: () => { const a = sheet.sel.rect; if (a) sheet.offer(sheet.placeX(a[0] + a[2] / 2), sheet.placeY(a[1] + a[3] / 2), { what: "cell" }) }
    leaveTool: () => sheet.leaveTool()
    readonly property alias sheet: sheet
    readonly property var sel: office.state.sel || ({ cell: "A1", r: 0, c: 0, col: "A", range: "A1", ranges: [], rects: [] })
    readonly property var look: office.state.look || ({})
    // the cells a formula refers to, told apart
    readonly property var refInks: [Theme.primary, Theme.secondary, Theme.orange, Theme.tertiary, Theme.green, Theme.red]
    function cellName(r, c) { let s = ""; for (let n = c + 1; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + (n - 1) % 26) + s; return s + (r + 1) }

    // ── typing into a cell
    property bool editing: false
    unfinished: editing
    settle: (then) => commit("", false, false, then)
    property bool quick: false              // begun by typing over it: arrows go on to the next cell
    property string draft: ""
    property int caret: 0
    property int pointed: -1                // where the reference the mouse is putting in begins
    property string from: ""                // cell, box: where it is typed
    signal placed()                         // caret and draft were set from here
    function begin(text, where) {
        if (!editing) {
            quick = text !== null;
            draft = text !== null ? text : (office.state.editing || {}).input || "";
            editing = true;
        }
        caret = draft.length;
        from = where;
        pointed = -1;
        office.ask("editing", { text: draft });
        placed();
    }
    function change(text, pos) {
        if (!editing || text === draft) { caret = pos; return }
        draft = text; caret = pos; pointed = -1;
        office.ask("editing", { text: draft });
    }
    function put(text, from, to) {
        draft = draft.slice(0, from) + text + draft.slice(to);
        caret = from + text.length;
        office.ask("editing", { text: draft });
        placed();
    }
    // whether the mouse on the sheet names a cell now, instead of leaving this one
    readonly property bool pointing: editing && draft.charAt(0) === "=" && (pointed >= 0 || /[=(,;:+\-*\/^&<>{ ]$/.test(draft.slice(0, caret)))
    function point(ref) {
        if (pointed < 0) { const at = caret; put(ref, at, at); pointed = at }
        else { const at = pointed; put(ref, at, caret); pointed = at }
    }
    function commit(move, back, fill, then) {
        if (!editing) { if (then) then(); return }
        office.ask("commit", { input: draft, move: move || undefined, back: back === true, fill: fill === true }, (v, e) => {
            // what isn't taken stays to be put right
            if (e.length) { say(plain(e.replace(/^confirm:/, "")), "warn"); return }
            editing = false; from = "";
            win.back();
            if (then) then();
        });
    }
    function cancel() { if (!editing) return; editing = false; from = ""; office.ask("editing", null); win.back() }

    function copy(cut) { office.ask("copy", { cut: cut === true }, (v, e) => { if (e.length) say(plain(e), "warn"); else if (v && v.text !== undefined) office.toClipboard(v) }) }
    function paste(plain) {
        const c = office.clipboard();
        if (c.text !== undefined || c.html) run("edit.paste", plain ? { text: c.text } : { text: c.text, html: c.html });
        else if (c.image) run("insert.picture", { base64: c.image, mime: "image/png" });
        else run("edit.paste", {});
    }
    function insertPicture(p) { run("insert.picture", { path: p }, () => back()) }
    function choosePicture() { choose("open", ["--title", "insert picture", "--accept", "insert", "--filters", JSON.stringify([{ name: "Pictures", globs: ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.bmp", "*.tif", "*.tiff"] }]), Os.home + "/Pictures"], insertPicture) }
    onPictureDropped: (p) => insertPicture(p)
    function goTo(ref) { commit("", false, false, () => { office.ask("go", { reference: ref }, (v, e) => { if (e.length) say("No cell or name called “" + ref + "”", "warn") }); back() }) }
    function format(code) { run("home.numberFormat", { format: code }) }

    // the chart whose settings are shown
    property int chartId: -1
    property string toolBefore: ""
    readonly property var chart: (office.state.charts || []).find(c => c.id === chartId) || null
    function pickChart(id) { chartId = id; if (tool !== "chart") toolBefore = tool; tool = "chart" }
    function dropChart() { if (chartId < 0) return false; chartId = -1; if (toolBefore.length && tool === "chart") tool = toolBefore; toolBefore = ""; return true }

    Component { id: numberPage; NumberPage { app: win } }
    Component { id: lookPage; LookPage { app: win } }
    Component { id: colorPage; ColorPage { app: win } }
    Component { id: insertPage; InsertPage { app: win } }
    Component { id: chartPage; ChartPage { app: win } }
    Component { id: functionPage; FunctionPage { app: win } }
    Component { id: dataPage; DataPage { app: win } }
    Component { id: commentPage; CommentPage { app: win } }
    Component { id: sheetPage; SheetPage { app: win } }

    Shortcut { sequences: Keymap.cut; onActivated: win.copy(true) }
    Shortcut { sequences: Keymap.copy; onActivated: win.copy(false) }
    Shortcut { sequences: Keymap.paste; onActivated: win.paste() }
    Shortcut { sequence: "Ctrl+Shift+V"; onActivated: win.paste(true) }
    Shortcut { sequences: Keymap.selectAll; onActivated: win.run("edit.selectAll") }
    Shortcut { sequences: Keymap.bold; onActivated: win.run("home.bold") }
    Shortcut { sequences: Keymap.italic; onActivated: win.run("home.italic") }
    Shortcut { sequences: Keymap.underline; onActivated: win.run("home.underline") }
    Shortcut { sequences: Keymap.strike; onActivated: win.run("home.strikethrough") }
    Shortcut { sequences: Keymap.rename; onActivated: win.begin(null, "cell") }
    Shortcut { sequences: Keymap.goTo; onActivated: win.showTool("function") }
    Shortcut { sequences: Keymap.link; onActivated: win.showTool("insert") }
    Shortcut { sequences: Keymap.nextView; onActivated: win.commit("", false, false, () => win.run("sheet.next")) }
    Shortcut { sequences: Keymap.previousView; onActivated: win.commit("", false, false, () => win.run("sheet.previous")) }
    Shortcut { sequence: "Alt+Down"; onActivated: sheet.choose() }
    Shortcut { sequence: "Alt+="; onActivated: win.run("formulas.autoSum") }
    Shortcut { sequences: Keymap.again; onActivated: win.run("edit.fillDown") }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: win.run("data.filter") }
    Shortcut { sequence: "Ctrl+Alt+M"; onActivated: win.showTool("comment") }
    Shortcut { sequences: Keymap.zoomIn; onActivated: sheet.zoomBy(1.1) }
    Shortcut { sequences: Keymap.zoomOut; onActivated: sheet.zoomBy(1 / 1.1) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: sheet.chosen = 1 }

    // what is in the cell, when the panel doesn't say it
    Loader {
        id: strip
        active: !win.leftShown || ["comment", "find", "file"].indexOf(win.tool) >= 0
        width: parent.width
        height: active ? Theme.px(38) : 0
        sourceComponent: Item { Formula { app: win; strip: true; x: Theme.s2; y: Theme.px(4); width: parent.width - 2 * x } }
    }
    Sheet { id: sheet; anchors.fill: parent; anchors.topMargin: strip.height; app: win }
}
