import QtQuick
import QtQuick.Window
import Shade
import ShadeDevelop

// shade develop: one photo large, its folder as a strip underneath, the tools on the right, looks
// and ways back on the left. What
// the tools share (which one is out, the brushes, what is picked from the photo) lives here.
// Edits are kept as they are made, apart from the photo, which is never written to; what leaves
// the app is a copy.
Window {
    id: win
    width: Store.number("develop/width", 1500)
    height: Store.number("develop/height", 920)
    minimumWidth: 640
    minimumHeight: 460
    visible: true
    color: Theme.windowTint          // see shade-photos: it stays translucent in full screen too
    Rectangle { anchors.fill: parent; color: "black"; visible: win.full }
    title: (current.length ? fileName(current) + " — " : "") + "Develop"

    readonly property bool full: visibility === Window.FullScreen
    property string folder: ""
    property var photos: []
    property int index: -1
    readonly property string current: index >= 0 && index < photos.length ? photos[index] : ""
    property bool showPanel: Store.flag("develop/panel", true)
    property bool showSide: Store.flag("develop/side", true)
    // both columns where there is room; in a narrow window one at a time, the tools unless asked otherwise
    readonly property bool wide: width >= Theme.px(1180)
    property bool sideInstead: false
    readonly property bool panelShown: showPanel && !full && width >= Theme.px(620) && (wide || !sideInstead)
    readonly property bool sideShown: !full && current.length > 0 && width >= Theme.px(620) && (wide ? showSide : sideInstead)
    property string sideWant: ""            // a part of it to bring into view: presets, history
    function toggleSide() { if (wide) showSide = !showSide; else sideInstead = !sideInstead }
    function togglePanel() { if (!wide && sideInstead) { sideInstead = false; showPanel = true } else showPanel = !showPanel }
    function openSide(part) { if (wide) showSide = true; else sideInstead = true; sideWant = part }
    readonly property alias viewer: viewer
    readonly property alias develop: develop
    readonly property alias zoomed: viewer.zoomed

    // ── the tools
    property string tool: "edit"            // edit, crop, heal, mask, info
    signal pointPicked()
    property string pick: ""                // from the photo: wb, point, maskColour; dragged there: curve, hue, sat, lum
    property var making: null               // a gradient mask about to be drawn: { kind, op }
    property var trying: null               // a preset looked at, not used
    property bool compare: false
    property real split: 0.5
    property bool clip: false
    property bool turning: false
    property bool dust: false
    property real dustLevel: 50
    property var maskOverlay: null          // true, false, or null: while the mask has no edits to show for itself
    readonly property var maskNow: develop.masks.find(m => m.id === develop.mask) || null
    readonly property bool maskShown: tool === "mask" && maskNow !== null && (maskOverlay !== null ? maskOverlay : maskNow.neutral)
    // sizes are radii, as parts of the photo's long edge
    property var brush: ({ size: 0.05, feather: 50, flow: 100, density: 100, erase: false, autoMask: false })
    property var healBrush: ({ mode: "remove", size: 0.02, feather: 50, opacity: 100 })
    function setBrush(k, v) { const b = Object.assign({}, brush); b[k] = v; brush = b }
    function sizeBrush(by) {
        if (tool === "mask") setBrush("size", Math.max(0.002, Math.min(0.3, brush.size * by)));
        else if (tool === "heal") { const b = Object.assign({}, healBrush); b.size = Math.max(0.002, Math.min(0.2, b.size * by)); healBrush = b }
    }
    function setTool(t) { tool = t; pick = ""; making = null; trying = null; turning = false; develop.before = false; if (t !== "edit") { showPanel = true; sideInstead = false } }
    function toggleZoom() { viewer.toggle() }
    function picked(x, y, more) {
        if (pick === "wb") { develop.run("develop.wbPick", { x: x, y: y }); pick = "" }
        else if (pick === "point") { develop.run("pointColor.pick", { x: x, y: y }); pick = ""; pointPicked() }
        else if (pick === "maskColour") { develop.run("mask.sampleColor", { x: x, y: y, add: more }); if (!more) pick = "" }
    }
    // how the photo is shown for all that
    readonly property var look: {
        const l = {};
        if (tool === "crop") { l.crop = true; if (clip) l.overlay = "clip"; return l; }
        if (compare) l.compare = true;
        if (trying) l["try"] = trying;
        if (maskShown) { l.overlay = "mask"; l.mask = develop.mask }
        else if (tool === "heal" && dust) { l.overlay = "spots"; l.amount = Math.round(dustLevel) }
        else if (clip) l.overlay = "clip";
        return l;
    }
    onLookChanged: develop.look = look

    // ── the marks, and which photos they leave in the strip
    property var filter: ({ rating: 0, flag: "any", edited: false })
    readonly property bool filtered: filter.rating > 0 || filter.flag !== "any" || filter.edited
    function marksOf(p) { return Marks.revision >= 0 && p.length ? Marks.of(p) : { rating: 0, flag: 0, edited: false } }
    readonly property var shown: !filtered ? photos : photos.filter(p => {
        const m = marksOf(p);
        return m.rating >= filter.rating && (filter.flag === "any" || (filter.flag === "picked" ? m.flag === 1 : m.flag !== -1)) && (!filter.edited || m.edited);
    })
    function rate(n) { Marks.set(current, "rating", n) }
    function flag(f) { Marks.set(current, "flag", marksOf(current).flag === f ? 0 : f) }
    property var thumbRev: ({})             // a photo's small picture is made again when its edits were
    property string leaving: ""
    onCurrentChanged: {
        const left = leaving;
        leaving = current;
        pick = ""; making = null; trying = null; maskOverlay = null;
        if (left.length) { stale.photos.push(left); stale.restart() }
    }
    Timer {
        id: stale
        interval: 900                       // the engine has kept its edits by then
        property var photos: []
        onTriggered: {
            const rev = Object.assign({}, win.thumbRev);
            for (const p of photos) { if (win.touchedPhotos[p]) rev[p] = (rev[p] || 0) + 1; Marks.editsChanged(p) }
            photos = [];
            win.thumbRev = rev;
        }
    }
    property var touchedPhotos: ({})

    // ── saving copies
    property var exporting: Object.assign({ format: "jpeg", quality: 92, longEdge: 0, sharpen: "none", colorSpace: "srgb", metadata: "all", removeLocation: false, folder: "" }, savedExport())
    function savedExport() { try { return JSON.parse(Store.value("develop/export", "{}")) } catch (e) { return {} } }
    onExportingChanged: Store.setValue("develop/export", JSON.stringify(exporting))
    readonly property var exts: ["dng", "arw", "cr2", "cr3", "nef", "nrw", "raf", "rw2", "orf", "pef", "srw", "erf", "mrw", "crw", "rwl", "sr2",
                                 "jpg", "jpeg", "png", "tif", "tiff", "webp", "avif", "heic", "heif", "jxl"]
    readonly property var globs: exts.concat(exts.map(e => e.toUpperCase())).map(e => "*." + e)

    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function dirName(p) { const d = p.slice(0, p.lastIndexOf("/")); return d.slice(d.lastIndexOf("/") + 1) }

    // a photo: its folder, at it. A folder: from the start.
    function openPath(path) {
        if (!path || !Os.exists(path)) return false;
        const isDir = Os.isDir(path);
        const dir = isDir ? path : path.slice(0, path.lastIndexOf("/"));
        const all = [...new Set(Os.list(dir, globs))];
        if (!all.length) { toast.show("no photos in " + fileName(dir), "warn"); return false; }
        const at = isDir ? 0 : all.indexOf(path);
        if (at < 0) { toast.show("can't open " + fileName(path) + ": not a supported photo", "warn"); return false; }
        folder = dir;
        photos = all;
        index = at;
        Store.setValue("develop/folder", dir);
        return true;
    }
    // the folder read again, still at this photo
    function reread() {
        const list = [...new Set(Os.list(folder, globs))], at = list.indexOf(current);
        if (!list.length) return;
        photos = list;
        index = at >= 0 ? at : Math.min(index, list.length - 1);
    }
    function show(path) { const i = photos.indexOf(path); if (i >= 0) index = i }
    // to the next one the strip shows, from wherever we are
    function go(d) {
        if (!shown.length) return;
        const at = shown.indexOf(current);
        if (at >= 0) { show(shown[(at + d + shown.length) % shown.length]); return; }
        const after = shown.findIndex(p => photos.indexOf(p) > index);
        show(shown[d > 0 ? Math.max(0, after) : (after < 0 ? shown.length : after || shown.length) - 1]);
    }
    function ask(args, then) {
        Os.run(["shade-files", "--choose"].concat(args), function (code, out) {
            if (code === -1) { toast.show("shade-files is needed to choose files", "warn"); return; }
            let r = {};
            try { r = JSON.parse(out); } catch (e) { return; }
            if (r.paths && r.paths.length) then(r.paths);
        }, "", 0);
    }
    function chooseFolder() {
        ask(["open", "--title", "open photo", "--accept", "open", "--filters", JSON.stringify([{ name: "Photos", globs: globs }]), folder.length ? folder : Os.home + "/Pictures"], (p) => win.openPath(p[0]));
    }
    function chooseExportFolder() {
        ask(["folder", "--title", "export folder", "--accept", "select", exporting.folder.length ? exporting.folder : folder], (p) => { win.exporting = Object.assign({}, win.exporting, { folder: p[0] }); exportCard.open() });
    }
    function importPresets() {
        ask(["open", "--multiple", "--title", "import presets", "--accept", "import", "--filters", JSON.stringify([{ name: "Presets", globs: ["*.xmp", "*.lcpreset", "*.XMP"] }]), Os.home], (p) => develop.run("preset.import", { paths: p }));
    }
    function copyEdits() { if (!develop.edited) return; develop.copySettings(); toast.show("edits copied", "done") }
    function pasteEdits() { if (!develop.copied) return; develop.pasteSettings(); toast.show("edits pasted", "done") }
    // each as name-developed in its folder or the chosen one, never over a file
    function saveCopies(list) {
        if (!list.length || !list[0].length || develop.saving) return;
        const o = exporting, ext = ({ jpeg: "jpg", tiff: "tif" })[o.format] || o.format, taken = {};
        const to = list.map(p => {
            const name = fileName(p), base = (o.folder.length ? o.folder : p.slice(0, p.lastIndexOf("/"))) + "/" + name.slice(0, name.lastIndexOf("."));
            let n = 1, out = base + "-developed." + ext;
            while (taken[out] || Os.exists(out)) out = base + "-developed-" + (++n) + "." + ext;
            taken[out] = true;
            return out;
        });
        const p = Object.assign({}, o);
        delete p.folder;
        if (!(p.longEdge > 0)) delete p.longEdge;
        develop.save(list, to, p);
    }

    Develop {
        id: develop
        source: win.current
        trackSize: Qt.size(Theme.px(88), Theme.px(11))        // (smaller than it is drawn: quicker, and still clear)
        // read once here for all the sliders: each reading of a map copies it
        readonly property var now: values
        readonly property var specs: {
            const all = Object.assign({}, lists.controls);
            for (const k in rest) { const s = all[k]; if (s) all[k] = [s[0], s[1], rest[k], s[3], s[4]] }
            return all;
        }
        readonly property var touched: {
            const t = {};
            for (const k in now) { const s = specs[k]; if (s && k.slice(0, 3) !== "wb." && Math.abs(now[k] - s[2]) > 1e-6) t[k.slice(0, k.indexOf("."))] = true }
            return t;
        }
        onFailed: (m) => toast.show(m, "warn")
        onStateChanged: if (canUndo || canRedo) win.touchedPhotos[source] = true
        readonly property int maskAt: mask
        onMaskAtChanged: win.maskOverlay = null
        onSavedOne: (path, ok, err) => { if (!ok) toast.show("Could not export " + win.fileName(path) + ": " + err, "warn"); else win.lastSaved = path }
        onSavingDone: (ok, bad) => {
            win.reread();
            if (ok) toast.show((ok === 1 ? "exported " + win.fileName(win.lastSaved) : ok + " photos exported") + (bad ? ", " + bad + " failed" : ""), bad ? "warn" : "done");
        }
    }
    property string lastSaved: ""
    Connections { target: Marks; function onFailed(m) { toast.show(m, "warn") } }

    Component.onCompleted: {
        develop.look = look;
        if (!(startPath.length && openPath(startPath)))
            openPath(Store.value("develop/folder", ""));
    }
    onClosing: {
        if (!full) { Store.setValue("develop/width", width); Store.setValue("develop/height", height); }
        Store.setValue("develop/panel", showPanel);
        Store.setValue("develop/side", showSide);
    }

    // ── keys
    Shortcut { sequences: Keymap.next; onActivated: win.go(1) }
    Shortcut { sequences: Keymap.previous; onActivated: win.go(-1) }
    Shortcut { sequences: Keymap.first; enabled: win.shown.length > 0; onActivated: win.show(win.shown[0]) }
    Shortcut { sequences: Keymap.last; enabled: win.shown.length > 0; onActivated: win.show(win.shown[win.shown.length - 1]) }
    Shortcut { sequences: Keymap.reload; enabled: win.photos.length > 0; onActivated: win.reread() }
    Shortcut { sequences: Keymap.details; onActivated: win.togglePanel() }
    Shortcut { sequences: Keymap.sidebar; onActivated: win.toggleSide() }
    Shortcut { sequences: Keymap.fullScreen; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    Shortcut {
        sequences: Keymap.back
        onActivated: {
            if (win.pick.length) win.pick = "";
            else if (win.making) win.making = null;
            else if (win.full) win.visibility = Window.Windowed;
            else if (develop.before || win.compare) { develop.before = false; win.compare = false }
            else win.setTool("edit");
        }
    }
    Shortcut { sequence: "Return"; enabled: win.tool === "crop"; onActivated: win.setTool("edit") }
    Shortcut { sequences: ["B", "\\"]; onActivated: develop.before = !develop.before }
    Shortcut { sequence: "Y"; onActivated: win.compare = !win.compare }
    Shortcut { sequence: "J"; onActivated: win.clip = !win.clip }
    Shortcut { sequence: "O"; enabled: win.tool === "mask"; onActivated: win.maskOverlay = !win.maskShown }
    Shortcut { sequences: Keymap.editPicture; onActivated: win.setTool("edit") }
    Shortcut { sequence: "R"; onActivated: win.setTool(win.tool === "crop" ? "edit" : "crop") }
    Shortcut { sequence: "Q"; onActivated: win.setTool("heal") }
    Shortcut { sequence: "K"; onActivated: win.setTool("mask") }
    Shortcut { sequence: "S"; onActivated: win.openSide("presets") }
    Shortcut { sequence: "H"; onActivated: win.openSide("history") }
    Shortcut { sequence: "N"; onActivated: win.setTool("info") }
    Shortcut { sequence: "W"; onActivated: { win.setTool("edit"); win.pick = "wb" } }
    Shortcut { sequence: "V"; onActivated: develop.run("develop.treatment", { bw: develop.options.bw !== true }) }
    Shortcut { sequence: "X"; enabled: win.tool === "crop"; onActivated: develop.run("crop.rotateAspect") }
    Shortcut { sequence: "P"; onActivated: win.flag(1) }
    Shortcut { sequence: "U"; onActivated: win.flag(-1) }
    Instantiator { model: 6; delegate: Shortcut { required property int index; sequence: String(index); onActivated: win.rate(index) } }
    Shortcut { sequence: "["; onActivated: win.sizeBrush(1 / 1.15) }
    Shortcut { sequence: "]"; onActivated: win.sizeBrush(1.15) }
    Shortcut { sequences: Keymap.turnLeft; onActivated: develop.run("photo.rotateLeft") }
    Shortcut { sequences: Keymap.turnRight; onActivated: develop.run("photo.rotateRight") }
    Shortcut { sequence: "Ctrl+U"; onActivated: develop.run("develop.auto") }
    Shortcut {
        sequences: [...Keymap.remove, "Backspace"]
        enabled: (win.tool === "mask" && develop.mask >= 0) || (win.tool === "heal" && develop.spot >= 0)
        onActivated: if (win.tool === "mask") develop.run("mask.delete", { id: develop.mask }); else develop.run("spot.delete", { index: develop.spot })
    }
    Shortcut { sequences: Keymap.undo; enabled: develop.canUndo; onActivated: develop.undo() }
    Shortcut { sequences: Keymap.redo; enabled: develop.canRedo; onActivated: develop.redo() }
    Shortcut { sequences: Keymap.copy; onActivated: win.copyEdits() }
    Shortcut { sequences: Keymap.paste; onActivated: win.pasteEdits() }
    Shortcut { sequences: Keymap.exportAs; enabled: win.current.length > 0; onActivated: exportCard.open() }
    Shortcut { sequences: Keymap.saveCopy; onActivated: win.saveCopies([win.current]) }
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

        // ── the line on top: where we are, and what to do with it
        Item {
            id: bar
            visible: !win.full
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? Theme.controlSm + Theme.px(4) : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                IconButton { compact: true; icon: "sidebar-simple"; visible: win.current.length > 0; checked: win.sideShown; tip: "presets & history (Ctrl+B)"; onClicked: win.toggleSide() }
                Item { width: Theme.s1; height: 1 }
                IconButton { compact: true; icon: "caret-left"; enabled: win.photos.length > 1; tip: "previous (←)"; onClicked: win.go(-1) }
                IconButton { compact: true; icon: "caret-right"; enabled: win.photos.length > 1; tip: "next (→)"; onClicked: win.go(1) }
                Item { width: Theme.s2; height: 1 }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(Theme.px(80), bar.width - tools.width - Theme.px(300)))
                    text: win.current.length ? win.fileName(win.current) : "No photos"
                    elide: Text.ElideMiddle
                    font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong
                }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Theme.s2
                    visible: win.photos.length > 0
                    text: win.dirName(win.current) + " · " + (win.filtered ? (win.shown.indexOf(win.current) + 1 || "–") + " of " + win.shown.length + " shown" : (win.index + 1) + " of " + win.photos.length)
                    color: Theme.textFaint; font.pixelSize: Theme.fsSmall
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.chooseFolder() }
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                readonly property bool roomy: bar.width > Theme.px(1050)
                Marking { visible: tools.roomy && win.current.length > 0; app: win }
                Item { visible: tools.roomy; width: Theme.s2; height: 1 }
                IconButton { compact: true; icon: "arrow-u-up-left"; enabled: develop.canUndo; tip: "undo (Ctrl+Z)"; onClicked: develop.undo() }
                IconButton { compact: true; icon: "arrow-u-up-right"; enabled: develop.canRedo; tip: "redo (Ctrl+Shift+Z)"; onClicked: develop.redo() }
                Item { width: Theme.s1; height: 1 }
                IconButton { compact: true; icon: "eye"; checked: develop.before; enabled: develop.edited; tip: "before (B)"; onClicked: develop.before = !develop.before }
                IconButton { compact: true; icon: "square-half"; checked: win.compare; enabled: develop.edited || win.compare; tip: "compare (Y)"; onClicked: win.compare = !win.compare }
                IconButton {
                    id: funnel
                    compact: true; icon: "funnel"; checked: win.filtered; enabled: win.photos.length > 1; tip: "filter"
                    onClicked: filterCard.open()
                    FilterPopup { id: filterCard; app: win; y: funnel.height + Theme.px(6); x: funnel.width - width }
                }
                IconButton { compact: true; icon: "sidebar-simple"; rotation: 180; checked: win.panelShown; tip: "tools (Ctrl+I)"; onClicked: win.togglePanel() }
                Item { width: Theme.s1; height: 1 }
                Button {
                    id: saveBtn
                    compact: true; kind: "primary"; icon: "export"
                    text: develop.saving ? "exporting " + (develop.saved + 1) + " of " + develop.toSave : "export"
                    enabled: win.current.length > 0 && develop.error.length === 0 && !develop.loading
                    tip: develop.saving ? "stop after this photo" : "export (Ctrl+E)"
                    onClicked: { if (develop.saving) develop.stopSaving(); else exportCard.open() }
                    ExportPopup { id: exportCard; app: win; develop: develop; y: saveBtn.height + Theme.px(6); x: saveBtn.width - width }
                }
            }
        }

        Loader {
            id: side
            active: win.sideShown
            visible: active
            width: Theme.px(268)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            sourceComponent: Side { app: win; develop: win.develop }
        }

        // ── the photo, the strip under it
        Item {
            id: stage
            anchors.top: bar.bottom
            anchors.topMargin: win.full ? 0 : Theme.s3
            anchors.left: side.active ? side.right : parent.left
            anchors.leftMargin: side.active ? Theme.s4 : 0
            anchors.bottom: parent.bottom
            anchors.right: panel.visible ? panel.left : rail.visible ? rail.left : parent.right
            anchors.rightMargin: panel.visible ? Theme.s4 : rail.visible ? Theme.s2 : 0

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

                Viewer { id: viewer; anchors.fill: parent; visible: win.current.length > 0; app: win; develop: develop }
                Column {
                    visible: !win.photos.length
                    anchors.centerIn: parent
                    spacing: Theme.s3
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "images"; weight: "duotone"; size: Theme.px(48); color: Theme.primary }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "Drop a photo here, or open one"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: win.chooseFolder() }
                }
                Frost {
                    source: viewer
                    visible: develop.loading && late.done
                    anchors.centerIn: parent
                    width: sv.implicitWidth + Theme.s3 * 2; height: Theme.px(32); radius: Theme.rControl
                    Txt { id: sv; anchors.centerIn: parent; text: "Opening…"; font.weight: Theme.wStrong }
                    // only when it takes a moment: a picture that opens at once shouldn't flash a notice
                    Timer { id: late; property bool done: false; interval: 250; onTriggered: done = true }
                    Connections { target: develop; function onLoadingChanged() { late.done = false; if (develop.loading) late.restart(); else late.stop() } }
                }
            }
            Strip {
                id: strip
                visible: !win.full && win.photos.length > 1
                app: win
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.px(68)
            }
            Toast { id: toast }
        }

        Panel {
            id: panel
            visible: win.panelShown && win.current.length > 0
            width: Theme.px(340)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.right: rail.left
            anchors.rightMargin: Theme.s2
            anchors.bottom: parent.bottom
            app: win
            develop: develop
        }
        Rail {
            id: rail
            visible: !win.full && win.current.length > 0
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            app: win
        }
    }
}
