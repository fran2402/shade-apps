import QtQuick
import Shade
import ShadeFiles

// One folder in the window: its model, its view, and where it has been. The window has one, or two
// side by side; a tab keeps the state of both (state(), restore()).
Item {
    id: pane
    readonly property alias folder: model
    readonly property alias view: files
    property alias grid: files.grid
    property alias cell: files.cell
    property bool active: true
    property bool headed: false            // side by side: its folder's name on top
    property var nameFilters: []
    property string currentTag: ""
    property var savedSearch: null         // the saved search shown (Places marks it)
    property bool isRecent: false
    property var behind: []
    property var ahead: []
    property var pendingSelect: []
    signal failed(string message)
    signal entered()                       // the mouse or the keyboard went in
    signal went()                          // to another folder, tag …
    signal shown()                         // another folder, list or selection
    signal opened(int index)               // a file
    signal tabAsked(string path)
    signal dropped(var urls, string dest, bool copy)

    readonly property string title: folder.mode === "list" ? folder.title : folder.mode === "search" ? "Search" : Fmt.label(folder.path)

    FolderModel {
        id: model
        nameFilters: pane.nameFilters
        onSelectionChanged: pane.follow()
        onRelisted: pane.follow()
        onPathChanged: pane.follow()
    }

    // ── going places, with back / forward
    function go(path) {
        if (!path || !path.length) return false;
        if (path.startsWith("~")) path = homePath + path.slice(1);
        if (path.startsWith("file://")) path = decodeURIComponent(path.slice(7));
        if (path === folder.path && folder.mode === "folder") return true;
        const from = folder.mode === "folder" ? folder.path : "";
        if (!show(path)) return false;
        if (from.length) { behind = behind.concat([from]); ahead = []; }
        return true;
    }
    function show(path) {
        leaveList();
        folder.filter = ({});
        if (!folder.setFolder(path)) {
            failed(folder.error.length ? folder.error : "Could not open " + path);
            return false;
        }
        files.forceActiveFocus();
        went();
        return true;
    }
    function leaveList() { currentTag = ""; savedSearch = null; isRecent = false }
    function back() {
        if (!behind.length) return;
        const to = behind[behind.length - 1], from = folder.path;
        if (folder.mode === "folder") ahead = ahead.concat([from]);
        behind = behind.slice(0, -1);
        show(to);
    }
    function forward() {
        if (!ahead.length) return;
        const to = ahead[ahead.length - 1], from = folder.path;
        if (folder.mode === "folder") behind = behind.concat([from]);
        ahead = ahead.slice(0, -1);
        show(to);
    }
    // up, keeping the folder we came out of selected
    function up() {
        if (folder.mode !== "folder") { show(folder.path); return; }
        if (folder.path === "/") return;
        const child = folder.path;
        if (go(child.slice(0, child.lastIndexOf("/")) || "/")) select([child]);
    }
    function showTag(t) {
        leaveList();
        currentTag = t;
        folder.setList(Ops.tagged(t), t);
        files.forceActiveFocus();
        went();
    }
    function showRecent() {
        leaveList();
        isRecent = true;
        folder.setList(Ops.recent(), "Recent", true);
        files.forceActiveFocus();
        went();
    }
    Connections {
        target: Ops
        function onTagsChanged() { if (folder.mode === "list" && pane.currentTag.length) folder.setList(Ops.tagged(pane.currentTag), pane.currentTag) }
    }

    // ── selecting: what isn't listed yet waits for the next listing
    function select(paths) { pendingSelect = paths; follow() }
    function follow() {
        if (pendingSelect.length) {
            const p = pendingSelect;
            pendingSelect = [];
            folder.selectPaths(p);
            const i = folder.indexOf(p[0]);
            if (i >= 0) { files.current = i; files.view.positionViewAtIndex(i, ListView.Contain); }
        }
        shown();
    }
    function activate(i, byKey) {
        const m = folder.get(i);
        if (!m.path) return;
        if (!m.isDir) { opened(i); return; }
        if (folder.path === Ops.trashPath && folder.mode === "folder") return;
        if (go(m.path) && byKey && folder.count) { files.current = 0; folder.select(0, 0); }
    }

    // ── what a tab keeps
    function state() {
        return { path: folder.path, mode: folder.mode, query: folder.query, filter: folder.filter, tag: currentTag, recent: isRecent, search: savedSearch,
                 behind: behind, ahead: ahead, selected: folder.selectedPaths(), y: files.view.contentY };
    }
    function restore(s) {
        behind = s.behind || []; ahead = s.ahead || [];
        if (s.tag) showTag(s.tag);
        else if (s.recent) showRecent();
        else {
            if (!show(s.path)) show(homePath);
            if (s.mode === "search") { folder.filter = s.filter; savedSearch = s.search; folder.search(s.query); }
        }
        if (s.selected && s.selected.length) folder.selectPaths(s.selected);
        const y = s.y || 0;
        Qt.callLater(() => { files.view.contentY = Math.min(y, Math.max(0, files.view.contentHeight - files.view.height)) });
    }

    Rectangle {
        id: header
        visible: pane.headed
        width: parent.width
        height: visible ? Theme.px(30) : 0
        color: pane.active ? Theme.selBg : "transparent"
        Icon { id: hi; x: Theme.s4; anchors.verticalCenter: parent.verticalCenter; name: pane.currentTag.length ? "tag" : folder.mode === "search" ? "magnifying-glass" : "folder-simple"; size: Theme.px(13); color: pane.active ? Theme.primary : Theme.textFaint }
        Txt { anchors.left: hi.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: pane.title; font.weight: Theme.wStrong; color: pane.active ? Theme.textPrimary : Theme.textMuted }
        MouseArea { anchors.fill: parent; onClicked: files.forceActiveFocus() }
    }
    FileView {
        id: files
        folder: model
        focus: true
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        onActiveFocusChanged: if (activeFocus) pane.entered()
        onActivated: (i, byKey) => pane.activate(i, byKey)
        onLeave: pane.up()
        onTabAsked: (p) => pane.tabAsked(p)
        onDropped: (urls, dest, copy) => pane.dropped(urls, dest, copy)
    }
}
