import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeFiles

// shade files: a glass window with places on the left, a folder (list or grid) in the middle, or two
// side by side, and what is selected on the right. Tabs, undo, git status, tags, search through names
// and contents. `pane` is the folder being worked in; everything below acts on it.
Window {
    id: win
    minimumWidth: 640
    minimumHeight: 460
    visible: false                 // until begin()
    color: Theme.windowTint
    title: choosing && chooser.title.length ? chooser.title : pane.title + " — Files"

    // another app asked for a file / folder / a place to save (the portal in service.cpp)
    readonly property bool choosing: chooser.mode.length > 0

    property bool grid: false
    property int cell: 136                  // the grid's cells, before scaling
    property bool showPreview: true

    // ── the folder worked in, and its twin beside it
    property bool split: false
    property bool inSecond: false
    readonly property Pane pane: split && inSecond && second.item ? second.item : first
    readonly property Pane other: !split || !second.item ? null : inSecond ? first : second.item
    readonly property var folder: pane.folder
    readonly property var files: pane.view
    onPaneChanged: if (visible) { syncSearch(); updatePreview() }
    function setSplit(on) {
        if (on === split) return;
        const s = pane.state();
        if (!on) { split = false; inSecond = false; first.restore(s); return; }     // what was worked in stays
        split = true;
        second.item.restore(s);
        inSecond = true;
        second.item.view.forceActiveFocus();
    }
    function go(path) { return pane.go(path) }

    // ── tabs: one is live in the panes, the others are kept as { title, first, second, split, inSecond }
    property var tabs: [{ title: "" }]
    property int tab: 0
    readonly property var tabItems: tabs.map((t, i) => ({ text: i === tab ? pane.title : t.title, tip: i === tab ? Fmt.tilde(folder.path) : t.first ? Fmt.tilde((t.inSecond ? t.second : t.first).path) : "" }))
    function keepTab() {
        const t = { title: pane.title, first: first.state(), second: split ? second.item.state() : null, split: split, inSecond: inSecond };
        tabs = tabs.map((o, i) => i === tab ? t : o);
    }
    function loadTab(i) {
        const t = tabs[i];
        tab = i;
        split = !!t.split;
        first.restore(t.first);
        if (split) second.item.restore(t.second);
        inSecond = !!t.inSecond;
        syncSearch();
        files.forceActiveFocus();
    }
    function showTab(i) { if (i !== tab && i >= 0 && i < tabs.length) { keepTab(); loadTab(i) } }
    function newTab(path, behindIt) {
        if (choosing) return;
        keepTab();
        const s = { path: path || folder.path, mode: "folder" };
        const list = tabs.slice();
        list.splice(tab + 1, 0, { title: Fmt.label(s.path), first: s });
        tabs = list;
        if (!behindIt) loadTab(tab + 1);
    }
    function closeTab(i) {
        if (tabs.length < 2) { close(); return; }
        const live = i === tab;
        if (!live) keepTab();
        tabs = tabs.filter((t, k) => k !== i);
        if (live) loadTab(Math.min(i, tabs.length - 1));
        else if (i < tab) tab -= 1;
    }

    // ── search: Ctrl+F: the field stands in for the path until it's emptied or Esc
    property bool searchOpen: false
    // by keyword, or by what is in the files (local AI; Settings → Local AI → Files)
    property bool meaning: false
    readonly property bool byMeaning: meaning && Ai.can["files.meaning"] && searchShown && folder.mode !== "list"
    onMeaningChanged: { Store.setValue("files/meaning", meaning); if (searchShown) { if (byMeaning) { folder.filter = ({}); folder.search(""); } runSearch() } }
    readonly property bool searchShown: searchOpen || folder.mode === "search"
    function revealPath(p) {
        const dir = p.slice(0, p.lastIndexOf("/")) || "/";
        if (dir !== folder.path) folder.setFolder(dir);
        pane.select([p]);
    }
    function openSearch() {
        if (folder.mode === "list") return;
        crumbs.editing = false;
        searchOpen = true;
        search.input.forceActiveFocus();
        search.input.selectAll();
    }
    function runSearch() {
        searchDelay.stop();
        pane.savedSearch = null;
        if (byMeaning) meaningPanel.run(search.text); else folder.search(search.text.trim());
    }
    function closeSearch() {
        searchOpen = false;
        search.text = "";
        meaningPanel.run("");
        pane.savedSearch = null;
        folder.filter = ({});
        folder.search("");
        files.forceActiveFocus();
    }
    // another folder or pane: the field shows what is searched for there
    function syncSearch() {
        searchDelay.stop();
        searchOpen = folder.mode === "search";
        search.text = searchOpen ? folder.query : "";
        searchDelay.stop();
        meaningPanel.run("");
    }
    property var searches: []
    function saveSearches(l) { searches = l; Store.setValue("files/searches", l.map(s => JSON.stringify(s))) }
    function showSearch(s) {
        meaning = false;
        if (!pane.show(s.path)) return;
        folder.filter = s.filter || ({});
        folder.search(s.query);
        pane.savedSearch = s;
        syncSearch();
    }

    Connections {
        target: Ops
        function onError(message) { toast.show(message) }
        function onOpened(path) { unlocking.close(); win.go(path) }
        function onUnlockFailed(object, message) { unlocking.busy = false; if (unlocking.visible) unlocking.error = message; else toast.show(message) }
        function onPasswordNeeded(archive, dest, wrong) { archivePassword.ask(archive, dest, wrong) }
        // a new folder / archive / pasted file: select it once it's listed
        function onFinished(kind, created) {
            for (const p of [win.pane, win.other]) {
                if (!p) continue;
                if (created.length && p === win.pane && !crumbs.editing) p.pendingSelect = created.filter(c => p.folder.mode !== "folder" || c.startsWith(p.folder.path === "/" ? "/" : p.folder.path + "/"));
                p.folder.refresh();
            }
        }
    }
    function openFile(i) {
        const m = folder.get(i);
        if (choosing) {
            if (chooser.mode === "save") nameField.text = m.name;
            if (chooser.mode !== "folder") choose();
        } else {
            Ops.open(folder.selectedPaths().length > 1 && m.selected ? folder.selectedPaths().filter(p => !folder.info(p).isDir) : [m.path]);
        }
    }

    // ── choosing: the answer
    function choose() {
        const picked = folder.selectedPaths().map(p => folder.info(p));
        let paths = [];
        if (chooser.mode === "open") {
            paths = picked.filter(m => !m.isDir).map(m => m.path);
            if (!paths.length) {                       // a folder: in
                if (picked.length === 1) go(picked[0].path);
                return;
            }
            if (!chooser.multiple) paths = [paths[0]];
        } else if (chooser.mode === "folder") {
            paths = picked.length === 1 && picked[0].isDir ? [picked[0].path]
                  : win.folder.mode === "folder" && folder.path !== Ops.trashPath ? [folder.path] : [];
        } else {
            const name = nameField.text.trim();
            if (!name.length || name.includes("/") || win.folder.mode !== "folder") { nameField.input.forceActiveFocus(); return; }
            const path = (folder.path === "/" ? "" : folder.path) + "/" + name;
            const there = folder.info(path);
            if (there.isDir) { go(path); return; }
            if (there.path !== undefined && !replacing.visible) { replacing.ask(path); return; }
            paths = [path];
        }
        if (!paths.length) return;
        Store.setValue("files/chooseFolder", win.folder.mode === "folder" ? folder.path : paths[0].slice(0, paths[0].lastIndexOf("/")));
        chooser.done(paths);
    }

    // the right panel follows the selection (nothing selected: the folder itself)
    function updatePreview() {
        const n = folder.selectedCount;
        preview.count = n;
        preview.item = n > 0 ? folder.get(folder.firstSelected()) : folder.mode === "folder" ? folder.info(folder.path) : ({});
    }

    // Ctrl+D: pin the selected folder (else this one); again: unpin
    function togglePin() {
        const one = folder.selectedCount === 1 ? folder.get(folder.firstSelected()) : null;
        const dir = one && one.isDir ? one.path : folder.mode === "folder" ? folder.path : "";
        if (!dir.length) return;
        if (Ops.isPinned(dir)) Ops.unpin(dir); else Ops.pin(dir);
    }

    // ── what is done with the selection
    function paste(asLink) {
        const paths = Ops.clipboardPaths();
        if (!inFolder || !paths.length) return;
        if (asLink) { Ops.link(paths, folder.path); return; }
        const cut = Ops.clipboardCut;
        if (cut) Ops.clearClipboard();                 // a cut pastes once
        conflicts.begin(paths, folder.path, cut);
    }
    function renameSelected() { if (sel.length > 1) batch.ask(sel); else if (sel.length === 1) rename.ask(sel[0]) }
    function showProperties() {
        const p = sel.length === 1 ? sel[0] : !sel.length && folder.mode === "folder" ? folder.path : "";
        if (p.length) properties.ask(p, folder.info(p));
    }
    function quickLook() {
        if (!folder.count) return;
        const i = folder.selectedCount ? Math.max(0, files.current >= 0 && folder.get(files.current).selected ? files.current : folder.firstSelected()) : 0;
        if (!folder.selectedCount) files.moveTo(i, false);
        look.begin(i);
    }
    function extractTo(archive) {
        const dir = archive.slice(0, archive.lastIndexOf("/")) || "/";
        Os.run(["shade-files-window", "--choose", "folder", "--title", "Extract to", "--accept", "Extract", dir], (code, out) => {
            let paths = [];
            try { paths = JSON.parse(out.trim().split("\n").pop()).paths || []; } catch (e) {}
            if (paths.length) Ops.extract(archive, paths[0]);
        }, "", 3600000);
    }
    function setCell(v) { cell = Math.round(Math.max(96, Math.min(320, v))) }

    // how the last window was left
    function restore() {
        Store.sync();
        width = Store.number("files/width", 1440);
        height = Store.number("files/height", 900);
        grid = Store.flag("files/grid", false);
        cell = Store.number("files/cell", 136);
        showPreview = Store.flag("files/preview", true);
        meaning = Store.flag("files/meaning", false);
        searches = Store.list("files/searches").map(s => { try { return JSON.parse(s) } catch (e) { return null } }).filter(s => !!s);
        first.folder.showHidden = Store.flag("files/hidden", false);
        first.folder.reloadOrder();
    }
    // a spare window (service.cpp): everything built, on the likeliest folder, but not shown
    function prepare() {
        restore();
        first.show(homePath);
    }
    Timer { id: recheck; interval: 250; onTriggered: folder.refresh() }
    Component.onCompleted: Fmt.isDir = (p) => !!win.folder.info(p).isDir
    // what to open is known (main.cpp): show it
    function begin(startPath) {
        restore();
        Ops.wake();
        // a spare window has its folder listed already, and watches it: show that, look again after
        const open = (dir) => {
            if (folder.mode !== "folder" || folder.path !== dir) return pane.show(dir);
            recheck.start();
            return true;
        };
        if (choosing && !startPath.length) {
            if (!open(Store.value("files/chooseFolder", homePath))) open(homePath);
        } else if (startPath.length) {
            const info = folder.info(startPath);
            const dir = info.isDir ? startPath : startPath.slice(0, startPath.lastIndexOf("/")) || "/";
            open(dir);
            if (!info.isDir) pane.select([startPath]);
        } else if (!open(Store.value("files/folder", homePath))) {
            open(homePath);
        }
        if (chooser.mode === "save") nameField.pick();
        visible = true;
    }
    onClosing: {
        if (choosing) chooser.cancel();
        Store.setValue("files/width", width);
        Store.setValue("files/height", height);
        Store.setValue("files/grid", grid);
        Store.setValue("files/cell", cell);
        Store.setValue("files/preview", showPreview);
        Store.setValue("files/hidden", folder.showHidden);
        if (folder.mode === "folder" && !choosing) Store.setValue("files/folder", folder.path);
    }

    // ── keyboard
    // (the counts are read so the list is re-read when the selection or the folder changes)
    readonly property var sel: folder.selectedCount >= 0 && folder.count >= 0 ? folder.selectedPaths() : []
    readonly property bool inTrash: folder.path === Ops.trashPath && folder.mode === "folder"
    readonly property bool inFolder: folder.mode === "folder" && folder.path !== Ops.trashPath
    // the keys that act on files rest while a dialog is open
    readonly property bool free: !look.visible && !rename.visible && !naming.visible && !batch.visible && !compress.visible && !server.visible
        && !properties.visible && !conflicts.visible && !confirm.visible && !pattern.visible && !unlocking.visible && !archivePassword.visible && !searchName.visible
    Shortcut { sequences: Keymap.pin; enabled: win.free; onActivated: win.togglePin() }
    Shortcut { sequences: Keymap.goBack; enabled: win.free; onActivated: win.pane.back() }
    Shortcut { sequences: Keymap.goForward; enabled: win.free; onActivated: win.pane.forward() }
    Shortcut { sequences: ["Alt+Up", "Backspace"]; enabled: win.free; onActivated: win.pane.up() }
    Shortcut { sequence: "Alt+Home"; enabled: win.free; onActivated: win.go(homePath) }
    Shortcut { sequences: Keymap.goTo; enabled: win.free; onActivated: { if (win.searchShown) win.closeSearch(); crumbs.edit() } }
    Shortcut { sequences: Keymap.find; enabled: win.free; onActivated: win.openSearch() }
    Shortcut { sequence: "Ctrl+H"; onActivated: win.setHidden(!folder.showHidden) }
    Shortcut { sequences: Keymap.view(1); onActivated: win.grid = false }
    Shortcut { sequences: Keymap.view(2); onActivated: win.grid = true }
    Shortcut { sequences: Keymap.zoomIn; enabled: win.grid; onActivated: win.setCell(win.cell * 1.15) }
    Shortcut { sequences: Keymap.zoomOut; enabled: win.grid; onActivated: win.setCell(win.cell / 1.15) }
    Shortcut { sequences: Keymap.zoomFit; enabled: win.grid; onActivated: win.setCell(136) }
    Shortcut { sequences: Keymap.details; onActivated: win.showPreview = !win.showPreview }
    Shortcut { sequences: Keymap.newTab; enabled: win.free && !win.choosing; onActivated: win.newTab("") }
    Shortcut { sequences: Keymap.closeTab; enabled: win.free; onActivated: win.closeTab(win.tab) }
    Shortcut { sequences: Keymap.nextView; enabled: win.free && win.tabs.length > 1; onActivated: win.showTab((win.tab + 1) % win.tabs.length) }
    Shortcut { sequences: Keymap.previousView; enabled: win.free && win.tabs.length > 1; onActivated: win.showTab((win.tab + win.tabs.length - 1) % win.tabs.length) }
    Shortcut { sequence: "Ctrl+\\"; enabled: win.free && !win.choosing; onActivated: win.setSplit(!win.split) }
    Shortcut { sequence: "F6"; enabled: win.free && win.split; onActivated: win.other.view.forceActiveFocus() }
    Shortcut { sequences: Keymap.undo; enabled: win.free && Ops.undoText.length > 0; onActivated: Ops.undo() }
    Shortcut { sequences: Keymap.redo; enabled: win.free && Ops.redoText.length > 0; onActivated: Ops.redo() }
    Shortcut { sequences: Keymap.selectAll; enabled: win.free; onActivated: folder.selectAll() }
    Shortcut { sequence: "Ctrl+Shift+I"; enabled: win.free; onActivated: folder.invertSelection() }
    Shortcut { sequence: "Ctrl+Shift+P"; enabled: win.free; onActivated: pattern.begin("*", false) }
    Shortcut { sequences: Keymap.copy; enabled: win.free && win.sel.length > 0; onActivated: Ops.toClipboard(win.sel, false) }
    // Ctrl+X, and not Shift+Del as elsewhere: that takes Shift+Del, which deletes for good here
    Shortcut { sequences: Keymap.cut; enabled: win.free && win.sel.length > 0 && !win.inTrash; onActivated: Ops.toClipboard(win.sel, true) }
    Shortcut { sequences: Keymap.paste; enabled: win.free && win.inFolder && Ops.clipboardHasFiles; onActivated: win.paste(false) }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: win.free && win.sel.length > 0 && !win.inTrash; onActivated: Ops.duplicate(win.sel) }
    Shortcut { sequences: Keymap.remove; enabled: win.free && win.sel.length > 0; onActivated: win.inTrash ? confirm.ask(win.sel) : Ops.trash(win.sel) }
    Shortcut { sequences: Keymap.destroy; enabled: win.free && win.sel.length > 0; onActivated: confirm.ask(win.sel) }
    Shortcut { sequences: Keymap.rename; enabled: win.free && win.sel.length > 0 && !win.inTrash; onActivated: win.renameSelected() }
    Shortcut { sequences: ["Alt+Return", "Alt+Enter"]; enabled: win.free; onActivated: win.showProperties() }
    Shortcut { sequences: Keymap.reload; enabled: win.free; onActivated: { folder.refresh(); if (win.other) win.other.folder.refresh(); Ops.refreshDrives(); Ops.refreshPhones() } }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.free && win.inFolder; onActivated: naming.ask("folder") }
    Shortcut { sequence: "Ctrl+Alt+T"; onActivated: Ops.terminal(folder.mode === "folder" ? folder.path : homePath) }
    Shortcut {
        sequences: Keymap.back
        enabled: win.free
        onActivated: {
            if (crumbs.editing) crumbs.editing = false;
            else if (win.searchShown) win.closeSearch();
            else if (choosing && folder.selectedCount === 0) chooser.cancel();
            else folder.clearSelection();
            files.forceActiveFocus();
        }
    }
    function setHidden(on) { first.folder.showHidden = on; if (second.item) second.item.folder.showHidden = on }

    AppKeys { anchors.fill: parent }

    // the mouse's back / forward buttons
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onClicked: (m) => m.button === Qt.BackButton ? win.pane.back() : win.pane.forward()
    }

    Item {
        id: root
        anchors.fill: parent
        anchors.leftMargin: Theme.padX
        anchors.rightMargin: Theme.padX
        anchors.bottomMargin: chooseBar.visible ? chooseBar.height : 0
        // as the window narrows: 0 all · 1 compact buttons · 2 no places (the details stay) · 3 just the folder
        readonly property int level: width >= Theme.px(1240) ? 0 : width >= Theme.px(1040) ? 1
                                   : width >= Theme.px(820) ? 2 : 3

        // ── tabs, from the second one on
        TabStrip {
            id: strip
            visible: win.tabs.length > 1
            height: visible ? implicitHeight : 0
            anchors.top: parent.top
            anchors.topMargin: visible ? Theme.s2 : 0
            anchors.left: parent.left
            anchors.right: parent.right
            tabs: win.tabItems
            current: win.tab
            addTip: "New tab (Ctrl+T)"
            dropping: true
            onPicked: (i) => win.showTab(i)
            onClosed: (i) => win.closeTab(i)
            onAdded: win.newTab("")
            onDropped: (i, d) => {
                const t = win.tabs[i], s = i === win.tab ? { path: folder.path, mode: folder.mode } : t.inSecond ? t.second : t.first;
                if (s.mode === "folder" || !s.mode) win.drop(d.urls, s.path === Ops.trashPath ? "trash" : s.path, d.proposedAction === Qt.CopyAction);
            }
        }

        // ── back / forward / up, the path (or the search, Ctrl+F), view, hidden, details
        Item {
            id: nav
            anchors.top: strip.bottom
            anchors.topMargin: strip.visible ? Theme.s2 : Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.controlSm + Theme.px(4)
            Row {
                id: arrows
                spacing: Theme.px(2)
                anchors.verticalCenter: parent.verticalCenter
                IconButton { compact: true; icon: "arrow-left"; enabled: win.pane.behind.length > 0; tip: "Back (Alt+←)"; onClicked: win.pane.back() }
                IconButton { compact: true; icon: "arrow-right"; enabled: win.pane.ahead.length > 0; tip: "Forward (Alt+→)"; onClicked: win.pane.forward() }
                IconButton { compact: true; icon: "arrow-up"; enabled: folder.mode !== "folder" || folder.path !== "/"; tip: "Enclosing folder (Alt+↑)"; onClicked: win.pane.up() }
            }
            Crumbs {
                id: crumbs
                folder: win.folder
                visible: !win.searchShown
                listIcon: win.pane.isRecent ? "clock-counter-clockwise" : "tag"
                anchors.left: arrows.right
                anchors.leftMargin: Theme.s2
                anchors.right: tail.left
                anchors.rightMargin: Theme.s2
                height: parent.height
                onGo: (p) => win.go(p)
            }
            Field {
                id: search
                visible: win.searchShown
                anchors.left: crumbs.left
                anchors.verticalCenter: parent.verticalCenter
                height: crumbs.height
                anchors.right: meaningSeg.visible ? meaningSeg.left : crumbs.right
                anchors.rightMargin: meaningSeg.visible ? Theme.s2 : 0
                icon: win.byMeaning ? "list-magnifying-glass" : "magnifying-glass"
                placeholder: (win.byMeaning ? "Semantic search in " : "Search ") + Fmt.label(folder.path)
                enabled: folder.mode !== "list"
                // after a pause in typing; Enter at once; empty: back to the folder
                input.onTextChanged: searchDelay.restart()
                onAccepted: win.runSearch()
                onEscaped: win.closeSearch()
                // left empty: the path comes back
                input.onActiveFocusChanged: if (!input.activeFocus && !text.trim().length && folder.mode !== "search" && !filters.hovering) win.searchOpen = false
                Timer { id: searchDelay; interval: win.byMeaning ? 900 : 350
                    onTriggered: if (search.text.trim() !== (win.byMeaning ? meaningPanel.query : folder.query)) win.runSearch() }
                Keys.onDownPressed: files.forceActiveFocus()
            }
            Seg {
                id: meaningSeg
                visible: win.searchShown && Ai.can["files.meaning"]
                anchors.right: crumbs.right
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.controlSm
                model: [{ text: "Keyword", icon: "" }, { text: "Semantic", icon: "list-magnifying-glass" }]
                currentIndex: win.meaning ? 1 : 0
                onActivated: (i) => win.meaning = i === 1
            }
            Row {
                id: tail
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                IconButton { compact: true; visible: root.level < 3 && Ops.undoText.length + Ops.redoText.length > 0; icon: "arrow-counter-clockwise"; enabled: Ops.undoText.length > 0 && !Ops.busy; tip: ("Undo " + Ops.undoText).trim() + " (Ctrl+Z)"; onClicked: Ops.undo() }
                IconButton { compact: true; visible: root.level < 3 && Ops.redoText.length > 0; icon: "arrow-clockwise"; enabled: !Ops.busy; tip: "Redo " + Ops.redoText + " (Ctrl+Shift+Z)"; onClicked: Ops.redo() }
                IconButton { compact: true; visible: root.level < 3 && !win.choosing && !strip.visible; icon: "plus"; tip: "New tab (Ctrl+T)"; onClicked: win.newTab("") }
                IconButton { compact: true; visible: root.level < 3 && !win.choosing; icon: "columns"; checked: win.split; tip: "Split view (Ctrl+\\)"; onClicked: win.setSplit(!win.split) }
                IconButton {
                    id: orderButton
                    compact: true
                    icon: folder.descending ? "sort-descending" : "sort-ascending"
                    checked: order.visible
                    tip: folder.sortKey === "given" ? "Sort: last opened" : "Sort: " + folder.sortKey + " · " + Fmt.directions(folder.sortKey)[folder.descending ? 1 : 0]
                    onClicked: order.visible ? order.close() : order.open()
                    Order { id: order; folder: win.folder; y: parent.height + Theme.px(6); x: parent.width - width }
                }
                Seg {
                    height: Theme.controlSm
                    iconsOnly: true
                    model: [{ text: "List (Ctrl+1)", icon: "list" }, { text: "Grid (Ctrl+2)", icon: "squares-four" }]
                    currentIndex: win.grid ? 1 : 0
                    onActivated: (i) => win.grid = i === 1
                }
                Button {
                    compact: true
                    icon: folder.showHidden ? "eye" : "eye-slash"
                    text: root.level ? "" : "hidden"
                    checked: folder.showHidden
                    tip: (folder.showHidden ? "Hide" : "Show") + " hidden files (Ctrl+H)"
                    onClicked: win.setHidden(!folder.showHidden)
                }
                IconButton { compact: true; icon: "sidebar"; checked: preview.visible; enabled: root.level < 3; tip: "Details (Ctrl+I)"; onClicked: win.showPreview = !win.showPreview }
            }
        }

        Divider {
            id: rule
            anchors.top: nav.bottom
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: -Theme.padX
            anchors.rightMargin: -Theme.padX
        }

        // ── places
        Places {
            id: places
            visible: root.level < 2
            width: visible ? Theme.px(236) : 0
            anchors.top: rule.bottom
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.padY
            anchors.left: parent.left
            current: folder.mode === "folder" ? folder.path : ""
            currentTag: win.pane.currentTag
            recent: win.pane.isRecent
            searches: win.searches
            search: win.pane.savedSearch
            onGo: (p) => win.go(p)
            onShowTag: (t) => win.pane.showTag(t)
            onShowRecent: win.pane.showRecent()
            onShowSearch: (s) => win.showSearch(s)
            onRemoveSearch: (s) => win.saveSearches(win.searches.filter(o => o.name !== s.name))
            onServerAsked: server.ask()
            onUnlockAsked: (object, name) => unlocking.ask(object, name)
            onNewTab: (p) => win.newTab(p, true)
            onDropped: (urls, path, copy) => win.drop(urls, path, copy)
            onIconAsked: (path, x, y) => iconPicker.ask(path, x, y)
        }
        Rectangle {
            visible: places.visible
            width: 1
            color: Theme.divider
            anchors.left: places.right
            anchors.leftMargin: Theme.padX
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
        }

        // ── a search's filters, or the matches by meaning, over the folder
        Filters {
            id: filters
            readonly property bool hovering: hover.hovered
            HoverHandler { id: hover }
            visible: win.searchShown && !win.byMeaning && folder.mode !== "list"
            folder: win.folder
            canSave: folder.mode === "search"
            anchors.top: rule.bottom
            anchors.topMargin: visible ? Theme.s3 : 0
            anchors.left: stage.left
            anchors.leftMargin: places.visible ? 0 : Theme.padX
            anchors.right: stage.right
            height: visible ? implicitHeight : 0
            onChanged: win.runSearch()
            onSaveAsked: searchName.begin(search.text.trim() || "Search in " + Fmt.label(folder.path), false)
        }
        Meaning {
            id: meaningPanel
            visible: win.byMeaning && query.length > 0
            under: folder.path
            anchors.top: rule.bottom
            anchors.topMargin: Theme.padY
            anchors.left: stage.left
            anchors.leftMargin: places.visible ? 0 : Theme.padX
            anchors.right: stage.right
            height: visible ? implicitHeight : 0
            onReveal: (p) => win.revealPath(p)
            onOpen: (p) => Ops.open([p])
        }

        // ── the folder, or two
        component Side: Pane {
            grid: win.grid
            cell: Theme.px(win.cell)
            headed: win.split
            active: win.pane === this
            nameFilters: win.choosing && chooser.filters.length ? chooser.filters[chooser.filter].globs : []
            onFailed: (m) => toast.show(m)
            onOpened: (i) => win.openFile(i)
            onTabAsked: (p) => win.newTab(p, true)
            onDropped: (urls, dest, copy) => win.drop(urls, dest, copy)
            onShown: if (win.pane === this) win.updatePreview()
            onWent: if (win.pane === this) win.syncSearch()
            view.onLookAsked: win.quickLook()
            view.onZoomAsked: (f) => win.setCell(win.cell * f)
            view.onSizeAsked: (c) => win.setCell(c / Theme.scale)
        }
        Item {
            id: stage
            anchors.top: meaningPanel.visible ? meaningPanel.bottom : filters.visible ? filters.bottom : rule.bottom
            anchors.topMargin: meaningPanel.visible || filters.visible ? Theme.s3 : 0
            anchors.bottom: parent.bottom
            anchors.left: places.visible ? places.right : parent.left
            anchors.leftMargin: places.visible ? Theme.padX + 1 : -Theme.padX
            anchors.right: preview.visible ? preview.left : parent.right
            anchors.rightMargin: preview.visible ? Theme.padX : -Theme.padX
            Side {
                id: first
                width: win.split ? Math.floor((stage.width - 1) / 2) : stage.width
                height: stage.height
                onEntered: win.inSecond = false
            }
            Rectangle { visible: win.split; x: first.width; width: 1; height: stage.height; color: Theme.divider }
            Loader {
                id: second
                active: win.split
                x: first.width + 1
                width: stage.width - x
                height: stage.height
                sourceComponent: Side {
                    onEntered: win.inSecond = true
                    Component.onCompleted: { folder.showHidden = first.folder.showHidden; folder.reloadOrder() }
                }
            }
        }

        // ── details
        Rectangle {
            visible: preview.visible
            width: 1
            color: Theme.divider
            anchors.right: preview.left
            anchors.rightMargin: Theme.padX
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
        }
        Preview {
            id: preview
            visible: win.showPreview && root.level < 3
            width: !visible ? 0 : root.level === 0 ? Theme.px(380) : Theme.px(340)
            anchors.top: rule.bottom
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.padY
            anchors.right: parent.right
            folder: win.folder
            other: win.other && win.other.folder.mode === "folder" && win.other.folder.path !== Ops.trashPath ? win.other.folder.path : ""
            onSendAsked: (move) => conflicts.begin(win.sel, other, move)
            onRenameAsked: win.renameSelected()
            onPasteAsked: (asLink) => win.paste(asLink)
            onCompressAsked: compress.ask(win.sel)
            onExtractAsked: win.extractTo(win.sel[0])
            onPropertiesAsked: win.showProperties()
            onLookAsked: win.quickLook()
            onPatternAsked: pattern.begin("*", false)
            onDeleteAsked: confirm.ask(win.sel)
            onEmptyAsked: confirm.askEmpty()
            onOpenWith: (x, y) => win.openWithMenu(folder.selectedPaths(), x, y)
            onToPhone: (x, y) => win.phoneMenu(folder.selectedPaths(), x, y)
            onTagAsked: (x, y) => tagger.ask(folder.selectedPaths(), x, y)
            onNewAsked: (what) => naming.ask(what)
        }

        // ── something went wrong
        Frost {
            id: toast
            source: stage
            property string message
            function show(m) { message = m; hideToast.restart() }
            visible: hideToast.running
            z: 10
            anchors.horizontalCenter: stage.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(48)
            width: Math.min(stage.width - Theme.s4 * 2, toastRow.implicitWidth + Theme.s3 * 2)
            height: toastRow.implicitHeight + Theme.s2 * 2
            border.color: Theme.orange
            Timer { id: hideToast; interval: 4500 }
            Row {
                id: toastRow
                anchors.centerIn: parent
                spacing: Theme.s2
                Icon { name: "warning-circle"; size: Theme.px(15); color: Theme.orange; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: toast.message
                    width: Math.min(implicitWidth, stage.width - Theme.px(120))
                    elide: Text.ElideRight
                    color: Theme.textPrimary
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsBody
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea { anchors.fill: parent; onClicked: hideToast.stop() }
        }
    }

    // ── drops: onto a folder, a place, the background (this folder) or the trash
    function drop(urls, dest, copy) {
        const paths = [];
        for (const u of urls) {
            const s = u.toString();
            if (s.startsWith("file://")) paths.push(decodeURIComponent(s.slice(7)));
        }
        if (!paths.length) return;
        if (dest === "trash") Ops.trash(paths);
        else conflicts.begin(paths, dest, !copy);
    }

    // ── choices under the open with / send to device buttons
    Menu { id: menu }
    function openWithMenu(paths, x, y) {
        const apps = Ops.appsFor(paths[0]);
        if (!apps.length) { toast.show("No application is available for this file type"); return; }
        menu.openAt(x, y, apps.slice(0, 14).map(a => ({ raw: true, text: a.name + (a.isDefault ? "  ·  default" : ""), icon: a.isDefault ? "star" : "app-window", run: () => Ops.openWith(a.id, paths) })));
    }
    function phoneMenu(paths, x, y) {
        menu.openAt(x, y, Ops.phones.map(p => ({ raw: true, text: p.name, icon: "device-mobile", enabled: p.reachable, keys: p.reachable ? "" : "offline", run: () => Ops.sendToPhone(p.id, paths) })));
    }

    // ── the dialogs
    Conflicts { id: conflicts }
    BatchRename { id: batch }
    Compress { id: compress }
    Server { id: server }
    Properties { id: properties }
    QuickLook {
        id: look
        folder: win.folder
        onMoved: (r) => win.files.moveTo(r, false)
        onOpened_: win.pane.activate(row, false)
        onClosed: win.files.forceActiveFocus()
    }
    NameBox {
        id: rename
        property string path
        title: "rename"
        action: "rename"
        function ask(p) { path = p; begin(p.split("/").pop(), !folder.info(p).isDir) }
        onDone: (name) => {
            const e = Ops.rename(path, name);
            if (e.length) { error = e; return; }
            win.pane.pendingSelect = [path.slice(0, path.lastIndexOf("/") + 1) + name.trim()];
            close();
        }
    }
    NameBox {
        id: naming
        property string what
        title: what === "folder" ? "new folder" : "new text file"
        action: "create"
        function ask(w) { what = w; begin(w === "folder" ? "New folder" : "Untitled.txt", w !== "folder") }
        onDone: (name) => {
            if (name.includes("/")) { error = "A name cannot contain /"; return; }
            const p = what === "folder" ? Ops.makeFolder(folder.path, name.trim()) : Ops.makeFile(folder.path, name.trim());
            if (p.length) { win.pane.pendingSelect = [p]; folder.refresh(); close(); }
        }
    }
    NameBox {
        id: pattern
        title: "select by pattern"
        action: "select"
        note: "* matches any characters, ? matches one. Separate patterns with a semicolon."
        placeholder: "Pattern"
        onDone: (t) => { if (folder.selectMatching(t)) close(); else error = "No matching items" }
    }
    NameBox {
        id: searchName
        title: "save search"
        action: "save"
        placeholder: "Name"
        onDone: (t) => {
            const s = { name: t.trim(), path: folder.path, query: folder.query, filter: folder.filter };
            win.saveSearches(win.searches.filter(o => o.name !== s.name).concat([s]));
            win.pane.savedSearch = s;
            close();
        }
    }
    NameBox {
        id: unlocking
        property string object
        property bool busy: false
        title: "unlock drive"
        action: busy ? "unlocking…" : "unlock"
        placeholder: "Passphrase"
        secret: true
        function ask(o, name) { object = o; note = name; busy = false; begin("", false) }
        onDone: (t) => { if (busy) return; busy = true; Ops.unlockDrive(object, t) }
    }
    NameBox {
        id: archivePassword
        property string archive
        property string dest
        title: "password required"
        action: "extract"
        placeholder: "Password"
        secret: true
        function ask(a, d, wrong) { archive = a; dest = d; note = a.split("/").pop(); begin("", false); if (wrong) error = "Incorrect password" }
        onDone: (t) => { Ops.extract(archive, dest, t); close() }
    }

    // ── tags for the selection: toggle the existing ones, or type a new one
    Popup {
        id: tagger
        property var paths: []
        width: Theme.px(260)
        function ask(p, x, y) {
            paths = p;
            tagger.x = Math.min(x, win.width - width - Theme.s3);
            tagger.y = y;
            tagField.text = "";
            open();
            tagField.input.forceActiveFocus();
        }
        function onAll(t) { return paths.length > 0 && paths.every(p => Ops.tagsOf(p).includes(t)) }
        contentItem: Column {
            spacing: Theme.px(2)
            Field {
                id: tagField
                width: parent.width
                icon: "tag"
                placeholder: "New tag"
                onAccepted: { if (text.trim().length) { Ops.setTag(tagger.paths, text.trim(), true); text = ""; } }
                onEscaped: tagger.close()
            }
            Item { width: 1; height: Theme.px(4) }
            Repeater {
                model: Ops.tags
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: Ops.tags.length >= 0 && tagger.onAll(modelData.name)
                    width: parent.width
                    height: Theme.controlSm
                    radius: Theme.rControl
                    color: rowArea.containsMouse ? Theme.hoverBg : "transparent"
                    Rectangle { id: dot; width: Theme.px(8); height: width; radius: Theme.px(2); color: Fmt.tagColor(modelData.color); x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
                    Txt {
                        text: modelData.name
                        color: Theme.textPrimary
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsBody
                        anchors.left: dot.right
                        anchors.leftMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Icon { visible: on; name: "check"; size: Theme.px(13); color: Theme.primary; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
                    MouseArea { id: rowArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Ops.setTag(tagger.paths, modelData.name, !on) }
                }
            }
        }
    }

    // ── a pin's icon
    Popup {
        id: iconPicker
        property string path
        readonly property var icons: ["push-pin", "folder", "folder-simple", "house", "star", "heart", "bookmark-simple",
            "graduation-cap", "book-open", "books", "flask", "atom", "planet", "rocket", "code", "terminal-window",
            "git-branch", "cloud", "hard-drives", "image", "camera", "film-strip", "music-notes", "game-controller",
            "briefcase", "chart-line", "pen-nib", "lightbulb", "globe", "coffee", "archive", "download-simple",
            "file-text", "tag", "clock", "lock"]
        width: Theme.px(8) * 2 + Theme.controlSm * 6 + Theme.px(4) * 5
        padding: Theme.px(8)
        function ask(p, x, y) { path = p; iconPicker.x = x; iconPicker.y = y; open() }
        contentItem: Grid {
            columns: 6
            spacing: Theme.px(4)
            Repeater {
                model: iconPicker.icons
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool on: Ops.places.some(p => p.path === iconPicker.path && p.icon === modelData)
                    width: Theme.controlSm
                    height: Theme.controlSm
                    radius: Theme.rControl
                    color: on ? Theme.selBg : pick.containsMouse ? Theme.hoverBg : "transparent"
                    border.width: on ? Theme.selOutline : 0
                    border.color: Theme.primary
                    Icon { anchors.centerIn: parent; name: modelData; size: Theme.px(15); color: on ? Theme.primary : Theme.textBody }
                    MouseArea {
                        id: pick
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Ops.setPinIcon(iconPicker.path, modelData); iconPicker.close() }
                    }
                }
            }
        }
    }

    // ── deleting for good asks first
    Popup {
        id: confirm
        property var paths: []
        property bool emptying: false
        parent: C.Overlay.overlay
        anchors.centerIn: parent
        width: Theme.px(400)
        modal: true
        function ask(p) { paths = p; emptying = false; open() }
        function askEmpty() { paths = []; emptying = true; open() }
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: confirm.emptying ? "empty Trash" : "delete permanently" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: (confirm.emptying ? Ops.trashCount + (Ops.trashCount === 1 ? " item" : " items")
                    : confirm.paths.length === 1 ? "“" + confirm.paths[0].split("/").pop() + "”" : confirm.paths.length + " items") + " will be deleted permanently. This cannot be undone."
                color: Theme.textBody
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: confirm.close() }
                Button {
                    compact: true
                    kind: "danger"
                    icon: "trash"
                    text: "delete"
                    onClicked: { if (confirm.emptying) Ops.emptyTrash(); else Ops.deleteForever(confirm.paths); confirm.close(); }
                }
            }
        }
    }

    // ── choosing: what for, a name to save under, the kind of file, and the answer
    Item {
        id: chooseBar
        visible: win.choosing
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: visible ? Theme.px(60) : 0
        Divider { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right }
        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.padX
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            Field {
                id: nameField
                visible: chooser.mode === "save"
                width: Theme.px(360)
                icon: "file"
                placeholder: "File name"
                text: chooser.name
                onAccepted: win.choose()
                onEscaped: files.forceActiveFocus()
                function pick() {
                    input.forceActiveFocus();
                    const dot = text.lastIndexOf(".");            // the name, not its extension
                    input.select(0, dot > 0 ? dot : text.length);
                }
            }
            Txt {
                visible: chooser.mode !== "save"
                anchors.verticalCenter: parent.verticalCenter
                text: chooser.mode === "folder" ? (folder.selectedCount === 1 && folder.get(folder.firstSelected()).isDir
                                                   ? folder.get(folder.firstSelected()).name : Fmt.label(folder.path))
                    : folder.selectedCount > 0 ? (folder.selectedCount === 1 ? folder.get(folder.firstSelected()).name : folder.selectedCount + " selected")
                    : "No file selected"
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
                elide: Text.ElideMiddle
                width: Math.min(implicitWidth, Theme.px(420))
            }
            Button {
                id: filterButton
                visible: chooser.filters.length > 0
                icon: "funnel"
                text: chooser.filters.length ? chooser.filters[chooser.filter].name : ""
                onClicked: {
                    const g = mapToItem(null, 0, 0);
                    menu.openAt(g.x, g.y - Theme.px(8) - chooser.filters.length * Theme.px(34),
                                chooser.filters.map((f, i) => ({ text: f.name, icon: i === chooser.filter ? "check" : "funnel",
                                                                  run: () => chooser.filter = i })));
                }
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: Theme.padX
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            Button { text: "cancel"; tip: "Cancel (Esc)"; onClicked: chooser.cancel() }
            Button {
                kind: "primary"
                icon: chooser.mode === "save" ? "floppy-disk" : chooser.mode === "folder" ? "folder-open" : "check"
                text: chooser.accept.length ? chooser.accept
                    : chooser.mode === "save" ? "save" : chooser.mode === "folder" ? "choose folder" : "open"
                enabled: chooser.mode === "save" ? nameField.text.trim().length > 0
                       : chooser.mode === "folder" ? folder.mode === "folder" || folder.selectedCount === 1
                       : folder.selectedCount > 0
                onClicked: win.choose()
            }
        }
    }
    Popup {
        id: replacing
        property string path
        parent: C.Overlay.overlay
        anchors.centerIn: parent
        width: Theme.px(380)
        modal: true
        function ask(p) { path = p; open() }
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "replace" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                text: "“" + replacing.path.split("/").pop() + "” already exists. Replacing it overwrites its contents."
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: replacing.close() }
                Button {
                    compact: true
                    kind: "danger"
                    icon: "floppy-disk"
                    text: "replace"
                    onClicked: { Store.setValue("files/chooseFolder", folder.path); chooser.done([replacing.path]); }
                }
            }
        }
    }
}
