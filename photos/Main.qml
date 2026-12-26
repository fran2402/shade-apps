import QtQuick
import QtQuick.Window
import Shade
import ShadePhotos

// shade photos: one picture large, its folder as a strip underneath, and on the right what the
// camera recorded. Editing is shade-develop's: E opens the picture there.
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
    title: (current.length ? fileName(current) + " — " : "") + "Photos"

    readonly property bool full: visibility === Window.FullScreen
    property string folder: ""
    property var photos: []
    property int index: -1
    readonly property string current: index >= 0 && index < photos.length ? photos[index] : ""
    property bool showPanel: Store.flag("photos/panel", true)
    readonly property bool panelShown: showPanel && !slideshow.running && !full && width >= Theme.px(900)
    readonly property var globs: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.gif", "*.bmp", "*.tif", "*.tiff", "*.avif",
                                  "*.heic", "*.heif", "*.jxl", "*.svg", "*.JPG", "*.JPEG", "*.PNG", "*.HEIC", "*.WEBP"]

    function notify(m, k) { toast.show(m, k) }
    function printOut() { if (!Os.print(current, fileName(current))) toast.show("Could not open the print dialog", "warn") }
    function copyPicture(p) { return Pictures.copy(p) }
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
        index = i;
    }
    // the folder read again, still at this picture
    function reread() {
        const list = [...new Set(Os.list(folder, globs))], at = list.indexOf(current);
        if (!list.length || (list.length === photos.length && list.every((p, i) => p === photos[i]))) return;
        index = at >= 0 ? at : Math.min(index, list.length - 1);
        photos = list;
    }
    // copies saved in shade-develop (or anything else new here) show when we're looked at again
    onActiveChanged: if (active && photos.length) reread()
    // what shade-photos shows and shade-develop can't open: drawings, animations, bitmaps
    readonly property bool editable: current.length > 0 && !/\.(gif|bmp|svg)$/i.test(current)
    function edit() {
        if (!current.length) return;
        if (!editable) { toast.show("Develop does not support this format", "warn"); return; }
        slideshow.running = false;
        if (full) visibility = Window.Windowed;             // or it would open behind us
        if (!Os.detach(["shade-develop", current])) toast.show("needs shade-develop to edit", "warn");
    }
    function chooseFolder() {
        Os.run(["shade-files", "--choose", "open", "--title", "open pictures", "--accept", "open",
                "--filters", JSON.stringify([{ name: "Pictures", globs: globs }]), folder.length ? folder : Os.home + "/Pictures"],
               function (code, out) {
                   if (code === -1) { toast.show("needs shade-files to pick; or start with a path", "warn"); return; }
                   let r = {};
                   try { r = JSON.parse(out); } catch (e) { return; }
                   if (r.paths && r.paths.length) win.openPath(r.paths[0]);
               }, "", 0);
    }
    function remove() {
        const p = current;
        if (!p.length) return;
        if (!Os.trash(p)) { toast.show("Could not move it to the trash", "warn"); return; }
        const list = photos.slice();
        list.splice(index, 1);
        const i = Math.min(index, list.length - 1);
        photos = list;
        index = i;
        toast.show(fileName(p) + " moved to the trash", "done");
    }

    Component.onCompleted: {
        if (!(startPath.length && openPath(startPath)))
            if (!openPath(Store.value("photos/folder", "")))
                openPath(Os.home + "/Pictures");
    }
    onClosing: (close) => {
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
        onRunningChanged: { if (running) win.visibility = Window.FullScreen; else if (win.full) win.visibility = Window.Windowed }
    }

    // ── keys
    // (a focused slider keeps its arrows: Slide)
    Shortcut { sequences: Keymap.next; onActivated: win.go(win.index + 1) }
    Shortcut { sequences: Keymap.previous; onActivated: win.go(win.index - 1) }
    Shortcut { sequences: Keymap.first; onActivated: win.go(0) }
    Shortcut { sequences: Keymap.last; onActivated: win.go(win.photos.length - 1) }
    Shortcut { sequences: Keymap.editPicture; onActivated: win.edit() }
    Shortcut { sequences: Keymap.details; onActivated: win.showPanel = !win.showPanel }
    Shortcut { sequences: Keymap.fullScreen; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    Shortcut { sequences: Keymap.reload; enabled: win.photos.length > 0; onActivated: win.reread() }
    Shortcut { sequence: "S"; enabled: win.photos.length > 1; onActivated: slideshow.running = !slideshow.running }
    Shortcut {
        sequences: Keymap.back
        onActivated: {
            if (slideshow.running) slideshow.running = false;
            else if (win.full) win.visibility = Window.Windowed;
        }
    }
    Shortcut { sequences: Keymap.remove; onActivated: confirmDelete.open() }
    Shortcut { sequences: Keymap.copy; onActivated: { if (Pictures.copy(win.current)) toast.show("picture copied", "done") } }
    Shortcut { sequences: Keymap.printOut; enabled: win.current.length > 0; onActivated: win.printOut() }
    Shortcut { sequences: Keymap.open; onActivated: win.chooseFolder() }

    AppKeys { anchors.fill: parent }

    DropArea {
        anchors.fill: parent
        onDropped: (d) => { if (d.urls.length) win.openPath(decodeURIComponent(d.urls[0].toString().replace(/^file:\/\//, ""))) }
    }

    Item {
        id: root
        anchors.fill: parent
        anchors.leftMargin: win.full ? 0 : Theme.padX
        anchors.rightMargin: win.full ? 0 : Theme.padX
        anchors.bottomMargin: win.full ? 0 : Theme.padY

        // ── the line on top: where we are, then what to do with it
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
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, bar.width - tools.width - Theme.px(320))
                    text: win.current.length ? win.fileName(win.current) : "no pictures"
                    elide: Text.ElideMiddle
                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong
                }
                Txt {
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
                Button { compact: true; icon: "sliders-horizontal"; text: "edit"; enabled: win.editable; tip: "in Develop (E)"; onClicked: win.edit() }
                IconButton { compact: true; icon: "play"; enabled: win.photos.length > 1; tip: "slideshow (S)"; onClicked: slideshow.running = true }
                IconButton { id: shareBtn; compact: true; icon: "share-network"; enabled: win.current.length > 0; tip: "share"; onClicked: share.open() }
                IconButton { compact: true; icon: "printer"; enabled: win.current.length > 0; tip: "print (Ctrl+P)"; onClicked: win.printOut() }
                IconButton { compact: true; icon: "trash"; enabled: win.current.length > 0; tip: "to the trash (Del)"; onClicked: confirmDelete.open() }
                IconButton { compact: true; icon: "sidebar-simple"; checked: win.showPanel; tip: "details (Ctrl+I)"; onClicked: win.showPanel = !win.showPanel }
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
                    id: viewer
                    anchors.fill: parent
                    source: win.current
                    onSwipe: (d) => win.go(win.index + d)
                }
                Column {
                    visible: !win.photos.length
                    anchors.centerIn: parent
                    spacing: Theme.s3
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "images"; weight: "duotone"; size: Theme.px(48); color: Theme.primary }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "no pictures here"; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: win.chooseFolder() }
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

        // ── right: details
        Item {
            id: panel
            visible: win.panelShown && win.current.length > 0
            width: Theme.px(330)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            Details { id: details; anchors.fill: parent; app: win }
        }
    }

    // ── asking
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
            Txt { width: parent.width; wrapMode: Text.WordWrap; text: "It can be brought back from the trash in Files."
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
