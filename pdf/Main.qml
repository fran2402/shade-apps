import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade
import ShadePdf

// shade pdf: a glass window (the compositor blurs behind it) with thumbnails, the pages, and the
// panel on the right (outline, annotations, bookmarks, search results, the document itself).
// Every open file is a tab; all changes are written into the PDF on save.
Window {
    id: win
    width: Store.number("pdf/width", 1500)
    height: Store.number("pdf/height", 960)
    minimumWidth: 720
    minimumHeight: 480
    visible: true
    color: Theme.windowTint
    title: doc.path.length ? (doc.dirty ? "• " : "") + doc.fileName + " — PDF Viewer" : "PDF Viewer"

    property bool showThumbs: Store.flag("pdf/thumbs", true)
    property bool showSide: Store.flag("pdf/side", true)
    property bool dark: Store.flag("pdf/dark", false)          // Ctrl+Shift+D
    property string tool: "select"
    property int inkIndex: 0
    readonly property var inks: [Theme.yellow, Theme.green, Theme.primary, Theme.tertiary, Theme.red]
    property var recent: Store.list("pdf/recent")
    property int hitIndex: -1
    property bool closing: false

    // ── tabs. A closed one is kept for the next file, never destroyed: nothing is left pointing at it
    component Tab: PdfDocument {
        id: tab
        property var place: null          // where it was left: { page, y, x, zoom, turn }
        property var past: []             // Back and Forward: before each jump
        property var future: []
        property bool rewritten: false    // on disk, with changes here that are not saved
        property var spot: null           // while the same file is read again
        property var bookmarks: []
        onLoaded: win.opened(tab)
        onFailed: (m) => toast.show(m, "warn")
        onHitsChanged: if (tab === win.doc && win.hitIndex < 0 && hits.length) { win.hitIndex = 0; win.showHit(); }
        onPagesChanged: if (tab === win.doc && !spot) { pages.clearSelection(); win.hitIndex = -1; if (finder.visible) win.search() }
        onRecognitionDone: (n, problem) => toast.show(problem.length ? problem : n === 0 ? "No pages without text" : "Text recognized on " + n + (n === 1 ? " page" : " pages"), problem.length ? "warn" : "done")
        // another program rewrote the file: follow it, unless that would drop what isn't saved
        onChangedOnDisk: dirty ? rewritten = true : win.reload(tab)
    }
    Tab { id: firstTab }
    Component { id: tabComponent; Tab {} }
    property var tabs: [firstTab]
    property var spare: []
    property int current: 0
    property Tab doc: firstTab
    property bool annotate: false                              // the second toolbar row
    readonly property var annotationTools: ["highlight", "underline", "strike", "note", "text", "ink", "rectangle", "ellipse", "line", "arrow", "eraser", "signature"]
    readonly property bool full: visibility === Window.FullScreen && !show.visible
    property int widthIndex: Store.number("pdf/inkWidth", 1)
    readonly property var keysOf: ({ v: "select", g: "hand", m: "area", h: "highlight", u: "underline", s: "strike", n: "note", t: "text", p: "ink",
                                      r: "rectangle", o: "ellipse", l: "line", a: "arrow", e: "eraser", i: "signature" })
    readonly property var widths: [1, 2, 4]
    property bool cover: Store.flag("pdf/cover", false)
    property var languages: []

    function opened(tab) {
        if (tab.path.length && !tab.locked && tab.pageCount) {
            tab.bookmarks = readBookmarks(tab.path);
            recent = Store.pushRecent("pdf/recent", tab.path);
        }
        if (tab !== doc) { tab.spot = null; return; }
        if (tab.spot) { if (tab.pageCount) respot.restart(); else tab.spot = null; return; }
        if (tab.locked) { passwordField.text = ""; passwordField.input.forceActiveFocus(); return; }
        if (!tab.pageCount) return;
        side.mode = tab.outline.length ? 0 : 4;
        tab.place = { page: Store.number("pdf/page/" + tab.path, 0), y: 0, x: 0, zoom: Store.number("pdf/zoom/" + tab.path, 0), turn: 0 };
        restore.restart();
    }
    // what is being typed belongs to the document it was typed into
    function settle() { if (pages.editing) pages.endEditing() }
    function select(i) {
        if (i < 0 || i >= tabs.length) return;
        settle();
        keepPlace();
        finder.dismiss();
        current = i;
        doc = tabs[i];
        hitIndex = -1;
        pages.currentHit = -1;
        if (doc.pageCount) restore.restart();
        else if (doc.locked) passwordField.input.forceActiveFocus();
    }
    function keepPlace() {
        if (!doc.pageCount || restore.running) return;
        remember();
        doc.place = Object.assign(pages.here(), { x: pages.contentX, zoom: pages.zoom, turn: pages.turn });
    }
    function newTab() {
        const t = spare.length ? spare[0] : tabComponent.createObject(win);
        spare = spare.slice(1);
        t.place = null; t.past = []; t.future = []; t.rewritten = false; t.bookmarks = [];
        tabs = tabs.concat([t]);
        select(tabs.length - 1);
    }
    function closeTab(i, sure) {
        const t = tabs[i];
        settle();
        if (t.dirty && !sure) { confirm.ask([t], () => closeTab(tabs.indexOf(t), true)); return; }
        if (tabs.length === 1) { win.closing = true; win.close(); return; }
        if (t === doc) select(i === tabs.length - 1 ? i - 1 : i + 1);
        tabs = tabs.filter(o => o !== t);
        current = tabs.indexOf(doc);
        t.close();
        spare = spare.concat([t]);
    }

    // ── bookmarks: this app's own, per file: [{ page, name }]
    function readBookmarks(path) { try { return JSON.parse(Store.value("pdf/bookmarks/" + path, "[]")) } catch (e) { return [] } }
    function setBookmarks(l) { doc.bookmarks = l.sort((a, b) => a.page - b.page); Store.setValue("pdf/bookmarks/" + doc.path, JSON.stringify(doc.bookmarks)) }
    function toggleBookmark(page) {
        const on = doc.bookmarks.some(b => b.page === page);
        if (on) { setBookmarks(doc.bookmarks.filter(b => b.page !== page)); return; }
        const part = doc.outline.filter(o => o.page >= 0 && o.page <= page).pop();
        setBookmarks(doc.bookmarks.concat([{ page: page, name: part ? part.title : "Page " + doc.pageLabel(page) }]));
        toast.show("Bookmark added", "done");
    }

    // ── Back and Forward
    function goBack() {
        if (!doc.past.length) return;
        doc.future = doc.future.concat([pages.here()]);
        const to = doc.past[doc.past.length - 1];
        doc.past = doc.past.slice(0, -1);
        pages.show(to);
    }
    function goForward() {
        if (!doc.future.length) return;
        doc.past = doc.past.concat([pages.here()]);
        const to = doc.future[doc.future.length - 1];
        doc.future = doc.future.slice(0, -1);
        pages.show(to);
    }

    function pick(t) {
        settle();
        if (annotationTools.includes(t) && !doc.editable) { toast.show("Annotations are available in PDF documents only", "warn"); return; }
        if (t === "signature" && !signature.hasOne) signature.begin();
        tool = t;
        if (annotationTools.includes(t)) annotate = true;
    }
    function rotateView(d) { const h = pages.here(); pages.turn = (pages.turn + d + 360) % 360; Qt.callLater(() => { fitIfWide(); pages.jump(h.page) }) }
    function setLayout(i) { const p = pages.currentPage; pages.perRow = i ? 2 : 1; cover = i === 2; Qt.callLater(() => { fitIfWide(); pages.jump(p) }) }
    function fitIfWide() { if (pages.rowWidth() > pages.width) fitWidth() }
    function toggleFull() { visibility = visibility === Window.FullScreen ? Window.Windowed : Window.FullScreen }
    property int before: Window.Windowed
    function present() {
        if (!doc.pageCount) return;
        settle();
        before = visibility;
        show.start(pages.currentPage);
        visibility = Window.FullScreen;
    }
    function search() { hitIndex = -1; pages.currentHit = -1; doc.search(find.text, matchCase.checked, wholeWords.checked) }
    function goToPage(t) {
        const l = doc.pageOfLabel(t), n = parseInt(t);
        const p = l >= 0 ? l : n >= 1 && n <= doc.pageCount ? n - 1 : -1;
        if (p < 0) toast.show("No page " + t, "warn"); else pages.go(p);
        pageInput.text = Qt.binding(() => doc.epoch >= 0 ? doc.pageLabel(pages.currentPage) : "");
    }
    function documentAct(what, detail) {
        settle();
        if (what === "saveAs") saveDialog.open();
        else if (what === "exportNotes") { if (doc.editable && doc.annotations.length) notesDialog.open(); }
        else if (what === "print") printOut();
        else if (what === "organize") organize.open(pages.currentPage);
        else if (what === "present") present();
        else if (what === "turnLeft") rotateView(-90);
        else if (what === "turnRight") rotateView(90);
        else if (what === "recognize") { if (languages.length) doc.recognize(detail); else toast.show("Tesseract is not installed. Install tesseract and a language such as tesseract-data-eng.", "warn"); }
    }

    // changes that aren't saved yet are printed too
    function printOut() {
        settle();
        const copy = Os.cacheDir("shade-print") + "/" + Date.now() + ".pdf", name = doc.path.replace(/^.*\//, "");
        if (!(doc.dirty ? doc.saveCopy(copy) && Os.print(copy, name, true) : Os.print(doc.path, name))) toast.show("Could not open the print dialog", "warn");
    }

    // ── reload in place: same zoom, same spot on the page, same search
    function where() { return { x: pages.contentX, y: pages.contentY, zoom: pages.zoom } }
    function save() {
        settle();
        if (!doc.dirty) return true;
        doc.spot = where();
        if (doc.save()) return true;
        doc.spot = null;
        return false;
    }
    function reload(tab) {
        tab.rewritten = false;
        tab.spot = where();
        if (tab === doc) { hitIndex = -1; pages.currentHit = -1; pages.clearSelection(); }
        tab.reload();
    }
    Timer {
        id: respot
        interval: 30
        onTriggered: {
            const s = doc.spot;
            doc.spot = null;
            if (!s) return;
            pages.zoom = s.zoom;
            pages.forceLayout();
            pages.contentX = pages.clampX(s.x);
            pages.contentY = pages.clampY(s.y);
            if (finder.visible && find.text.length) win.search();
        }
    }

    Component.onCompleted: if (startFile.length) doc.open(startFile)
    // once the window has its size: the zoom and page this file was left at (else fit width)
    Timer {
        id: restore
        interval: 30
        onTriggered: {
            const p = win.doc.place;
            if (!p) { win.fitWidth(); return; }
            pages.turn = p.turn;
            if (p.zoom > 0) pages.zoom = p.zoom; else win.fitWidth();
            pages.forceLayout();
            pages.show(p);
            pages.contentX = pages.clampX(p.x);
        }
    }
    onClosing: (close) => {
        settle();
        if (visibility !== Window.FullScreen) {
            Store.setValue("pdf/width", width);
            Store.setValue("pdf/height", height);
        }
        Store.setValue("pdf/cover", cover);
        Store.setValue("pdf/inkWidth", widthIndex);
        Store.setValue("pdf/thumbs", showThumbs);
        Store.setValue("pdf/side", showSide);
        Store.setValue("pdf/dark", dark);
        remember();
        const open = tabs.filter(t => t.dirty);
        if (open.length && !closing) { close.accepted = false; confirm.ask(open, () => { win.closing = true; win.close() }); }
    }

    function remember() {
        if (!doc.pageCount) return;
        Store.setValue("pdf/page/" + doc.path, pages.currentPage);
        Store.setValue("pdf/zoom/" + doc.path, pages.zoom);
    }
    function openFile(f) {
        const path = Os.expand(f), at = tabs.findIndex(t => t.path === path);
        if (at >= 0) { select(at); return; }
        if (doc.path.length && !doc.error.length) newTab();
        doc.open(f);
    }
    function fitWidth() {
        if (!doc.pageCount) return;
        const avail = pages.width - pages.gap * 4;
        pages.zoom = Math.max(0.25, Math.min(3, (avail - pages.gap * (pages.perRow - 1)) / (pages.wide(0) * pages.perRow * 96 / 72)));
    }
    function fitPage() {
        if (!doc.pageCount) return;
        const zh = (pages.height - pages.gap * 2.5) / (pages.high(0) * 96 / 72);
        const zw = (pages.width - pages.gap * 4 - pages.gap * (pages.perRow - 1)) / (pages.wide(0) * pages.perRow * 96 / 72);
        pages.zoom = Math.max(0.25, Math.min(zh, zw));
    }
    function showHit() {
        if (hitIndex < 0 || hitIndex >= doc.hits.length) return;
        const h = doc.hits[hitIndex];
        pages.currentHit = hitIndex;
        pages.jump(h.page, Math.max(0, h.y - Theme.px(120) / pages.ppt));
    }
    function stepHit(d) {
        if (!doc.hits.length) return;
        hitIndex = (hitIndex + d + doc.hits.length) % doc.hits.length;
        showHit();
    }

    FileDialog {
        id: openDialog
        title: "Open document"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Documents (*.pdf *.epub *.xps *.oxps *.cbz *.fb2 *.mobi)", "All files (*)"]
        onAccepted: { for (const f of selectedFiles) win.openFile(f.toString()) }
    }
    FileDialog {
        id: saveDialog
        title: "Save as"
        fileMode: FileDialog.SaveFile
        defaultSuffix: win.doc.path.split(".").pop()
        currentFolder: "file://" + encodeURI(win.doc.path.replace(/\/[^/]*$/, ""))
        onAccepted: { win.doc.spot = win.where(); if (win.doc.saveAs(selectedFile.toString())) toast.show("Saved as " + win.doc.fileName, "done"); else win.doc.spot = null }
    }
    FileDialog {
        id: notesDialog
        title: "Export annotations"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "md"
        nameFilters: ["Markdown (*.md)", "Text (*.txt)"]
        onAccepted: Os.write(Os.expand(selectedFile.toString()), win.doc.annotationsText()) ? toast.show("Annotations exported", "done") : toast.show("Could not write the file", "warn")
    }

    Toast { id: toast; parent: C.Overlay.overlay }

    // keyboard
    Shortcut { sequences: Keymap.open; onActivated: openDialog.open() }
    Shortcut { sequences: Keymap.find; onActivated: finder.show() }
    Shortcut { sequences: Keymap.save; onActivated: win.save() }
    Shortcut { sequences: Keymap.printOut; enabled: doc.pageCount > 0; onActivated: win.printOut() }
    Shortcut { sequences: Keymap.undo; onActivated: doc.undo() }
    Shortcut { sequences: Keymap.redo; onActivated: doc.redo() }
    Shortcut { sequences: Keymap.copy; enabled: pages.hasSelection; onActivated: doc.copyText(pages.selectionText()) }
    Shortcut { sequences: Keymap.selectAll; enabled: doc.pageCount > 0; onActivated: pages.selectAll() }
    Shortcut { sequences: Keymap.saveCopy; enabled: doc.pageCount > 0; onActivated: saveDialog.open() }
    Shortcut { sequences: Keymap.exportAs; onActivated: win.documentAct("exportNotes", "") }
    Shortcut { sequences: Keymap.newTab; onActivated: win.newTab() }
    Shortcut { sequences: Keymap.closeTab; onActivated: win.closeTab(win.current) }
    Shortcut { sequences: Keymap.nextView; onActivated: win.select((win.current + 1) % win.tabs.length) }
    Shortcut { sequences: Keymap.previousView; onActivated: win.select((win.current + win.tabs.length - 1) % win.tabs.length) }
    Shortcut { sequences: Keymap.goBack; onActivated: win.goBack() }
    Shortcut { sequences: Keymap.goForward; onActivated: win.goForward() }
    Shortcut { sequences: Keymap.goTo; enabled: doc.pageCount > 0 && !win.full; onActivated: { pageInput.forceActiveFocus(); pageInput.selectAll() } }
    Shortcut { sequences: Keymap.pin; enabled: doc.pageCount > 0; onActivated: win.toggleBookmark(pages.currentPage) }
    Shortcut { sequences: Keymap.turnLeft; onActivated: win.rotateView(-90) }
    Shortcut { sequences: Keymap.turnRight; onActivated: win.rotateView(90) }
    Shortcut { sequences: Keymap.present; onActivated: win.present() }
    Shortcut { sequences: Keymap.fullScreen; enabled: !show.visible; onActivated: win.toggleFull() }
    Shortcut { sequence: "Ctrl+Shift+O"; enabled: doc.editable; onActivated: organize.visible ? organize.shut() : win.documentAct("organize", "") }
    Shortcut { sequences: Keymap.zoomIn; onActivated: pages.zoomBy(1.15) }
    Shortcut { sequences: Keymap.zoomOut; onActivated: pages.zoomBy(1 / 1.15) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: win.fitWidth() }
    Shortcut { sequences: Keymap.zoomPage; onActivated: win.fitPage() }
    Shortcut { sequences: Keymap.findNext; onActivated: win.stepHit(1) }
    Shortcut { sequences: Keymap.findPrevious; onActivated: win.stepHit(-1) }
    Shortcut { sequence: "Ctrl+J"; enabled: Ai.can["pdf.ask"] && doc.pageCount > 0; onActivated: docAsk.open() }
    Shortcut { sequences: Keymap.back; onActivated: {
        if (show.visible) { show.end(); return }
        if (organize.visible) { organize.shut(); return }
        if (docAsk.visible) { if (docAsk.answer && docAsk.answer.busy) docAsk.stop(); else { docAsk.close(); pages.forceActiveFocus() } return }
        if (finder.visible) { finder.dismiss(); return }
        if (win.tool !== "select" || pages.hasSelection) { pages.clearSelection(); win.tool = "select" }
        else if (win.annotate) win.annotate = false;
        else if (win.full) win.toggleFull();
        pages.forceActiveFocus() } }
    Shortcut { sequences: Keymap.sidebar; onActivated: win.showThumbs = !win.showThumbs }
    Shortcut { sequence: "Ctrl+Shift+D"; onActivated: win.dark = !win.dark }
    Shortcut { sequences: Keymap.details; onActivated: win.showSide = !win.showSide }

    DropArea {
        anchors.fill: parent
        onDropped: (drop) => { for (const u of drop.urls) win.openFile(u.toString()) }
    }

    AppKeys { anchors.fill: parent }

    Item {
        id: root
        opacity: organize.visible || show.visible ? 0 : 1        // (not visible: false, which the panels' widths hang on)
        anchors.fill: parent
        anchors.leftMargin: Theme.padX
        anchors.rightMargin: Theme.padX
        // the toolbar sheds detail as the window narrows (thresholds = the rows' measured widths):
        // 0 everything · 1 icons only · 2 no inks or zoom steps · 3 just paging and the tools
        readonly property int level: width >= Theme.px(1280) ? 0 : width >= Theme.px(1070) ? 1
                                   : width >= Theme.px(780) ? 2 : 3

        // ── toolbar
        Row {
            id: toolbar
            visible: !win.full
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            spacing: Theme.px(6)
            enabled: doc.pageCount > 0
            opacity: enabled ? 1 : 0.4

            IconButton { compact: true; icon: "sidebar-simple"; checked: thumbs.visible; enabled: thumbs.fits; tip: "Pages (Ctrl+B)"; onClicked: win.showThumbs = !win.showThumbs }
            IconButton { compact: true; visible: root.level < 3; icon: "arrow-left"; tip: "Back (Alt+Left)"; enabled: doc.past.length > 0; onClicked: win.goBack() }
            IconButton { compact: true; visible: root.level < 3; icon: "arrow-right"; tip: "Forward (Alt+Right)"; enabled: doc.future.length > 0; onClicked: win.goForward() }
            Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; icon: "caret-left"; tip: "Previous page"; onClicked: pages.jump(Math.max(0, pages.currentPage - pages.perRow)) }
            Rectangle {
                height: Theme.controlSm
                width: pageRow.implicitWidth + Theme.px(20)
                radius: Theme.rControl
                color: Theme.inner
                Row {
                    id: pageRow
                    anchors.centerIn: parent
                    spacing: Theme.px(6)
                    Icon { name: "file-text"; size: Theme.px(13); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                    TextInput {
                        id: pageInput
                        text: doc.epoch >= 0 ? doc.pageLabel(pages.currentPage) : ""
                        color: Theme.textPrimary
                        font.family: Theme.font
                        font.styleName: ""
                        font.pixelSize: Theme.fsBody
                        font.weight: Theme.wStrong
                        selectByMouse: true
                        onAccepted: { win.goToPage(text); pages.forceActiveFocus() }
                        Keys.onEscapePressed: { text = Qt.binding(() => doc.epoch >= 0 ? doc.pageLabel(pages.currentPage) : ""); pages.forceActiveFocus() }
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: (doc.epoch >= 0 && doc.pageLabel(pages.currentPage) !== String(pages.currentPage + 1) ? "(" + (pages.currentPage + 1) + ") " : "") + "/ " + doc.pageCount
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsBody
                        font.weight: Theme.wBody
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
            IconButton { compact: true; icon: "caret-right"; tip: "Next page"; onClicked: pages.jump(Math.min(doc.pageCount - 1, pages.currentPage + pages.perRow)) }
            Divider { vertical: true; visible: root.level < 3; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; visible: root.level < 2; icon: "magnifying-glass-minus"; tip: "Zoom out (Ctrl+−)"; onClicked: pages.zoomBy(1 / 1.15) }
            Txt {
                visible: root.level < 3
                width: Theme.px(52)
                text: Math.round(pages.zoom * 100) + " %"
                horizontalAlignment: Text.AlignHCenter
                color: Theme.textPrimary
                font.pixelSize: Theme.fsBody
                font.weight: Theme.wStrong
                anchors.verticalCenter: parent.verticalCenter
            }
            IconButton { compact: true; visible: root.level < 2; icon: "magnifying-glass-plus"; tip: "Zoom in (Ctrl+=)"; onClicked: pages.zoomBy(1.15) }
            Button { compact: true; visible: root.level < 3; icon: "arrows-out-simple"; text: root.level ? "" : "width"; tip: "Fit width (Ctrl+0)"; onClicked: win.fitWidth() }
            Button { compact: true; visible: root.level < 3; icon: "corners-out"; text: root.level ? "" : "page"; tip: "Fit page (Ctrl+9)"; onClicked: win.fitPage() }
            Seg {
                visible: root.level < 3
                height: Theme.controlSm
                iconsOnly: true
                model: [{ text: "single page", icon: "file" }, { text: "two pages", icon: "columns" }, { text: "two pages with cover", icon: "book-open" }]
                currentIndex: pages.perRow === 1 ? 0 : win.cover ? 2 : 1
                onActivated: (i) => win.setLayout(i)
            }
        }

        Row {
            visible: !win.full
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            spacing: Theme.px(6)

            Row {
                spacing: Theme.px(6)
                enabled: doc.pageCount > 0
                opacity: enabled ? 1 : 0.4
                Seg {
                    height: Theme.controlSm
                    iconsOnly: true
                    model: [{ text: "select (V)", icon: "cursor-text" }, { text: "hand (G)", icon: "hand" }, { text: "copy area as image (M)", icon: "selection" }]
                    currentIndex: ["select", "hand", "area"].indexOf(win.tool)
                    onActivated: (i) => { win.pick(["select", "hand", "area"][i]); currentIndex = Qt.binding(() => ["select", "hand", "area"].indexOf(win.tool)) }
                }
                IconButton {
                    compact: true
                    icon: "pencil-line"
                    checked: win.annotate
                    enabled: doc.editable
                    tip: "Annotation tools"
                    onClicked: { win.annotate = !win.annotate; if (!win.annotate && win.annotationTools.includes(win.tool)) win.tool = "select" }
                }
                Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
                IconButton { compact: true; icon: "arrow-u-up-left"; tip: "Undo (Ctrl+Z)"; enabled: doc.canUndo; onClicked: doc.undo() }
                IconButton { compact: true; icon: "arrow-u-up-right"; tip: "Redo (Ctrl+Shift+Z)"; enabled: doc.canRedo; onClicked: doc.redo() }
                Button {
                    compact: true
                    icon: "floppy-disk"
                    text: root.level >= 2 ? "" : doc.dirty ? "save" : "saved"
                    kind: doc.dirty ? "primary" : "plain"
                    enabled: doc.editable && doc.dirty
                    tip: "Save (Ctrl+S)"
                    onClicked: win.save()
                }
                IconButton { compact: true; icon: "printer"; tip: "Print (Ctrl+P)"; onClicked: win.printOut() }
                IconButton { compact: true; icon: "moon"; checked: win.dark; tip: "Dark pages (Ctrl+Shift+D)"; onClicked: win.dark = !win.dark }
                IconButton { compact: true; icon: "magnifying-glass"; checked: finder.visible; tip: "Find (Ctrl+F)"; onClicked: finder.visible ? finder.dismiss() : finder.show() }
                IconButton { compact: true; icon: "sidebar"; checked: side.visible; enabled: side.fits; tip: "Document panel (Ctrl+I)"; onClicked: win.showSide = !win.showSide }
            }
            IconButton { compact: true; icon: "folder-open"; tip: "Open (Ctrl+O)"; onClicked: openDialog.open() }
        }

        // ── the annotation tools
        Row {
            id: toolRow
            visible: win.annotate && doc.editable && !win.full
            anchors.top: toolbar.bottom
            anchors.topMargin: Theme.s2
            anchors.right: parent.right
            spacing: Theme.px(6)
            Seg {
                height: Theme.controlSm
                iconsOnly: true
                model: [{ text: "highlight (H)", icon: "highlighter" }, { text: "underline (U)", icon: "text-underline" }, { text: "strikethrough (S)", icon: "text-strikethrough" },
                        { text: "note (N)", icon: "note-pencil" }, { text: "text box (T)", icon: "textbox" }, { text: "pen (P)", icon: "scribble-loop" },
                        { text: "rectangle (R)", icon: "rectangle" }, { text: "ellipse (O)", icon: "circle" }, { text: "line (L)", icon: "line-segment" },
                        { text: "arrow (A)", icon: "arrow-up-right" }, { text: "eraser (E)", icon: "eraser" }, { text: "signature (I)", icon: "pen-nib" }]
                currentIndex: win.annotationTools.indexOf(win.tool)
                onActivated: (i) => { win.pick(win.annotationTools[i]); currentIndex = Qt.binding(() => win.annotationTools.indexOf(win.tool)) }
            }
            Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
            Inks { ink: win.inks[win.inkIndex]; onPicked: (c, i) => win.inkIndex = i }
            Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
            Repeater {
                model: ["Thin", "Medium", "Thick"]
                delegate: Rectangle {
                    id: stroke
                    required property string modelData
                    required property int index
                    width: Theme.controlSm; height: Theme.controlSm
                    radius: Theme.rControl
                    color: index === win.widthIndex ? Theme.selBg : strokeArea.containsMouse ? Theme.hoverBg : Theme.inner
                    border.width: index === win.widthIndex ? Theme.selOutline : 0
                    border.color: Theme.primary
                    Rectangle { anchors.centerIn: parent; width: Theme.px(14); height: Theme.px(1 + stroke.index * 1.5); radius: height / 2; color: Theme.textPrimary }
                    MouseArea { id: strokeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.widthIndex = stroke.index }
                    Tip { target: strokeArea; text: stroke.modelData }
                }
            }
            Button { compact: true; visible: win.tool === "signature"; icon: "pencil-simple"; text: "change signature"; onClicked: signature.begin() }
        }

        Divider {
            id: rule
            visible: !win.full
            y: win.full ? -1 : (toolRow.visible ? toolRow.y + toolRow.height : toolbar.y + toolbar.height) + Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: -Theme.padX
            anchors.rightMargin: -Theme.padX
        }
        TabStrip {
            id: strip
            visible: win.tabs.length > 1 && !win.full
            anchors.top: rule.bottom
            anchors.topMargin: visible ? Theme.px(6) : 0
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? implicitHeight : 0
            addTip: "New tab (Ctrl+T)"
            current: win.current
            tabs: win.tabs.map(t => ({ text: t.path.length ? t.fileName : "New tab", icon: t.path.length ? "file-pdf" : "file", tip: t.path, changed: t.dirty }))
            onPicked: (i) => win.select(i)
            onClosed: (i) => win.closeTab(i)
            onAdded: win.newTab()
        }
        Divider {
            id: rule2
            visible: strip.visible
            anchors.top: strip.bottom
            anchors.topMargin: visible ? Theme.px(6) : 0
            height: visible ? implicitHeight : 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: -Theme.padX
            anchors.rightMargin: -Theme.padX
        }

        // ── thumbnails
        ListView {
            id: thumbs
            readonly property bool fits: root.width >= Theme.px(860)
            visible: win.showThumbs && doc.pageCount > 0 && fits && !win.full
            width: visible ? Theme.px(150) : 0
            anchors.top: rule2.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.leftMargin: -Theme.padX
            clip: true
            spacing: Theme.s3
            topMargin: Theme.s4
            bottomMargin: Theme.s4
            cacheBuffer: 1200
            model: doc.pageCount
            currentIndex: pages.currentPage
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: thumbs }
            delegate: Item {
                required property int index
                width: thumbs.width
                height: thumb.height + Theme.px(22)
                Rectangle {
                    id: thumb
                    property int rev: doc.epoch >= 0 ? doc.revision(index) : 0
                    Connections {
                        target: win.doc
                        function onPageChanged(p) { if (p === index) thumb.rev = win.doc.revision(p) }
                        function onPagesChanged() { thumb.rev = win.doc.revision(index) }
                    }
                    width: Theme.px(96)
                    height: doc.epoch >= 0 ? width * doc.pageHeight(index) / Math.max(1, doc.pageWidth(index)) : 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#ffffff"            // the pages as printed, also with dark pages (Ctrl+Shift+D)
                    Image {
                        anchors.fill: parent
                        asynchronous: true
                        smooth: true
                        source: doc.epoch < 0 ? "" : "image://page/" + doc.key + "/" + index + "/" + Math.round(thumb.width / Math.max(1, doc.pageWidth(index)) * Screen.devicePixelRatio * 1000) + "/" + thumb.rev
                    }
                }
                Rectangle {
                    anchors.fill: thumb
                    anchors.margins: -Theme.px(4)
                    color: "transparent"
                    radius: Theme.px(3)
                    border.width: Theme.selOutline
                    border.color: index === pages.currentPage ? Theme.primary : "transparent"
                }
                Txt {
                    anchors.top: thumb.bottom
                    anchors.topMargin: Theme.px(6)
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: doc.epoch >= 0 ? doc.pageLabel(index) : ""
                    color: index === pages.currentPage ? Theme.textPrimary : Theme.textFaint
                    font.pixelSize: Theme.fsCaption
                    font.weight: index === pages.currentPage ? Theme.wStrong : Theme.wBody
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pages.go(index)
                }
            }
        }
        Rectangle {
            visible: thumbs.visible
            width: 1
            color: Theme.divider
            anchors.left: thumbs.right
            anchors.top: rule2.bottom
            anchors.bottom: parent.bottom
        }

        // ── pages
        PageView {
            id: pages
            anchors.top: rule2.bottom
            anchors.bottom: parent.bottom
            anchors.left: thumbs.visible ? thumbs.right : parent.left
            anchors.leftMargin: thumbs.visible ? 1 : -Theme.padX
            anchors.right: side.visible ? side.left : parent.right
            anchors.rightMargin: side.visible ? Theme.padX : -Theme.padX
            visible: doc.pageCount > 0
            doc: win.doc
            dark: win.dark
            cover: win.cover
            tool: win.tool
            ink: win.inks[win.inkIndex]
            focus: true
            inkWidth: win.widths[win.widthIndex]
            onLeaving: { doc.past = doc.past.concat([pages.here()]).slice(-50); doc.future = [] }
            onTextRequested: (page, x, y, w, h, gx, gy) => noteBox.askText(page, x, y, w, h, gx, gy)
            onSignatureRequested: (page, x, y, w, h) => {
                if (!signature.hasOne) { signature.wanted = { page: page, x: x, y: y, w: w, h: h }; signature.begin(); return; }
                signature.place(doc, page, x, y, w, h, "#1a2a5a");
                win.tool = "select";
            }
            onAreaCopied: (ok) => { toast.show(ok ? "Image copied" : "Could not copy the area", ok ? "done" : "warn"); win.tool = "select" }
            onChoiceAsked: (f, gx, gy) => choices.ask(f, gx, gy)
            onNoteRequested: (page, x, y, gx, gy) => noteBox.ask(page, x, y, gx, gy)
            onNoteOpened: (note, gx, gy) => noteBox.show(note, gx, gy)
            onLinkOpened: (uri) => Qt.openUrlExternally(uri)
            onCurrentPageChanged: saveSpot.restart()
            Keys.onPressed: (e) => {
                if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return;
                if (e.key === Qt.Key_J || e.key === Qt.Key_Down) { pages.scrollBy(0, Theme.px(110)); e.accepted = true }
                else if (e.key === Qt.Key_K || e.key === Qt.Key_Up) { pages.scrollBy(0, -Theme.px(110)); e.accepted = true }
                else if (win.keysOf[e.text.toLowerCase()] && !(e.modifiers & Qt.ShiftModifier)) { win.pick(win.keysOf[e.text.toLowerCase()]); e.accepted = true }
                else if (e.key === Qt.Key_Home) { pages.go(0); e.accepted = true }
                else if (e.key === Qt.Key_End) { pages.go(doc.pageCount - 1); e.accepted = true }
                else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_Space) { pages.scrollBy(0, pages.height * 0.9); e.accepted = true }
                else if (e.key === Qt.Key_PageUp) { pages.scrollBy(0, -pages.height * 0.9); e.accepted = true }
                else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_5) { win.inkIndex = e.key - Qt.Key_1; e.accepted = true }
            }
            Timer { id: saveSpot; interval: 800; onTriggered: win.remember() }
        }

        // ── find in document: Ctrl+F opens it over the top right of the pages, Esc closes it
        Frost {
            id: finder
            source: pages
            visible: false
            z: 10
            anchors.top: rule2.bottom
            anchors.topMargin: Theme.s3
            anchors.right: pages.right
            anchors.rightMargin: Theme.s4
            width: findRow.implicitWidth + Theme.s2 * 2
            height: findRow.implicitHeight + Theme.s2 * 2

            function show() {
                if (!doc.pageCount) return;
                visible = true;
                find.input.forceActiveFocus();
                find.input.selectAll();
            }
            function dismiss() {
                visible = false;
                find.text = "";
                pages.forceActiveFocus();
            }

            Row {
                id: findRow
                anchors.centerIn: parent
                spacing: Theme.px(4)
                Field {
                    id: find
                    width: Math.min(Theme.px(260), root.width / 3)
                    height: Theme.controlSm
                    icon: "magnifying-glass"
                    placeholder: "Find"
                    onTextChanged: searchDelay.restart()
                    onAccepted: win.stepHit(1)
                    onEscaped: finder.dismiss()
                    Timer { id: searchDelay; interval: 250; onTriggered: win.search() }
                }
                Txt {
                    text: !find.text.length ? "" : doc.searching ? "…" : doc.hits.length ? (win.hitIndex + 1) + " / " + doc.hits.length : "No results"
                    color: Theme.textFaint
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                    width: Theme.px(64)
                    horizontalAlignment: Text.AlignHCenter
                    anchors.verticalCenter: parent.verticalCenter
                }
                IconButton { id: matchCase; compact: true; icon: "text-aa"; tip: "Match case"; onClicked: { checked = !checked; win.search() } }
                IconButton { id: wholeWords; compact: true; icon: "text-t"; tip: "Whole words"; onClicked: { checked = !checked; win.search() } }
                IconButton { compact: true; icon: "list-magnifying-glass"; tip: "List results"; enabled: side.fits; checked: side.visible && side.mode === 3; onClicked: { win.showSide = true; side.mode = 3 } }
                IconButton { compact: true; icon: "caret-up"; tip: "Previous result (Shift+F3)"; enabled: doc.hits.length > 0; onClicked: win.stepHit(-1) }
                IconButton { compact: true; icon: "caret-down"; tip: "Next result (F3)"; enabled: doc.hits.length > 0; onClicked: win.stepHit(1) }
                IconButton { compact: true; icon: "x"; tip: "Close (Escape)"; onClicked: finder.dismiss() }
            }
        }

        // ── the file changed on disk while there are unsaved annotations: reloading would drop them
        Frost {
            source: pages
            visible: doc.rewritten
            z: 10
            anchors.horizontalCenter: pages.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s4
            width: changedRow.implicitWidth + Theme.s2 * 2
            height: changedRow.implicitHeight + Theme.s2 * 2
            border.color: Theme.orange
            Row {
                id: changedRow
                anchors.centerIn: parent
                spacing: Theme.px(6)
                Icon { name: "warning-circle"; size: Theme.px(15); color: Theme.orange; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: "The file has changed on disk"
                    color: Theme.textPrimary
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsBody
                    anchors.verticalCenter: parent.verticalCenter
                }
                Item { width: Theme.s2; height: 1 }
                Button { compact: true; kind: "danger"; icon: "arrow-clockwise"; text: "reload"; tip: "Discard unsaved changes and reload"; onClicked: win.reload(doc) }
                IconButton { compact: true; icon: "x"; tip: "Keep this version"; onClicked: doc.rewritten = false }
            }
        }

        // ── ask this document (Ctrl+J): over the foot of the pages
        DocAsk {
            id: docAsk
            z: 11
            doc: win.doc
            under: pages
            seen: pages.currentPage
            width: Math.min(Theme.px(680), pages.width - Theme.s4 * 2)
            anchors.horizontalCenter: pages.horizontalCenter
            anchors.bottom: pages.bottom
            anchors.bottomMargin: Theme.s4
            onJump: (p) => pages.go(p)
            onClosed: pages.forceActiveFocus()
            Connections { target: win.doc; function onLoaded() { docAsk.close() } }
        }

        // ── outline & annotations
        Sidebar {
            id: side
            readonly property bool fits: root.width >= Theme.px(1060)
            visible: win.showSide && doc.pageCount > 0 && fits && !win.full
            width: visible ? Theme.px(320) : 0
            anchors.top: rule2.bottom
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.padY
            anchors.right: parent.right
            doc: win.doc
            currentPage: pages.currentPage
            hit: win.hitIndex
            bookmarks: doc.bookmarks
            languages: win.languages
            onModeChanged: if (mode === 4 && !win.languages.length) win.languages = doc.recognitionLanguages()
            onJump: (page, y) => pages.go(page, y)
            onHitPicked: (i) => { pages.leaving(); win.hitIndex = i; win.showHit() }
            onBookmarkToggled: (p) => win.toggleBookmark(p)
            onBookmarkNamed: (p, name) => win.setBookmarks(doc.bookmarks.map(b => b.page === p ? { page: p, name: name } : b))
            onOpenNote: (n) => { const g = side.mapToItem(null, 0, Theme.px(120)); pages.go(n.page, n.y); noteBox.show(n, g.x - Theme.px(340), g.y) }
            onAct: (what, detail) => win.documentAct(what, detail)
        }
        Rectangle {
            visible: side.visible
            width: 1
            color: Theme.divider
            anchors.right: side.left
            anchors.rightMargin: Theme.padX
            anchors.top: rule2.bottom
            anchors.bottom: parent.bottom
        }

        // ── a protected file
        Column {
            visible: doc.locked
            anchors.top: rule2.bottom
            anchors.topMargin: Theme.px(80)
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(Theme.px(340), root.width)
            spacing: Theme.s3
            Icon { name: "lock"; weight: "duotone"; size: Theme.px(48); color: Theme.tick; anchors.horizontalCenter: parent.horizontalCenter }
            Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: doc.fileName; color: Theme.textPrimary; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            Txt { anchors.horizontalCenter: parent.horizontalCenter; text: doc.wrongPassword ? "Incorrect password" : "This document is protected by a password."; color: doc.wrongPassword ? Theme.red : Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Field {
                id: passwordField
                width: parent.width
                icon: "key"
                placeholder: "Password"
                input.echoMode: TextInput.Password
                onAccepted: if (text.length) doc.unlock(text)
            }
            Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; text: "unlock"; enabled: passwordField.text.length > 0; onClicked: doc.unlock(passwordField.text) }
        }

        // ── empty state: open or pick a recent file
        Column {
            visible: doc.pageCount === 0 && !doc.locked
            anchors.top: rule2.bottom
            anchors.topMargin: Theme.px(80)
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(Theme.px(460), root.width)
            spacing: Theme.s3
            Icon { name: "file-pdf"; weight: "duotone"; size: Theme.px(48); color: Theme.tick; anchors.horizontalCenter: parent.horizontalCenter }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: doc.error.length ? "Could not open the file" : "Open a document"
                color: Theme.textPrimary
                font.pixelSize: Theme.fsTitle
                font.weight: Theme.wHeavy
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: doc.error.length ? doc.error : "PDF, EPUB, XPS, CBZ"
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
            Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: openDialog.open() }
            Item { width: 1; height: Theme.s3 }
            Section { width: parent.width; visible: win.recent.length > 0; icon: "clock-counter-clockwise"; text: "recent" }
            Repeater {
                model: win.recent
                delegate: Rectangle {
                    required property string modelData
                    width: parent.width
                    height: Theme.px(38)
                    radius: Theme.rControl
                    color: rec.containsMouse ? Theme.hoverBg : Theme.inner
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.px(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(10)
                        Icon { name: "file-pdf"; size: Theme.px(15); color: Theme.red; anchors.verticalCenter: parent.verticalCenter }
                        Column {
                            width: parent.width - Theme.px(30)
                            anchors.verticalCenter: parent.verticalCenter
                            Txt {
                                width: parent.width
                                text: modelData.split("/").pop()
                                elide: Text.ElideMiddle
                                color: Theme.textPrimary
                                font.pixelSize: Theme.fsBody
                                font.weight: Theme.wStrong
                            }
                            Txt {
                                width: parent.width
                                text: modelData.replace(/\/[^/]*$/, "")
                                elide: Text.ElideMiddle
                                color: Theme.textFaint
                                font.pixelSize: Theme.fsCaption
                                font.weight: Theme.wBody
                            }
                        }
                    }
                    MouseArea { id: rec; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.openFile(modelData) }
                }
            }
        }
    }

    // ── note popup: type a new note where you clicked, or read, edit and recolour one (click it)
    Popup {
        id: noteBox
        property int page
        property real px
        property real py
        property string type: "note"          // also of anything else that is clicked
        property var frame: null              // a new text box: its { w, h } (h 0: as the text needs)
        property int index: -1                // the note's annotation index; -1: a new note
        property string original: ""
        property color originalInk
        property color ink: win.inks[win.inkIndex]
        width: Theme.px(320)
        function place(gx, gy) { noteBox.x = gx; noteBox.y = gy + Theme.s2; }   // Popup keeps it inside the window
        function ask(page, x, y, gx, gy) {
            noteBox.page = page; px = x; py = y;
            index = -1; type = "note"; frame = null; original = "";
            ink = win.inks[win.inkIndex];
            noteText.text = "";
            place(gx, gy);
            open();
            noteText.forceActiveFocus();
        }
        function askText(page, x, y, w, h, gx, gy) { ask(page, x, y, gx, gy); type = "text"; frame = { w: w, h: h } }
        function show(note, gx, gy) {
            noteBox.page = note.page;
            index = note.index; type = note.type; frame = null;
            original = note.text;
            originalInk = note.color;
            ink = note.color;
            noteText.text = note.text;
            place(gx, gy);
            open();
            noteText.forceActiveFocus();
            noteText.cursorPosition = noteText.length;
        }
        function commit() {
            const t = noteText.text.trim();
            if (index < 0) {
                const size = 12;
                const lines = frame ? t.split("\n").reduce((n, l) => n + Math.max(1, Math.ceil(l.length * size * 0.5 / Math.max(20, frame.w - 4))), 0) : 0;
                if (t.length) frame ? doc.addText(page, px, py, frame.w, Math.max(frame.h, lines * size * 1.3 + 6), t, ink, size) : doc.addNote(page, px, py, t, ink);
            } else if (!t.length && (type === "note" || type === "text")) {
                doc.removeAnnotation(page, index);
            } else if (t !== original || !Qt.colorEqual(ink, originalInk)) {
                doc.editAnnotation(page, index, t, ink);
            }
            close();
        }
        contentItem: Column {
            spacing: Theme.s2
            Section { width: parent.width; icon: "note-pencil"; text: side.names[noteBox.type] || "Annotation"; context: "Page " + doc.pageLabel(noteBox.page) }
            Rectangle {
                width: parent.width
                height: Math.max(Theme.px(90), Math.min(Theme.px(240), noteText.implicitHeight + Theme.s2 * 2))
                radius: Theme.rControl
                color: Theme.inner
                border.width: 1
                border.color: noteText.activeFocus ? Theme.primary : Theme.line
                Flickable {
                    id: noteFlick
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    clip: true
                    contentWidth: width
                    contentHeight: noteText.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: Scroll {}
                    SmoothScroll { flickable: noteFlick }
                    TextEdit {
                        id: noteText
                        width: noteFlick.width
                        wrapMode: TextEdit.Wrap
                        color: Theme.textPrimary
                        font.family: Theme.font
                        font.styleName: ""
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsBody
                        selectionColor: Theme.soft(Theme.primary, 0.35)
                        selectByMouse: true
                        onCursorRectangleChanged: {
                            const r = cursorRectangle;
                            if (r.y < noteFlick.contentY) noteFlick.contentY = r.y;
                            else if (r.y + r.height > noteFlick.contentY + noteFlick.height)
                                noteFlick.contentY = r.y + r.height - noteFlick.height;
                        }
                        Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ControlModifier) noteBox.commit(); else e.accepted = false }
                    }
                }
            }
            Inks { ink: noteBox.ink; onPicked: (c) => noteBox.ink = c }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                IconButton {
                    visible: noteBox.index >= 0
                    compact: true
                    icon: "trash"
                    kind: "danger"
                    tip: "Delete annotation"
                    onClicked: { doc.removeAnnotation(noteBox.page, noteBox.index); noteBox.close() }
                }
                Button { compact: true; text: "cancel"; onClicked: noteBox.close() }
                Button {
                    compact: true
                    kind: "primary"
                    icon: noteBox.index < 0 ? "plus" : "check"
                    text: noteBox.index < 0 ? "add" : "save"
                    tip: (noteBox.index < 0 ? "Add" : "Save") + " (Ctrl+Enter)"
                    onClicked: noteBox.commit()
                }
            }
        }
    }

    // ── unsaved changes on close, of a tab or the window
    Popup {
        id: confirm
        anchors.centerIn: parent
        width: Theme.px(400)
        modal: true
        property var which: []
        property var then: null
        function ask(l, f) { which = l; then = f; open() }
        function done() { const f = then; close(); then = null; f() }
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "unsaved changes" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                text: confirm.which.length === 1 ? "Save changes to " + confirm.which[0].fileName + "?" : "Save changes to " + confirm.which.length + " documents?"
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: confirm.close() }
                Button { compact: true; kind: "danger"; icon: "trash"; text: "discard"; onClicked: confirm.done() }
                Button { compact: true; kind: "primary"; icon: "floppy-disk"; text: "save"; onClicked: if (confirm.which.every(t => t.save())) confirm.done(); else confirm.close() }
            }
        }
    }

    // ── the choices of a form's list
    Popup {
        id: choices
        property var field: null
        property var picked: []
        width: Theme.px(240)
        function ask(f, gx, gy) { field = f; picked = f.chosen.slice(); x = gx; y = gy + Theme.s2; open() }
        function choose(o) {
            if (!field.multiple) { doc.setField(field.page, field.index, o); close(); return; }
            picked = picked.includes(o) ? picked.filter(p => p !== o) : picked.concat([o]);
        }
        contentItem: Column {
            spacing: Theme.s2
            ListView {
                id: choiceList
                width: parent.width
                height: Math.min(Theme.px(280), contentHeight)
                clip: true
                model: choices.field ? choices.field.options : []
                C.ScrollBar.vertical: Scroll {}
                SmoothScroll { flickable: choiceList }
                delegate: Rectangle {
                    required property string modelData
                    width: choiceList.width
                    height: Theme.px(30)
                    radius: Theme.rControl
                    color: choices.picked.includes(modelData) ? Theme.selBg : choiceArea.containsMouse ? Theme.hoverBg : "transparent"
                    Txt { x: Theme.s2; width: parent.width - Theme.s2 * 2; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: modelData }
                    MouseArea { id: choiceArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: choices.choose(modelData) }
                }
            }
            Button { visible: !!choices.field && choices.field.multiple; anchors.right: parent.right; compact: true; kind: "primary"; text: "apply"; onClicked: { doc.setField(choices.field.page, choices.field.index, choices.picked); choices.close() } }
        }
    }

    Signature {
        id: signature
        property var wanted: null            // the place that was clicked before there was one
        Component.onCompleted: load()
        onReady: { if (wanted) { place(doc, wanted.page, wanted.x, wanted.y, wanted.w, wanted.h, "#1a2a5a"); wanted = null; win.tool = "select" } }
        onClosed: { wanted = null; if (!hasOne && win.tool === "signature") win.tool = "select" }
    }

    OrganizePages {
        id: organize
        anchors.fill: parent
        z: 20
        visible: false
        doc: win.doc
        function shut() { visible = false; pages.forceActiveFocus() }
        onClosed: shut()
        onNotice: (t) => toast.show(t)
    }
    Present {
        id: show
        anchors.fill: parent
        z: 30
        doc: win.doc
        onEnded: (p) => { win.visibility = win.before; pages.jump(p); pages.forceActiveFocus() }
    }
}
