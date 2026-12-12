import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeFiles

// shade files: a glass window with places on the left, a folder (list or grid) in the middle and
// what is selected on the right. Git status, tags, search through names and contents.
Window {
    id: win
    width: Store.number("files/width", 1440)
    height: Store.number("files/height", 900)
    minimumWidth: 640
    minimumHeight: 460
    visible: true
    color: Theme.windowTint
    title: choosing && chooser.title.length ? chooser.title
         : (folder.mode === "list" ? folder.title : folder.mode === "search" ? "search" : Fmt.label(folder.path)) + " — shade files"

    // another app asked for a file / folder / a place to save (the portal in service.cpp)
    readonly property bool choosing: chooser.mode.length > 0

    property bool grid: Store.flag("files/grid", false)
    property bool showPreview: Store.flag("files/preview", true)
    property string currentTag: ""
    // Ctrl+F: the search field stands in for the path until it's emptied or Esc
    property bool searchOpen: false
    readonly property bool searchShown: searchOpen || folder.mode === "search"
    function openSearch() {
        if (folder.mode === "list") return;
        crumbs.editing = false;
        searchOpen = true;
        search.input.forceActiveFocus();
        search.input.selectAll();
    }
    function closeSearch() {
        searchOpen = false;
        search.text = "";
        folder.search("");
        files.forceActiveFocus();
    }

    FolderModel {
        id: folder
        showHidden: Store.flag("files/hidden", false)
        sortKey: Store.value("files/sort", "name")
        descending: Store.flag("files/descending", false)
        nameFilters: win.choosing && chooser.filters.length ? chooser.filters[chooser.filter].globs : []
        onSelectionChanged: win.updatePreview()
        onRelisted: win.updatePreview()
        onPathChanged: win.updatePreview()
    }

    // ── going places, with back / forward
    property var behind: []
    property var ahead: []
    function go(path) {
        if (!path || !path.length) return false;
        if (path.startsWith("~")) path = homePath + path.slice(1);
        if (path.startsWith("file://")) path = decodeURIComponent(path.slice(7));
        if (path === folder.path && folder.mode === "folder") return true;
        const from = folder.mode === "folder" ? folder.path : "";
        if (!show(path)) return false;
        if (from.length) { behind.push(from); ahead = []; behindChanged(); }
        return true;
    }
    function show(path) {
        currentTag = "";
        search.text = "";
        searchOpen = false;
        if (!folder.setFolder(path)) {
            toast.show(folder.error.length ? folder.error : "can't open " + path);
            return false;
        }
        files.forceActiveFocus();
        return true;
    }
    function back() {
        if (!behind.length) return;
        const to = behind.pop();
        if (folder.mode === "folder") ahead.push(folder.path);
        show(to);
        behindChanged(); aheadChanged();
    }
    function forward() {
        if (!ahead.length) return;
        const to = ahead.pop();
        if (folder.mode === "folder") behind.push(folder.path);
        show(to);
        behindChanged(); aheadChanged();
    }
    // up, keeping the folder we came out of selected
    function up() {
        if (folder.mode !== "folder") { show(folder.path); return; }
        if (folder.path === "/") return;
        const child = folder.path;
        if (go(child.slice(0, child.lastIndexOf("/")) || "/")) pendingSelect = [child], updatePreview();
    }
    function showTag(t) {
        currentTag = t;
        search.text = "";
        searchOpen = false;
        folder.setList(Ops.tagged(t), t);
        files.forceActiveFocus();
    }
    Connections {
        target: Ops
        function onTagsChanged() { if (folder.mode === "list" && win.currentTag.length) folder.setList(Ops.tagged(win.currentTag), win.currentTag) }
        function onError(message) { toast.show(message) }
        // a new folder / archive / pasted file: select it once it's listed
        function onFinished(kind, created) { win.pendingSelect = created; folder.refresh() }
    }
    property var pendingSelect: []
    // Enter, a double click, → on a folder: in (from the keyboard with the first item selected,
    // so the arrows carry on); on a file: open it
    function activate(i, byKey) {
        const m = folder.get(i);
        if (!m.path) return;
        if (m.isDir) {
            if (folder.path === Ops.trashPath) return;
            if (go(m.path) && byKey && folder.count) { files.current = 0; folder.select(0, 0); }
        } else if (choosing) {
            if (chooser.mode === "save") nameField.text = m.name;
            if (chooser.mode !== "folder") choose();
        } else {
            Ops.open(folder.selectedPaths().length > 1 && m.selected ? folder.selectedPaths() : [m.path]);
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
                  : folder.mode === "folder" && folder.path !== Ops.trashPath ? [folder.path] : [];
        } else {
            const name = nameField.text.trim();
            if (!name.length || name.includes("/") || folder.mode !== "folder") { nameField.input.forceActiveFocus(); return; }
            const path = (folder.path === "/" ? "" : folder.path) + "/" + name;
            const there = folder.info(path);
            if (there.isDir) { go(path); return; }
            if (there.path !== undefined && !replacing.visible) { replacing.ask(path); return; }
            paths = [path];
        }
        if (!paths.length) return;
        Store.setValue("files/chooseFolder", folder.mode === "folder" ? folder.path : paths[0].slice(0, paths[0].lastIndexOf("/")));
        chooser.done(paths);
    }

    // the right panel follows the selection (nothing selected: the folder itself)
    function updatePreview() {
        if (pendingSelect.length) {
            const p = pendingSelect;
            pendingSelect = [];
            folder.selectPaths(p);
            const i = folder.indexOf(p[0]);
            if (i >= 0) { files.current = i; files.view.positionViewAtIndex(i, ListView.Contain); }
            return;                          // selectionChanged comes back here
        }
        const n = folder.selectedCount;
        preview.count = n;
        preview.item = n > 0 ? folder.get(folder.firstSelected()) : folder.mode === "folder" ? folder.info(folder.path) : ({});
    }

    // Ctrl+P: pin the selected folder (else this one); again: unpin
    function togglePin() {
        const one = folder.selectedCount === 1 ? folder.get(folder.firstSelected()) : null;
        const dir = one && one.isDir ? one.path : folder.mode === "folder" ? folder.path : "";
        if (!dir.length) return;
        if (Ops.isPinned(dir)) Ops.unpin(dir); else Ops.pin(dir);
    }

    Component.onCompleted: {
        if (choosing && !startPath.length) {
            if (!show(Store.value("files/chooseFolder", homePath))) show(homePath);
        } else if (startPath.length) {
            const info = folder.info(startPath);
            const dir = info.isDir ? startPath : startPath.slice(0, startPath.lastIndexOf("/")) || "/";
            show(dir);
            if (!info.isDir) pendingSelect = [startPath], updatePreview();
        } else if (!show(Store.value("files/folder", homePath))) {
            show(homePath);
        }
    }
    onClosing: {
        if (choosing) chooser.cancel();
        Store.setValue("files/width", width);
        Store.setValue("files/height", height);
        Store.setValue("files/grid", grid);
        Store.setValue("files/preview", showPreview);
        Store.setValue("files/hidden", folder.showHidden);
        Store.setValue("files/sort", folder.sortKey);
        Store.setValue("files/descending", folder.descending);
        if (folder.mode === "folder" && !choosing) Store.setValue("files/folder", folder.path);
    }

    // ── keyboard
    // (the counts are read so the list is re-read when the selection or the folder changes)
    readonly property var sel: folder.selectedCount >= 0 && folder.count >= 0 ? folder.selectedPaths() : []
    readonly property bool inFolder: folder.mode === "folder" && folder.path !== Ops.trashPath
    Shortcut { sequence: "Ctrl+P"; onActivated: win.togglePin() }
    Shortcut { sequences: [StandardKey.Back]; onActivated: win.back() }            // Alt+←
    Shortcut { sequences: [StandardKey.Forward]; onActivated: win.forward() }      // Alt+→
    Shortcut { sequences: ["Alt+Up", "Backspace"]; onActivated: win.up() }
    Shortcut { sequence: "Alt+Home"; onActivated: win.go(homePath) }
    Shortcut { sequence: "Ctrl+L"; onActivated: { if (win.searchShown) win.closeSearch(); crumbs.edit() } }
    Shortcut { sequences: [StandardKey.Find]; onActivated: win.openSearch() }
    Shortcut { sequence: "Ctrl+H"; onActivated: folder.showHidden = !folder.showHidden }
    Shortcut { sequence: "Ctrl+1"; onActivated: win.grid = false }
    Shortcut { sequence: "Ctrl+2"; onActivated: win.grid = true }
    Shortcut { sequence: "Ctrl+I"; onActivated: win.showPreview = !win.showPreview }
    Shortcut { sequences: [StandardKey.SelectAll]; onActivated: folder.selectAll() }
    Shortcut { sequences: [StandardKey.Copy]; enabled: win.sel.length > 0; onActivated: Ops.toClipboard(win.sel, false) }
    // Ctrl+X, not StandardKey.Cut: that also takes Shift+Del, which deletes for good here
    Shortcut { sequence: "Ctrl+X"; enabled: win.sel.length > 0 && win.inFolder; onActivated: Ops.toClipboard(win.sel, true) }
    Shortcut { sequences: [StandardKey.Paste]; enabled: win.inFolder && Ops.clipboardHasFiles; onActivated: Ops.paste(folder.path) }
    Shortcut { sequence: "Delete"; enabled: win.sel.length > 0; onActivated: folder.path === Ops.trashPath && folder.mode === "folder" ? confirm.ask(win.sel) : Ops.trash(win.sel) }
    Shortcut { sequence: "Shift+Delete"; enabled: win.sel.length > 0; onActivated: confirm.ask(win.sel) }
    Shortcut { sequence: "F2"; enabled: win.sel.length === 1; onActivated: rename.ask(win.sel[0]) }
    Shortcut { sequences: [StandardKey.Refresh]; onActivated: { folder.refresh(); Ops.refreshDrives(); Ops.refreshPhones() } }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.inFolder; onActivated: naming.ask("folder") }
    Shortcut { sequence: "Ctrl+Alt+T"; onActivated: Ops.terminal(folder.mode === "folder" ? folder.path : homePath) }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (crumbs.editing) crumbs.editing = false;
            else if (win.searchShown) win.closeSearch();
            else if (choosing && folder.selectedCount === 0) chooser.cancel();
            else folder.clearSelection();
            files.forceActiveFocus();
        }
    }

    ScaleKeys { anchors.fill: parent }

    // the mouse's back / forward buttons
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onClicked: (m) => m.button === Qt.BackButton ? win.back() : win.forward()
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

        // ── back / forward / up, the path (or the search, Ctrl+F), view, hidden, details
        Item {
            id: nav
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.controlSm + Theme.px(4)
            Row {
                id: arrows
                spacing: Theme.px(2)
                anchors.verticalCenter: parent.verticalCenter
                IconButton { compact: true; icon: "arrow-left"; enabled: win.behind.length > 0; tip: "back (Alt+←)"; onClicked: win.back() }
                IconButton { compact: true; icon: "arrow-right"; enabled: win.ahead.length > 0; tip: "forward (Alt+→)"; onClicked: win.forward() }
                IconButton { compact: true; icon: "arrow-up"; enabled: folder.mode !== "folder" || folder.path !== "/"; tip: "up (Alt+↑)"; onClicked: win.up() }
            }
            Crumbs {
                id: crumbs
                folder: folder
                visible: !win.searchShown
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
                anchors.right: crumbs.right
                anchors.verticalCenter: parent.verticalCenter
                height: crumbs.height
                icon: "magnifying-glass"
                placeholder: "search in " + (folder.mode === "folder" || folder.mode === "search" ? Fmt.label(folder.path) : "here") + " · contents too"
                enabled: folder.mode !== "list"
                // after a pause in typing; Enter at once; empty: back to the folder
                input.onTextChanged: searchDelay.restart()
                onAccepted: { searchDelay.stop(); folder.search(text.trim()) }
                onEscaped: win.closeSearch()
                // left empty: the path comes back
                input.onActiveFocusChanged: if (!input.activeFocus && !text.trim().length && folder.mode !== "search") win.searchOpen = false
                Timer { id: searchDelay; interval: 350; onTriggered: if (search.text.trim() !== folder.query) folder.search(search.text.trim()) }
                Keys.onDownPressed: files.forceActiveFocus()
            }
            Row {
                id: tail
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                Seg {
                    height: Theme.controlSm
                    iconsOnly: true
                    model: [{ text: "list (Ctrl+1)", icon: "list" }, { text: "grid (Ctrl+2)", icon: "squares-four" }]
                    currentIndex: win.grid ? 1 : 0
                    onActivated: (i) => win.grid = i === 1
                }
                Button {
                    compact: true
                    icon: folder.showHidden ? "eye" : "eye-slash"
                    text: root.level ? "" : "hidden"
                    checked: folder.showHidden
                    tip: (folder.showHidden ? "hide" : "show") + " dotfiles (Ctrl+H)"
                    onClicked: folder.showHidden = !folder.showHidden
                }
                IconButton { compact: true; icon: "sidebar"; checked: preview.visible; enabled: root.level < 3; tip: "details (Ctrl+I)"; onClicked: win.showPreview = !win.showPreview }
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
            currentTag: win.currentTag
            onGo: (p) => win.go(p)
            onShowTag: (t) => win.showTag(t)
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

        // ── the folder
        FileView {
            id: files
            folder: folder
            grid: win.grid
            focus: true
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
            anchors.left: places.visible ? places.right : parent.left
            anchors.leftMargin: places.visible ? Theme.padX + 1 : -Theme.padX
            anchors.right: preview.visible ? preview.left : parent.right
            anchors.rightMargin: preview.visible ? Theme.padX : -Theme.padX
            onActivated: (i, byKey) => win.activate(i, byKey)
            onLeave: win.up()
            onDropped: (urls, dest, copy) => win.drop(urls, dest, copy)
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
            folder: folder
            onRenameAsked: rename.ask(folder.selectedPaths()[0])
            onOpenWith: (x, y) => win.openWithMenu(folder.selectedPaths(), x, y)
            onToPhone: (x, y) => win.phoneMenu(folder.selectedPaths(), x, y)
            onTagAsked: (x, y) => tagger.ask(folder.selectedPaths(), x, y)
            onNewAsked: (what) => naming.ask(what)
        }

        // ── something went wrong
        Rectangle {
            id: toast
            property string message
            function show(m) { message = m; hideToast.restart() }
            visible: hideToast.running
            z: 10
            anchors.horizontalCenter: files.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(48)
            width: Math.min(files.width - Theme.s4 * 2, toastRow.implicitWidth + Theme.s3 * 2)
            height: toastRow.implicitHeight + Theme.s2 * 2
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: Theme.borderWidth
            border.color: Theme.orange
            Timer { id: hideToast; interval: 4500 }
            Row {
                id: toastRow
                anchors.centerIn: parent
                spacing: Theme.s2
                Icon { name: "warning-circle"; size: Theme.px(15); color: Theme.orange; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: toast.message
                    width: Math.min(implicitWidth, files.width - Theme.px(120))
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
        else if (copy) Ops.copy(paths, dest);
        else Ops.move(paths, dest);
    }

    // ── choices under the open with / to phone buttons
    Menu { id: menu }
    function openWithMenu(paths, x, y) {
        const apps = Ops.appsFor(paths[0]);
        if (!apps.length) { toast.show("no program says it opens this kind of file"); return; }
        menu.openAt(x, y, apps.slice(0, 14).map(a => ({ text: a.name + (a.isDefault ? "  ·  default" : ""), icon: a.isDefault ? "star" : "app-window", run: () => Ops.openWith(a.id, paths) })));
    }
    function phoneMenu(paths, x, y) {
        menu.openAt(x, y, Ops.phones.map(p => ({ text: p.name, icon: "device-mobile", enabled: p.reachable, keys: p.reachable ? "" : "offline", run: () => Ops.sendToPhone(p.id, paths) })));
    }

    // ── a name for something new, or a new name
    component NameBox: Popup {
        id: box
        property string title
        property string action
        property string error
        signal done(string name)
        parent: C.Overlay.overlay
        anchors.centerIn: parent
        width: Theme.px(380)
        modal: true
        function begin(name, selectStem) {
            error = "";
            field.text = name;
            open();
            field.input.forceActiveFocus();
            const dot = name.lastIndexOf(".");
            if (selectStem && dot > 0) field.input.select(0, dot); else field.input.selectAll();
        }
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; text: box.title }
            Field {
                id: field
                width: parent.width
                onAccepted: box.done(text)
                onEscaped: box.close()
                input.onTextChanged: box.error = ""
            }
            Txt {
                visible: box.error.length > 0
                text: box.error
                color: Theme.red
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: box.close() }
                Button { compact: true; kind: "primary"; text: box.action; enabled: field.text.trim().length > 0; onClicked: box.done(field.text) }
            }
        }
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
            win.pendingSelect = [path.slice(0, path.lastIndexOf("/") + 1) + name.trim()];
            close();
        }
    }
    NameBox {
        id: naming
        property string what
        title: what === "folder" ? "new folder" : "new text file"
        action: "make"
        function ask(w) { what = w; begin(w === "folder" ? "new folder" : "untitled.txt", w !== "folder") }
        onDone: (name) => {
            if (name.includes("/")) { error = "a name can't contain /"; return; }
            const p = what === "folder" ? Ops.makeFolder(folder.path, name.trim()) : Ops.makeFile(folder.path, name.trim());
            if (p.length) { win.pendingSelect = [p]; folder.refresh(); close(); }
        }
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
                placeholder: "new tag"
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
        width: Theme.px(380)
        modal: true
        function ask(p) { paths = p; emptying = false; open() }
        function askEmpty() { paths = []; emptying = true; open() }
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "delete for good" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                text: confirm.emptying ? "Everything in the trash (" + Ops.trashCount + (Ops.trashCount === 1 ? " item" : " items") + ") is deleted and can't be brought back."
                    : (confirm.paths.length === 1 ? confirm.paths[0].split("/").pop() : confirm.paths.length + " items") + " will be deleted and can't be brought back."
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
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
                placeholder: "file name"
                text: chooser.name
                onAccepted: win.choose()
                onEscaped: files.forceActiveFocus()
                Component.onCompleted: if (visible) {
                    input.forceActiveFocus();
                    const dot = text.lastIndexOf(".");            // the name, not its extension
                    input.select(0, dot > 0 ? dot : text.length);
                }
            }
            Txt {
                visible: chooser.mode !== "save"
                anchors.verticalCenter: parent.verticalCenter
                text: chooser.mode === "folder" ? (folder.selectedCount === 1 && folder.get(folder.firstSelected()).isDir
                                                   ? "the selected folder" : "this folder: " + Fmt.label(folder.path))
                    : folder.selectedCount > 0 ? (folder.selectedCount === 1 ? folder.get(folder.firstSelected()).name : folder.selectedCount + " selected")
                    : chooser.multiple ? "choose files" : "choose a file"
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
            Button { text: "cancel"; tip: "Esc"; onClicked: chooser.cancel() }
            Button {
                kind: "primary"
                icon: chooser.mode === "save" ? "floppy-disk" : chooser.mode === "folder" ? "folder-open" : "check"
                text: chooser.accept.length ? chooser.accept.toLowerCase()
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
                text: replacing.path.split("/").pop() + " is already here. Save over it?"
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
