import QtQuick
import QtQuick.Window
import Shade
import ShadePhotos

// shade photos: one picture large, its folder as a strip underneath, and on the right either
// what the camera recorded (view) or the tools (edit): crop and turn, light and colour, looks.
// Saving over a photo keeps the original aside, so it can always come back.
Window {
    id: win
    width: Store.number("photos/width", 1500)
    height: Store.number("photos/height", 920)
    minimumWidth: 640
    minimumHeight: 460
    visible: true
    // the window's own colour stays translucent: an opaque one makes Qt send the compositor an
    // opaque region on the next resize, which it never takes back, so the blur stays off after
    // leaving full screen. The black goes on an item instead (declared first: drawn beneath all).
    color: Theme.windowTint
    Rectangle { anchors.fill: parent; color: "black"; visible: slideshow.running || full }
    title: (current.length ? fileName(current) + " — " : "") + "shade photos"

    readonly property bool full: visibility === Window.FullScreen
    property string folder: ""
    property var photos: []
    property int index: -1
    readonly property string current: index >= 0 && index < photos.length ? photos[index] : ""
    property string mode: "view"                       // view · edit
    readonly property bool editing: mode === "edit"
    property bool showPanel: Store.flag("photos/panel", true)
    readonly property bool panelShown: showPanel && !slideshow.running && !full && width >= Theme.px(900)
    readonly property var globs: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.gif", "*.bmp", "*.tif", "*.tiff", "*.avif",
                                  "*.heic", "*.heif", "*.jxl", "*.svg", "*.JPG", "*.JPEG", "*.PNG", "*.HEIC", "*.WEBP"]

    function notify(m, k) { toast.show(m, k) }
    function copyPicture(p) { return editor.copyImage(p) }
    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function dirName(p) { const d = p.slice(0, p.lastIndexOf("/")); return d.slice(d.lastIndexOf("/") + 1) }

    // a picture: its folder, at it. A folder: from the start.
    function openPath(path) {
        if (!path || !Os.exists(path)) return false;
        const isDir = Os.isDir(path);
        const dir = isDir ? path : path.slice(0, path.lastIndexOf("/"));
        const all = [...new Set(Os.list(dir, globs))];
        if (!all.length && isDir) { toast.show("no pictures in " + fileName(path), "warn"); return false; }
        folder = dir;
        photos = all;
        index = isDir ? 0 : Math.max(0, all.indexOf(path));
        Store.setValue("photos/folder", dir);
        return true;
    }
    function go(i) {
        if (!photos.length) return;
        i = (i + photos.length) % photos.length;
        if (i === index) return;
        leave(() => { index = i; mode = mode === "edit" ? "edit" : "view" });
    }
    // edits not saved: ask before they're lost
    function leave(then) {
        if (editor.edited && !editor.saving) { unsaved.ask(then); return; }
        then();
    }
    function chooseFolder() {
        Os.run(["shade-files", "--choose", "open", "--title", "open pictures", "--accept", "open",
                "--filters", JSON.stringify([{ name: "Pictures", globs: globs }]), folder.length ? folder : Os.home + "/Pictures"],
               function (code, out) {
                   if (code === -1) { toast.show("needs shade-files to pick; or start with a path", "warn"); return; }
                   let r = {};
                   try { r = JSON.parse(out); } catch (e) { return; }
                   if (r.paths && r.paths.length) win.leave(() => win.openPath(r.paths[0]));
               }, "", 0);
    }
    function remove() {
        const p = current;
        if (!p.length) return;
        if (!Os.trash(p)) { toast.show("couldn't move it to the trash", "warn"); return; }
        const list = photos.slice();
        list.splice(index, 1);
        const i = Math.min(index, list.length - 1);
        editor.edit = {};
        photos = list;
        index = i;
        toast.show(fileName(p) + " moved to the trash", "done");
    }

    // ── the crop's shape: free, the picture's own, or a fixed one (turned to match the picture)
    property string aspect: "free"
    readonly property var aspects: [["free", "free"], ["original", "orig"], ["1:1", "1:1"], ["4:5", "4:5"], ["3:2", "3:2"], ["16:9", "16:9"]]
    function rotatedSize() {
        const t = (editor.edit.rotate || 0) % 180 !== 0;
        return { w: t ? editor.sourceHeight : editor.sourceWidth, h: t ? editor.sourceWidth : editor.sourceHeight };
    }
    function aspectRatio() {
        const s = rotatedSize();
        if (aspect === "free" || !s.w) return 0;
        if (aspect === "original") return s.w / s.h;
        const parts = aspect.split(":").map(Number);
        let r = parts[0] / parts[1];
        if (s.h > s.w && r > 1) r = 1 / r;          // a tall picture gets the tall version
        return r;
    }
    // the biggest crop of that shape, in the middle
    function setAspect(name) {
        aspect = name;
        const r = aspectRatio(), s = rotatedSize();
        if (!r) { change("crop", { x: 0, y: 0, w: 1, h: 1 }); return; }
        let w = 1, h = (s.w / r) / s.h;
        if (h > 1) { h = 1; w = (s.h * r) / s.w; }
        change("crop", { x: (1 - w) / 2, y: (1 - h) / 2, w: w, h: h });
    }
    function turn(deg) {
        changeMany({ rotate: ((editor.edit.rotate || 0) + deg + 360) % 360, crop: { x: 0, y: 0, w: 1, h: 1 } });
        if (aspect !== "free") Qt.callLater(() => { const a = aspect; history = history.slice(0, -1); setAspect(a) });
    }

    // ── editing, with undo
    property var history: []
    property var future: []
    function change(key, value, live) {
        const e = Object.assign({}, editor.edit);
        if (!live) { history = history.concat([editor.edit]).slice(-60); future = []; }
        e[key] = value;
        editor.edit = e;
    }
    function changeMany(obj) {
        history = history.concat([editor.edit]).slice(-60);
        future = [];
        editor.edit = Object.assign({}, editor.edit, obj);
    }
    function undo() { if (!history.length) return; future = future.concat([editor.edit]); editor.edit = history[history.length - 1]; history = history.slice(0, -1) }
    function redo() { if (!future.length) return; history = history.concat([editor.edit]); editor.edit = future[future.length - 1]; future = future.slice(0, -1) }
    function revert() { if (editor.edited) changeMany({ exposure: 0, contrast: 0, highlights: 0, shadows: 0, saturation: 0, warmth: 0, vignette: 0, look: "none", rotate: 0, flip: false, crop: { x: 0, y: 0, w: 1, h: 1 } }) }
    function saveOver() { if (editor.edited) editor.save(current) }
    function saveCopy() {
        const dot = current.lastIndexOf(".");
        let base = current.slice(0, dot), ext = current.slice(dot).toLowerCase();
        if ([".heic", ".heif", ".avif", ".gif", ".svg", ".jxl", ".bmp", ".tif", ".tiff"].indexOf(ext) >= 0) ext = ".jpg";
        let n = 1, out = base + "-edited" + ext;
        while (Os.exists(out)) out = base + "-edited-" + (++n) + ext;
        editor.save(out);
    }

    Editor {
        id: editor
        source: win.current
        onSourceChanged: { win.history = []; win.future = []; win.aspect = "free" }
        onSaved: (path, ok, err) => {
            if (!ok) { toast.show("not saved: " + err, "warn"); return; }
            win.history = []; win.future = [];
            if (path === win.current) { toast.show("saved · the original is kept, Details can bring it back", "done"); details.reload(); return; }
            const list = [...new Set(Os.list(win.folder, win.globs))];
            win.photos = list;
            win.index = Math.max(0, list.indexOf(path));
            win.mode = "view";
            toast.show("saved as " + win.fileName(path), "done");
        }
    }

    Component.onCompleted: {
        if (!(startPath.length && openPath(startPath)))
            if (!openPath(Store.value("photos/folder", "")))
                openPath(Os.home + "/Pictures");
    }
    onClosing: (close) => {
        if (editor.edited && !editor.saving && !unsaved.forced) { close.accepted = false; unsaved.ask(() => { unsaved.forced = true; win.close() }); return; }
        if (!full) {
            Store.setValue("photos/width", width);
            Store.setValue("photos/height", height);
        }
        Store.setValue("photos/panel", showPanel);
    }

    // ── slideshow
    Timer {
        id: slideshow
        interval: Store.number("photos/slideSeconds", 4) * 1000
        repeat: true
        onTriggered: win.go(win.index + 1)
        onRunningChanged: { if (running) { win.mode = "view"; win.visibility = Window.FullScreen } else if (win.full) win.visibility = Window.Windowed }
    }

    // ── keys
    Shortcut { sequences: ["Right", "Space"]; enabled: !win.editing; onActivated: win.go(win.index + 1) }
    Shortcut { sequences: ["Left", "Shift+Space"]; enabled: !win.editing; onActivated: win.go(win.index - 1) }
    Shortcut { sequence: "PgDown"; onActivated: win.go(win.index + 1) }
    Shortcut { sequence: "PgUp"; onActivated: win.go(win.index - 1) }
    Shortcut { sequence: "Home"; enabled: !win.editing; onActivated: win.go(0) }
    Shortcut { sequence: "End"; enabled: !win.editing; onActivated: win.go(win.photos.length - 1) }
    Shortcut { sequence: "E"; onActivated: win.mode = win.editing ? "view" : "edit" }
    Shortcut { sequence: "I"; onActivated: win.showPanel = !win.showPanel }
    Shortcut { sequences: ["F", "F11"]; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    Shortcut { sequence: "F5"; onActivated: slideshow.running = !slideshow.running }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (slideshow.running) slideshow.running = false;
            else if (win.full) win.visibility = Window.Windowed;
            else if (win.editing && !editor.edited) win.mode = "view";
        }
    }
    Shortcut { sequence: "Delete"; enabled: !win.editing; onActivated: confirmDelete.open() }
    Shortcut { sequences: [StandardKey.Save]; enabled: win.editing; onActivated: win.saveOver() }
    Shortcut { sequence: "Ctrl+Shift+S"; enabled: win.editing; onActivated: win.saveCopy() }
    Shortcut { sequences: [StandardKey.Undo]; enabled: win.editing; onActivated: win.undo() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; enabled: win.editing; onActivated: win.redo() }
    Shortcut { sequence: "R"; onActivated: { win.mode = "edit"; win.turn(90) } }
    Shortcut { sequence: "Shift+R"; onActivated: { win.mode = "edit"; win.turn(-90) } }
    Shortcut { sequences: [StandardKey.Copy]; onActivated: { if (editor.copyImage(win.current)) toast.show("picture copied", "done") } }
    Shortcut { sequences: [StandardKey.Open]; onActivated: win.chooseFolder() }
    Shortcut { sequences: [StandardKey.Quit]; onActivated: win.close() }

    ScaleKeys { anchors.fill: parent }

    DropArea {
        anchors.fill: parent
        onDropped: (d) => { if (d.urls.length) win.leave(() => win.openPath(decodeURIComponent(d.urls[0].toString().replace(/^file:\/\//, "")))) }
    }

    Item {
        id: root
        anchors.fill: parent
        anchors.leftMargin: win.full ? 0 : Theme.padX
        anchors.rightMargin: win.full ? 0 : Theme.padX
        anchors.bottomMargin: win.full ? 0 : Theme.padY

        // ── the line on top: where we are, then view / edit and what to do with it
        Item {
            id: bar
            visible: !win.full
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? Theme.controlSm + Theme.px(4) : 0
            Row {
                id: where
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                IconButton { compact: true; icon: "caret-left"; enabled: win.photos.length > 1; tip: "previous (←)"; onClicked: win.go(win.index - 1) }
                IconButton { compact: true; icon: "caret-right"; enabled: win.photos.length > 1; tip: "next (→)"; onClicked: win.go(win.index + 1) }
                Item { width: Theme.s2; height: 1 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, bar.width - tools.width - Theme.px(320))
                    text: win.current.length ? win.fileName(win.current) : "no pictures"
                    elide: Text.ElideMiddle
                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsLarge; font.weight: Theme.wHeavy
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Theme.s2
                    visible: win.photos.length > 0
                    text: win.dirName(win.current) + " · " + (win.index + 1) + " of " + win.photos.length
                    color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.chooseFolder() }
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                Seg {
                    height: Theme.controlSm
                    model: [{ text: "view", icon: "eye" }, { text: "edit", icon: "sliders-horizontal" }]
                    currentIndex: win.editing ? 1 : 0
                    onActivated: (i) => { if (i === 0 && editor.edited) unsaved.ask(() => { win.mode = "view" }); else win.mode = i ? "edit" : "view" }
                }
                IconButton { compact: true; icon: "play"; visible: !win.editing; enabled: win.photos.length > 1; tip: "slideshow (F5)"; onClicked: slideshow.running = true }
                IconButton { id: shareBtn; compact: true; icon: "share-network"; enabled: win.current.length > 0; tip: "share"; onClicked: share.open() }
                IconButton { compact: true; icon: "trash"; enabled: win.current.length > 0 && !win.editing; tip: "to the trash (Del)"; onClicked: confirmDelete.open() }
                IconButton { compact: true; icon: "sidebar-simple"; checked: win.showPanel; tip: "details and tools (I)"; onClicked: win.showPanel = !win.showPanel }
            }
            ShareMenu {
                id: share
                app: win
                y: bar.height + Theme.px(6)
                x: bar.width - width
            }
        }

        // ── the picture, the strip under it
        Item {
            id: stage
            anchors.top: bar.bottom
            anchors.topMargin: win.full ? 0 : Theme.s3
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.right: panel.visible ? panel.left : parent.right
            anchors.rightMargin: panel.visible ? Theme.s4 : 0

            Rectangle {
                id: canvas
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: strip.visible ? strip.top : parent.bottom
                anchors.bottomMargin: strip.visible ? Theme.s3 : 0
                radius: win.full ? 0 : Theme.rounding
                color: win.full ? "black" : Qt.rgba(0, 0, 0, 0.2)
                border.width: win.full ? 0 : 1
                border.color: Theme.hair
                clip: true

                Viewer {
                    anchors.fill: parent
                    visible: !win.editing
                    source: win.current
                    onSwipe: (d) => win.go(win.index + d)
                }
                CropCanvas {
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    visible: win.editing
                    editor: editor
                    app: win
                }
                Column {
                    visible: !win.photos.length
                    anchors.centerIn: parent
                    spacing: Theme.s3
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "images"; weight: "duotone"; size: Theme.px(48); color: Theme.primary }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "no pictures here"; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: win.chooseFolder() }
                }
                Rectangle {
                    visible: editor.saving || (win.editing && editor.loading)
                    anchors.centerIn: parent
                    width: sv.implicitWidth + Theme.s3 * 2; height: Theme.px(32); radius: Theme.rControl
                    color: Theme.panelSolid; border.width: 1; border.color: Theme.border
                    Text { id: sv; anchors.centerIn: parent; text: editor.saving ? "saving…" : "opening…"; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                }
            }
            Strip {
                id: strip
                visible: !win.full && win.photos.length > 1
                app: win
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.px(64)
            }
            Toast { id: toast }
        }

        // ── right: details, or the tools
        Item {
            id: panel
            visible: win.panelShown && win.current.length > 0
            width: Theme.px(330)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            Details { id: details; anchors.fill: parent; visible: !win.editing; app: win; editor: editor }
            EditPanel { anchors.fill: parent; visible: win.editing; app: win; editor: editor }
        }
    }

    // ── asking
    Popup {
        id: unsaved
        property var then: null
        property bool forced: false
        function ask(f) { then = f; open() }
        parent: root
        x: (root.width - width) / 2
        y: root.height / 3
        width: Theme.px(400)
        modal: true
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "edits not saved"; context: win.fileName(win.current) }
            Text { width: parent.width; wrapMode: Text.WordWrap; text: "Save them over the photo (the original is kept aside), as a copy next to it, or let them go?"
                color: Theme.textBody; font.family: Theme.font; font.pixelSize: Theme.fsBody }
            Row {
                anchors.right: parent.right
                spacing: Theme.s2
                Button { text: "discard"; kind: "danger"; onClicked: { unsaved.close(); win.revert(); win.history = []; win.future = []; editor.edit = {}; if (unsaved.then) unsaved.then() } }
                Button { text: "save copy"; kind: "outline"; onClicked: { unsaved.close(); win.saveCopy() } }
                Button { text: "save"; kind: "primary"; onClicked: { unsaved.close(); win.saveOver() } }
            }
        }
    }
    Popup {
        id: confirmDelete
        parent: root
        x: (root.width - width) / 2
        y: root.height / 3
        width: Theme.px(380)
        modal: true
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "trash"; text: "to the trash"; context: win.fileName(win.current) }
            Text { width: parent.width; wrapMode: Text.WordWrap; text: "It can be brought back from the trash in shade files."
                color: Theme.textBody; font.family: Theme.font; font.pixelSize: Theme.fsBody }
            Row {
                anchors.right: parent.right
                spacing: Theme.s2
                Button { text: "keep"; onClicked: confirmDelete.close() }
                Button { id: del; text: "move to trash"; kind: "danger"; onClicked: { confirmDelete.close(); win.remove() } }
            }
        }
        onOpened: del.forceActiveFocus()
    }
}
