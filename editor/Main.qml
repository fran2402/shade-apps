import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade
import ShadeEdit

// shade text: a plain text editor. One window is one file: its text, from edge to edge, and one panel at
// the left with everything about it (Panel), which folds to a rail of icons. Markdown is drawn as it is
// written (Live); formatted documents belong in shade-write.
Window {
    id: win
    width: Store.number("edit/width", 1000)
    height: Store.number("edit/height", 760)
    minimumWidth: 420
    minimumHeight: 300
    visible: true
    color: Theme.windowTint
    title: (file.modified ? "• " : "") + file.fileName + " — Text Editor"

    property bool wrap: Store.flag("edit/wrap", true)
    property int textSize: Store.number("edit/textSize", 14)      // at interface scale 1 and font size 12
    property bool reading: false                                  // the markdown preview
    property bool closing: false                                  // decided: close without asking again
    readonly property real inset: Theme.px(20)                    // where text starts, on every line of the window

    // the panel: beside the text where there is room, else over it for as long as it is needed
    readonly property bool room: width >= Theme.px(720)
    property bool wantPanel: Store.flag("edit/panel", true)
    property bool over: false
    property bool lent: false                                     // opened only to find something: Esc folds it again
    readonly property bool panelShown: room ? wantPanel || lent : over
    onRoomChanged: { over = false; lent = false }
    function togglePanel() {
        const was = panelShown;
        lent = false;
        if (room) { wantPanel = !was; Store.setValue("edit/panel", wantPanel) } else over = !was;
        if (was) refocus();
    }
    function needPanel() { if (panelShown) return; if (room) lent = true; else over = true }

    onWrapChanged: Store.setValue("edit/wrap", wrap)
    onTextSizeChanged: Store.setValue("edit/textSize", textSize)

    TextFile {
        id: file
        document: area.textDocument
        cursorPosition: area.cursorPosition
        onError: (m) => toast.show(m, "warn")
        onLoaded: {
            win.reading = false;
            area.cursorPosition = 0;
            view.contentX = 0;
            view.contentY = 0;
            win.remember();
            panel.look();
        }
        onMarkdownChanged: if (!file.markdown) win.reading = false
    }
    readonly property var inks: ({ text: Theme.textPrimary, heading: Theme.textPrimary, muted: Theme.textMuted, faint: Theme.textFaint,
                                   accent: Theme.primary, code: Theme.tertiary, well: Theme.inner, line: Theme.line, size: Theme.fs(textSize) })
    Live {
        id: live
        source: area.textDocument
        on: file.markdown
        colors: win.inks
        cursor: area.cursorPosition
        selectionStart: area.selectionStart
        selectionEnd: area.selectionEnd
    }
    // a command of Live on the selection; it says what is selected after it
    function format(change) {
        if (reading || !file.markdown) return false;
        const now = change(area.selectionStart, area.selectionEnd);
        area.forceActiveFocus();
        if (now.length !== 2) return false;
        area.select(now[0], now[1]);
        return true;
    }
    function mark(kind) { format((a, b) => live.mark(kind, a, b)) }
    function heading(n) { format((a, b) => live.heading(n, a, b)) }
    function remember() { if (!file.untitled) { Store.sync(); Store.pushRecent("edit/recent", local(file.fileUrl), 8); panel.look() } }
    function local(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }

    Component.onCompleted: {
        // after the first frame: the text area has its final font by then
        Qt.callLater(() => {
            if (String(startFile).length) file.load(startFile);
            else if (startDraft.length) file.restoreUntitled(startDraft);
            else if (!startBlank) file.restoreUntitled();
            area.forceActiveFocus();
        });
    }
    onClosing: (close) => {
        Store.setValue("edit/width", width);
        Store.setValue("edit/height", height);
        if (closing || !file.modified) return;
        if (file.untitled) { file.keepDraft(); return }           // it is there again next time
        close.accepted = false;
        confirm.open();
    }

    // ── what the panel and the keys do
    // an empty, untitled window takes the file itself; any other leaves it to a new one
    function openFile(url) {
        if (file.untitled && !area.length) file.load(url);
        else file.openWindow(["--", local(url)]);
    }
    function openPath(p) { openFile("file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F")) }
    function openDraft(id) {
        if (file.untitled && !area.length) file.restoreUntitled(id); else file.openWindow(["--draft", id]);
        panel.look();
    }
    function open() { openDialog.open() }
    function saveAs() { saveDialog.open() }
    function number(n) { return Number(n).toLocaleString(Qt.locale("en_US"), "f", 0) }
    function save() {
        if (file.untitled) saveDialog.open();
        else if (file.save()) win.remember();
    }
    // Markdown on paper looks like its preview while that is what the window shows
    function printOut() {
        const p = Os.cacheDir("shade-print") + "/" + Date.now() + ".pdf";
        if (!(file.writePdf(p, reading) && Os.print(p, file.fileName, true))) toast.show("Couldn't open the print dialog", "warn");
    }
    function resize(d) { textSize = d === 0 ? 14 : Math.max(8, Math.min(40, textSize + d * (textSize >= 24 ? 4 : textSize >= 16 ? 2 : 1))) }
    function find(replace) {
        if (reading) reading = false;
        needPanel();
        panel.find(replace);
    }
    function findAgain(backwards) { if (file.query.length) panel.go(backwards); else find(false) }
    function edit(what) { area.forceActiveFocus(); what() }
    // a position of the text, a third down the window unless it is in view already
    function reveal(pos) {
        const r = area.positionToRectangle(pos);
        if (r.y < view.contentY || r.y + r.height > view.contentY + view.height - Theme.s4)
            view.contentY = Math.max(0, Math.min(r.y - view.height / 3, view.contentHeight - view.height));
        if (!wrap && (r.x < view.contentX || r.x > view.contentX + view.width - inset * 2))
            view.contentX = Math.max(0, Math.min(r.x - view.width / 2, view.contentWidth - view.width));
    }
    function goToLine(n) {
        area.cursorPosition = file.linePosition(n);
        reveal(area.cursorPosition);
        area.forceActiveFocus();
    }
    function followLink(href) {
        const own = /^[a-z][a-z0-9+.-]*:/i.test(href);
        const target = own ? href : String(file.folder) + "/" + href.replace(/#.*$/, "");
        if (!own && !href.replace(/#.*$/, "").length) return;
        if (!own && /\.(md|markdown|txt)$/i.test(target)) file.openWindow(["--", local(target)]);
        else Qt.openUrlExternally(target);
    }

    FileDialog {
        id: openDialog
        title: "Open"
        currentFolder: file.folder
        nameFilters: ["All files (*)", "Text (*.txt *.md *.log *.conf *.ini *.json *.csv)"]
        onAccepted: win.openFile(selectedFile)
    }
    FileDialog {
        id: saveDialog
        title: "Save as"
        fileMode: FileDialog.SaveFile
        currentFolder: file.folder
        selectedFile: file.untitled ? file.folder + (file.markdown ? "/untitled.md" : "/untitled.txt") : file.fileUrl
        nameFilters: ["All files (*)"]
        onAccepted: if (file.saveAs(selectedFile)) win.remember()
    }

    Shortcut { sequences: Keymap.create; onActivated: file.openWindow(["--new"]) }
    Shortcut { sequences: Keymap.open; onActivated: openDialog.open() }
    Shortcut { sequences: Keymap.save; onActivated: win.save() }
    Shortcut { sequences: Keymap.saveCopy; onActivated: saveDialog.open() }
    Shortcut { sequences: Keymap.printOut; enabled: area.length > 0; onActivated: win.printOut() }
    Shortcut { sequences: Keymap.reload; enabled: !file.untitled && !file.missing; onActivated: file.reload() }
    Shortcut { sequences: Keymap.find; onActivated: win.find(false) }
    Shortcut { sequence: "Ctrl+H"; onActivated: win.find(true) }
    Shortcut { sequences: Keymap.findNext; onActivated: win.findAgain(false) }
    Shortcut { sequences: Keymap.findPrevious; onActivated: win.findAgain(true) }
    Shortcut { sequences: Keymap.goTo; enabled: !win.reading; onActivated: { win.needPanel(); panel.askLine() } }
    Shortcut { sequences: Keymap.zoomIn; onActivated: win.resize(1) }
    Shortcut { sequences: Keymap.zoomOut; onActivated: win.resize(-1) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: win.resize(0) }
    Shortcut { sequence: "Alt+Z"; onActivated: win.wrap = !win.wrap }
    Shortcut { sequence: "Ctrl+Shift+M"; enabled: file.markdown; onActivated: win.reading = !win.reading }
    Shortcut { sequences: Keymap.panels; onActivated: win.togglePanel() }
    Shortcut { sequences: Keymap.bold; enabled: file.markdown; onActivated: win.mark("bold") }
    Shortcut { sequences: Keymap.italic; enabled: file.markdown; onActivated: win.mark("italic") }
    Shortcut { sequences: Keymap.strike; enabled: file.markdown; onActivated: win.mark("strike") }
    Shortcut { sequences: Keymap.code; enabled: file.markdown; onActivated: win.mark("code") }
    Shortcut { sequences: Keymap.link; enabled: file.markdown; onActivated: win.format(live.link) }
    Shortcut { sequences: Keymap.heading(1); enabled: file.markdown; onActivated: win.heading(1) }
    Shortcut { sequences: Keymap.heading(2); enabled: file.markdown; onActivated: win.heading(2) }
    Shortcut { sequences: Keymap.heading(3); enabled: file.markdown; onActivated: win.heading(3) }
    Shortcut {
        sequences: Keymap.back
        enabled: (file.query.length > 0 || win.lent || win.over || win.reading || !area.activeFocus) && !confirm.visible && !assist.card && !assist.ghost.length
        onActivated: {
            if (file.query.length) panel.endFind();
            else if (!win.over && !win.lent && !win.panelFocused()) win.reading = false;
            win.lent = false;
            win.over = false;
            win.refocus();
        }
    }
    function panelFocused() { for (let i = activeFocusItem; i; i = i.parent) if (i === panel) return true; return false }

    AppKeys { anchors.fill: parent }

    function refocus() { (reading ? page : area).forceActiveFocus() }
    onReadingChanged: {
        if (reading) {
            panel.endFind();
            const at = view.contentY / Math.max(1, view.contentHeight - view.height);
            preview.show(file.text(), file.folder);
            Qt.callLater(() => pageView.contentY = Math.max(0, Math.min(1, at) * (pageView.contentHeight - pageView.height)));
        }
        refocus();
    }

    // ── what has to be known about the file, over its text
    Column {
        id: notices
        anchors.top: parent.top
        anchors.topMargin: height > 0 ? Theme.s3 : 0
        anchors.left: side.right
        anchors.right: parent.right
        anchors.leftMargin: Theme.s3
        anchors.rightMargin: Theme.s3
        spacing: Theme.px(6)
        Notice {
            visible: file.changedOnDisk
            width: parent.width
            icon: "warning-circle"
            ink: Theme.orange
            text: "Another program changed this file."
            Button { compact: true; text: "Load theirs"; tip: "Ctrl+Z brings yours back"; onClicked: { file.reload(); win.refocus() } }
            Button { compact: true; text: "Save mine"; onClicked: { file.overwrite(); win.refocus() } }
        }
        Notice {
            visible: file.missing
            width: parent.width
            icon: "warning-circle"
            ink: Theme.orange
            text: "This file was moved or deleted."
            Button { compact: true; text: "Save again"; onClicked: { file.overwrite(); win.refocus() } }
        }
        Notice {
            id: back
            property bool seen: false
            visible: file.restored && file.modified && !seen
            width: parent.width
            icon: "clock-counter-clockwise"
            text: file.untitled ? "Your unsaved text is back." : "Your unsaved changes are back."
            Button { compact: true; text: "Discard"; onClicked: { file.discardRestored(); win.refocus() } }
            IconButton { compact: true; icon: "x"; tip: "Keep it"; onClicked: { back.seen = true; win.refocus() } }
        }
        Notice {
            visible: file.inexact && file.modified
            width: parent.width
            text: "This file mixes line endings. Saving makes them all " + file.lineEnd + "."
        }
    }

    // ── the text
    Flickable {
        id: view
        visible: !win.reading
        anchors.top: notices.bottom
        anchors.topMargin: notices.height > 0 ? Theme.px(6) : 0
        anchors.bottom: parent.bottom
        anchors.left: side.right
        anchors.right: parent.right
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        C.ScrollBar.horizontal: Scroll { policy: win.wrap ? C.ScrollBar.AlwaysOff : C.ScrollBar.AsNeeded }
        SmoothScroll { flickable: view; onCtrlWheel: (e) => win.resize(e.angleDelta.y > 0 ? 1 : -1) }

        // what was looked for, behind the text: only what is in view (marking the text itself would
        // lay a long file out again for each match)
        Repeater {
            id: found
            model: []
            function look() {
                model = file.matchCount
                    ? file.matchesBetween(area.positionAt(0, view.contentY), area.positionAt(area.width, view.contentY + view.height)) : [];
            }
            delegate: Item {
                required property int modelData
                readonly property rect a: area.positionToRectangle(modelData)
                readonly property rect b: area.positionToRectangle(modelData + file.query.length)
                readonly property bool broken: b.y > a.y       // it wraps onto the next line
                readonly property color mark: Theme.soft(Theme.yellow, 0.28)
                Rectangle { x: a.x; y: a.y; width: (broken ? area.width - win.inset : b.x) - a.x; height: a.height; color: mark }
                Rectangle { visible: broken; x: win.inset; y: b.y; width: b.x - x; height: b.height; color: mark }
            }
        }
        onContentYChanged: if (file.query.length) Qt.callLater(found.look)
        onHeightChanged: if (file.query.length) Qt.callLater(found.look)
        onContentHeightChanged: if (file.query.length) Qt.callLater(found.look)
        onContentWidthChanged: if (file.query.length) Qt.callLater(found.look)
        Connections {
            target: file
            function onMatchesChanged() { found.look() }
            function onSearchChanged() { found.look() }
        }

        C.TextArea.flickable: C.TextArea {
            id: area
            C.ContextMenu.menu: null             // shade apps have no right-click menus
            leftPadding: win.inset
            rightPadding: win.inset
            topPadding: Theme.s4
            bottomPadding: Theme.s4
            textFormat: TextEdit.PlainText
            wrapMode: win.wrap ? TextEdit.Wrap : TextEdit.NoWrap
            selectByMouse: true
            persistentSelection: true
            color: Theme.textPrimary
            selectionColor: Theme.soft(Theme.primary, 0.4)
            selectedTextColor: Theme.textPrimary
            font.family: Theme.font
            font.styleName: ""                   // a Control takes the platform font: drop qt6ct's "Regular"
            font.weight: Theme.wBody
            font.pixelSize: Theme.fs(win.textSize)
            tabStopDistance: space.advanceWidth * 4
            background: null
            Accessible.name: file.fileName
            TextMetrics { id: space; font: area.font; text: "0" }

            // a task is ticked by its box, a link followed with Ctrl
            TapHandler {
                acceptedModifiers: Qt.NoModifier
                onTapped: (at) => win.format(() => live.tick(area.positionAt(at.position.x, at.position.y)))
            }
            TapHandler {
                acceptedModifiers: Qt.ControlModifier
                onTapped: (at) => { const to = live.linkAt(area.positionAt(at.position.x, at.position.y)); if (to.length) win.followLink(to) }
            }

            cursorDelegate: Rectangle {
                id: caret
                width: Math.max(2, Theme.px(2))
                color: Theme.primary
                visible: area.activeFocus && lit
                property bool lit: true
                Timer { id: blink; interval: 530; repeat: true; running: area.activeFocus; onTriggered: caret.lit = !caret.lit }
                Connections { target: area; function onCursorPositionChanged() { caret.lit = true; if (blink.running) blink.restart() } }
            }

            Keys.onPressed: (e) => {
                const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
                // local AI: Tab takes the ghost text, Esc lets it or the card go
                if (assist.ghost.length && e.key === Qt.Key_Tab && plain) { assist.takeGhost(); e.accepted = true }
                else if (assist.ghost.length && e.key === Qt.Key_Escape) { assist.clearGhost(); e.accepted = true }
                else if (plain && file.markdown && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier) && !area.selectedText.length)
                    e.accepted = win.format((a) => live.newLine(a));
                else if (plain && file.markdown && (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab))
                    e.accepted = win.format((a, b) => live.indent(a, b, e.key === Qt.Key_Backtab)) || e.key === Qt.Key_Backtab;
                else if (assist.card && e.key === Qt.Key_Escape) { if (assist.card.busy) Ai.cancel(assist.cardJob); assist.card = null; e.accepted = true }
            }
        }
    }
    // what floats over the text: over the view, not in the text area, so its glass can blur the text
    // (a blur can't capture what holds it). `over` stands where the text area is, scrolled.
    Item {
        anchors.fill: view
        visible: view.visible
        clip: true
        Item {
            x: area.x - view.contentX; y: area.y - view.contentY
            width: area.width; height: area.height
            Assist { id: assist; area: area; revision: file.revision }
        }
    }
    // ── markdown as it reads
    Preview {
        id: preview
        document: page.textDocument
        colors: win.inks
    }
    Flickable {
        id: pageView
        visible: win.reading
        anchors.fill: view
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: pageView; onCtrlWheel: (e) => win.resize(e.angleDelta.y > 0 ? 1 : -1) }
        C.TextArea.flickable: C.TextArea {
            id: page
            C.ContextMenu.menu: null
            readOnly: true
            // a readable measure, in the middle of a wide window
            readonly property real column: Math.min(space.advanceWidth * 76, pageView.width - win.inset * 2)
            leftPadding: Math.max(win.inset, (pageView.width - column) / 2)
            rightPadding: leftPadding
            topPadding: Theme.s4
            bottomPadding: Theme.px(48)
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            // the Decorator colors every run of text; this is for what Qt draws itself: bullets, numbers, boxes
            color: Theme.primary
            selectionColor: Theme.soft(Theme.primary, 0.4)
            selectedTextColor: Theme.textPrimary
            font.family: Theme.font
            font.styleName: ""
            font.weight: Theme.wBody
            font.pixelSize: Theme.fs(win.textSize)
            background: null
            onWidthChanged: refit.restart()
            onLeftPaddingChanged: refit.restart()
            Timer { id: refit; interval: 80; onTriggered: preview.fitImages() }
            onLinkActivated: (href) => win.followLink(href)
            HoverHandler { enabled: page.hoveredLink.length > 0; cursorShape: Qt.PointingHandCursor }
            Keys.onPressed: (e) => {
                const by = { [Qt.Key_Down]: 0.12, [Qt.Key_Up]: -0.12, [Qt.Key_PageDown]: 0.9, [Qt.Key_PageUp]: -0.9, [Qt.Key_Space]: 0.9 }[e.key];
                if (by === undefined) return;
                pageView.contentY = Math.max(0, Math.min(pageView.contentY + by * pageView.height, pageView.contentHeight - pageView.height));
                e.accepted = true;
            }
        }
    }

    // ── the panel, or the rail it folds to
    MouseArea { visible: win.over; anchors.fill: parent; onPressed: { win.over = false; win.refocus() } }
    Item {
        id: side                             // the room it takes from the text
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: win.panelShown && win.room ? Theme.px(286) : Theme.px(46)
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Theme.line }
        Column {
            visible: !win.panelShown
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s3
            spacing: Theme.px(4)
            IconButton { compact: true; icon: "sidebar"; tip: "Show panel (F9)"; onClicked: win.togglePanel() }
            IconButton { compact: true; icon: "floppy-disk"; tip: "Save (Ctrl+S)"; kind: file.modified ? "primary" : "plain"; enabled: file.modified; onClicked: win.save() }
            IconButton { compact: true; icon: "folder-open"; tip: "Open (Ctrl+O)"; onClicked: win.open() }
            IconButton { compact: true; icon: "file-plus"; tip: "New (Ctrl+N)"; onClicked: file.openWindow(["--new"]) }
            IconButton { compact: true; icon: "magnifying-glass"; tip: "Find (Ctrl+F)"; onClicked: win.find(false) }
            IconButton { compact: true; visible: file.markdown; icon: "book-open"; checked: win.reading; tip: "Preview (Ctrl+Shift+M)"; onClicked: win.reading = !win.reading }
        }
    }
    Loader {                                 // (glass only while it is over the text)
        active: win.over
        anchors.fill: panel
        sourceComponent: Frost { source: win.reading ? pageView : view; deep: true }
        MouseArea { anchors.fill: parent }
    }
    Panel {
        id: panel
        visible: win.panelShown
        anchors.left: parent.left
        anchors.leftMargin: win.room ? 0 : Theme.s2
        y: win.room ? 0 : Theme.s2
        height: parent.height - y * 2
        width: Theme.px(285)
        win: win
        doc: file
        area: area
        assist: assist
        live: live
    }

    // a file dropped anywhere on the window
    DropArea {
        id: dropped
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: (d) => { for (const u of d.urls) win.openFile(u) }
        Rectangle {
            visible: dropped.containsDrag
            anchors.fill: parent
            anchors.margins: Theme.s2
            radius: Theme.rounding
            color: Theme.soft(Theme.primary, 0.08)
            border.width: Theme.selOutline
            border.color: Theme.primary
        }
    }

    Toast { id: toast; parent: C.Overlay.overlay }

    // ── closing with changes that aren't in the file
    Popup {
        id: confirm
        parent: C.Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(Theme.px(400), win.width - Theme.s4 * 2)
        padding: Theme.s4
        modal: true
        onOpened: keep.forceActiveFocus()
        onClosed: win.refocus()
        contentItem: Column {
            spacing: Theme.s4
            Column {
                width: parent.width
                spacing: Theme.px(6)
                Txt {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Save changes to " + file.fileName + "?"
                    font.pixelSize: Theme.fsTitle
                    font.weight: Theme.wHeavy
                }
                Txt {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Without saving, they are lost."
                    color: Theme.textBody
                }
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { text: "Cancel"; onClicked: confirm.close() }
                Button { text: "Don't save"; kind: "danger"; onClicked: { file.dropDraft(); win.closing = true; win.close() } }
                Button {
                    id: keep
                    text: "Save"
                    kind: "primary"
                    onClicked: { confirm.close(); if (file.missing ? file.overwrite() : file.save()) { win.closing = true; win.close() } }
                }
            }
        }
    }
}
