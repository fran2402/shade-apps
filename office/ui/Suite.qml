import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade

// The window every office app is: the tools down the left edge, what the chosen one offers beside
// them, the document in the middle, what is in it at the right. Files, finding, undoing, closing and
// what goes wrong are the same in all of them and live here; the app brings its tools, its document
// and its keys. `office` (C++) is the document's engine.
Window {
    id: win
    // ── what the app is
    required property string app            // write: how its settings are named
    required property string appName        // shade write
    required property string noun           // document
    required property string suffix         // docx
    property var openGlobs: []             // the files it opens
    property var exports: []               // [{ text, ext, run(path, then) }]
    property string notesKey: "comments"    // what the engine calls the words about a file
    property bool canLock: false            // files can have a password
    property var starts: []                // [{ text, icon, arg }]: what a new one can be
    property var tools: []                 // [{ key, icon, tip, page: Component }]
    property string tool: tools.length ? tools[0].key : ""
    property Component side                // the panel at the right
    property real sideW: Theme.px(232)
    property var finder: null              // { find(text, options, then(count)), step(by), replace(text, with, all, options, then(count)) }
    default property alias canvas: stage.data
    property Item typing                   // has the keys when nothing else wants them
    property bool bare: false              // nothing but the canvas: a show
    property bool unfinished: false        // something is being typed that isn't in the document yet
    property var settle: (then) => then()  // puts it there, then goes on
    property var leaveTool: () => false       // Esc, before the window's own: true when it was for something
    readonly property alias stage: stage
    readonly property alias viewUnder: stage

    readonly property var doc: office.state.doc || ({ title: "", path: null, dirty: false })
    readonly property string path: doc.path || ""
    readonly property bool untouched: !path.length && !doc.dirty && !doc.canUndo && !opened

    width: Store.number(app + "/width", 1460)
    height: Store.number(app + "/height", 920)
    minimumWidth: 480
    minimumHeight: 360
    visible: true
    color: Theme.windowTint
    title: (doc.dirty ? "• " : "") + (doc.title || Theme.cap("untitled")) + " — " + appName

    // ── the panels: both where there is room, else over the canvas, one at a time
    readonly property bool roomLeft: width >= Theme.px(820)
    readonly property bool roomRight: width >= Theme.px(1100)
    property bool wantLeft: Store.flag(app + "/left", true)
    property bool wantRight: Store.flag(app + "/right", true)
    property string over: ""               // left, right: open over the canvas for want of room
    readonly property bool leftShown: !bare && (roomLeft ? wantLeft : over === "left")
    readonly property bool rightShown: !bare && side !== null && (roomRight ? wantRight : over === "right")
    onRoomLeftChanged: over = ""
    onRoomRightChanged: over = ""
    function toggleLeft() { if (roomLeft) wantLeft = !wantLeft; else over = over === "left" ? "" : "left" }
    function toggleRight() { if (roomRight) wantRight = !wantRight; else over = over === "right" ? "" : "right" }
    function togglePanels() {
        const any = leftShown || rightShown;
        over = "";
        if (roomLeft) wantLeft = !any; else if (!any) over = "left";
        if (roomRight) wantRight = !any;
    }
    function openTool(key) {
        const same = tool === key && leftShown;
        tool = key;
        if (same) toggleLeft();
        else if (!leftShown) toggleLeft();
    }
    // a command that needs a tool's page: it is there afterwards, whatever was
    function showTool(key) { tool = key; if (!leftShown) toggleLeft() }
    // from the keyboard: the panel gets the keys; when it has them already, it goes
    function aimTool(key) {
        if (tool === key && leftShown && inPanel()) { toggleLeft(); back(true); return }
        showTool(key);
        Qt.callLater(() => { if (!panel.item || inPanel()) return; const n = panel.item.nextItemInFocusChain(true); if (n) n.forceActiveFocus(Qt.TabFocusReason) });
    }
    function inPanel() { for (let i = activeFocusItem; i; i = i.parent) if (i === panel) return true; return false }
    property var offer: null                // opens the menu for what is chosen, without a mouse
    // out of the panels' fields, back to the document
    function back(all) { if (typing && (all || !activeFocusItem || !activeFocusItem.keyTarget)) typing.forceActiveFocus() }

    // ── what is asked of the document; what goes wrong is said, what must be agreed to is asked
    function say(m, kind) { toast.show(m, kind) }
    function run(id, params, then) {
        office.run(id, params || {}, (v, e) => {
            if (!e.length) { if (then) then(v); return }
            if (e.indexOf("confirm:") === 0) {
                card.ask("Continue?", e.slice(8).trim(), [{ text: "continue", kind: "primary", run: () => win.run(id, Object.assign({}, params, { overwrite: true }), then) }]);
            } else say(win.plain(e), "warn");
        });
    }
    // a slider's value while it is dragged: the newest one as soon as the one before it is done, and all
    // of them one step to undo. last: it was let go of
    property var sliding: ({ on: false, busy: false, next: null })
    function live(id, params, last) {
        const s = sliding;
        s.next = [id, params || {}, last];
        if (s.busy) return;
        const [i, p, l] = s.next;
        s.next = null;
        s.busy = true;
        const again = s.on;
        s.on = !l;
        office.ask("run", { id: i, params: p, again: again }, (v, e) => {
            s.busy = false;
            if (e.length) { s.on = false; s.next = null; win.say(win.plain(e), "warn") }
            else if (s.next) win.live(s.next[0], s.next[1], s.next[2]);
        });
    }
    function plain(e) { const t = String(e).trim().replace(/^([a-z]+\.[A-Za-z]+|Bad parameters): /, ""); return t.charAt(0).toLowerCase() === t.charAt(0) ? Theme.cap(t) : t }

    // ── files
    property bool opened: false
    property var recent: Store.list(app + "/recent")
    property var words: Store.list("office/words")      // what spelling should let be, in all three apps
    function learn(w) { if (words.indexOf(w) < 0) { words = words.concat([w]); Store.setValue("office/words", words) } }
    property var lost: []                  // copies kept of documents that weren't saved
    property bool leaving: false
    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function folderOf(p) { return p.slice(0, p.lastIndexOf("/")) }
    function short(p) { return p.indexOf(Os.home) === 0 ? "~" + p.slice(Os.home.length) : p }
    function remember(p) { recent = Store.pushRecent(app + "/recent", p, 12) }
    function openPath(p, secret) {
        if (!p.length) return;
        if (!Os.exists(p)) { say(fileName(p) + " no longer exists", "warn"); return }
        if (!untouched) { office.openAnother(p); return }
        opening = fileName(p);
        office.ask("open", secret ? { path: p, password: secret } : { path: p }, (v, e) => {
            opening = "";
            if (/password/i.test(e) && !/can't open/.test(e)) { card.ask("Password needed", secret ? "Wrong password for " + fileName(p) + "." : fileName(p) + " is password protected.", [{ text: "open", kind: "primary", run: (w) => openPath(p, w) }], true); return }
            if (e.length) { say(fileName(p) + " could not be opened: " + e, "warn"); return }
            opened = true;
            remember(p);
            if (tool === "file") tool = tools[0].key;
            back();
            if (secret && !canLock) say("Saving this file here will remove its password", "warn");
        });
    }
    property string opening: ""
    function choose(mode, args, then) {
        Os.run(["shade-files", "--choose", mode].concat(args), function (code, out) {
            if (code === -1) { say("Install shade-files to choose files, or open one from the command line", "warn"); return }
            let r = {};
            try { r = JSON.parse(out) } catch (e) { return }
            if (r.paths && r.paths.length) then(r.paths[0]);
        }, "", 0);
    }
    readonly property string here: path.length ? folderOf(path) : Store.value(app + "/folder", Os.home + "/Documents")
    function chooseOpen() {
        choose("open", ["--title", "open a " + noun, "--accept", "open", "--filters", JSON.stringify([{ name: Theme.cap(noun) + "s", globs: openGlobs }]), here],
               (p) => { Store.setValue(app + "/folder", folderOf(p)); openPath(p) });
    }
    function baseName() { const n = path.length ? fileName(path) : (doc.title || "Untitled"); return n.replace(/\.[A-Za-z0-9]{2,5}$/, "").replace(/\//g, "-") }
    function save(then) { settle(() => keep(then)) }
    function keep(then) {
        if (!path.length) { saveCopy(then, true); return }
        office.ask("save", {}, (v, e) => {
            if (!e.length) { saved(path, then); return }
            if (e === "changed-on-disk")
                card.ask("File changed on disk", fileName(path) + " was changed by another program after you opened it. Overwriting it loses those changes.",
                         [{ text: "overwrite", kind: "danger", run: () => office.ask("save", { force: true }, (v, e) => e.length ? say("not saved: " + e, "warn") : saved(path, then)) }, { text: "save a copy", kind: "primary", run: () => saveCopy(then) }]);
            else if (/import only|cannot save this file type/.test(e)) card.ask("Save as ." + suffix + "?", "A ." + path.split(".").pop() + " file can be opened here but not saved. The original file stays unchanged.", [{ text: "save as ." + suffix, kind: "primary", run: () => saveCopy(then) }]);
            else say("not saved: " + e, "warn");
        });
    }
    function saved(p, then) { remember(p); if (then) then(); else say("saved as " + fileName(p), "done") }
    // under another name: the document goes on as that one
    function saveCopy(then, first) { settle(() => keepCopy(then, first)) }
    function keepCopy(then, first) {
        choose("save", ["--title", first ? "save the " + noun : "save as", "--accept", "save", "--name", baseName() + "." + suffix, "--filters", JSON.stringify([{ name: Theme.cap(noun) + "s", globs: openGlobs }]), here], (p) => {
            if (!/\.[A-Za-z0-9]{2,5}$/.test(fileName(p))) p += "." + suffix;
            Store.setValue(app + "/folder", folderOf(p));
            office.ask("save", { path: p }, (v, e) => e.length ? say("not saved: " + e, "warn") : saved(p, then));
        });
    }
    function exportTo(x) { settle(() => exportNow(x)) }
    function exportNow(x) {
        choose("save", ["--title", "export as " + x.text, "--accept", "export", "--name", baseName() + "." + x.ext, "--filters", JSON.stringify([{ name: x.text, globs: ["*." + x.ext] }]), here], (p) => {
            if (fileName(p).toLowerCase().slice(-x.ext.length - 1) !== "." + x.ext) p += "." + x.ext;
            x.run(p, () => say("exported as " + fileName(p), "done"));
        });
    }
    function printOut() { settle(printNow) }
    function printNow() {
        const pdf = exports.find(x => x.ext === "pdf"), p = Os.cacheDir("shade-print") + "/" + Date.now() + ".pdf", name = baseName();
        if (pdf) pdf.run(p, () => Os.print(p, name, true));
    }
    function start(arg) {
        if (!untouched) { office.openAnother(); return }
        office.ask("new", arg || {}, (v, e) => { if (e.length) say(plain(e), "warn"); else back() });
    }
    function lookForLost() { office.ask("recovered", {}, (v, e) => { if (!e.length) { lost = v || []; if (lost.length && untouched) { tool = "file"; if (!leftShown) toggleLeft() } } }) }
    function recover(l) {
        if (!untouched) { say("Save or close this " + noun + " first", "warn"); return }
        office.ask("recover", { id: l.id }, (v, e) => { if (e.length) say(plain(e), "warn"); else { opened = true; lookForLost() } });
    }

    onClosing: (e) => {
        if (unfinished && !leaving) { e.accepted = false; settle(() => close()); return }
        if (doc.dirty && !leaving) {
            e.accepted = false;
            card.ask("Save changes to “" + (doc.title || "Untitled") + "”?", "Unsaved changes will be lost.",
                     [{ text: "don't save", kind: "danger", run: () => leave(true) }, { text: "save", kind: "primary", run: () => save(() => leave(false)) }]);
            return;
        }
        if (visibility === Window.Windowed) { Store.setValue(app + "/width", width); Store.setValue(app + "/height", height) }
        Store.setValue(app + "/left", wantLeft);
        Store.setValue(app + "/right", wantRight);
    }
    function leave(forget) {
        leaving = true;
        if (forget) office.ask("forget", {}, () => win.close()); else win.close();
    }
    Component.onCompleted: { if (startPath.length) openPath(startPath); lookForLost(); back() }
    Connections { target: office; function onFailed(m, what) { win.say(win.plain(m), "warn") } }

    // ── finding
    function openFind() {
        tool = "find";
        if (!leftShown) toggleLeft();
        Qt.callLater(() => { if (panel.item && panel.item.start) panel.item.start() });
    }

    Shortcut { sequences: Keymap.create; onActivated: win.untouched ? win.showTool("file") : office.openAnother() }
    Shortcut { sequences: Keymap.open; onActivated: win.chooseOpen() }
    Shortcut { sequences: Keymap.save; onActivated: win.save() }
    Shortcut { sequences: Keymap.saveCopy; onActivated: win.saveCopy() }
    Shortcut { sequences: Keymap.exportAs; enabled: win.exports.length > 0; onActivated: win.exportTo(win.exports[0]) }
    Shortcut { sequences: Keymap.printOut; enabled: win.exports.length > 0; onActivated: win.printOut() }
    Shortcut { sequences: Keymap.undo; enabled: win.doc.canUndo === true; onActivated: win.run("edit.undo") }
    Shortcut { sequences: Keymap.redo; enabled: win.doc.canRedo === true; onActivated: win.run("edit.redo") }
    Shortcut { sequences: Keymap.find; onActivated: win.openFind() }
    Shortcut { sequences: Keymap.findNext; onActivated: win.finder.step(1) }
    Shortcut { sequences: Keymap.findPrevious; onActivated: win.finder.step(-1) }
    Shortcut { sequences: Keymap.panels; onActivated: win.togglePanels() }
    // (F alone writes an f here)
    Shortcut { sequences: Keymap.fullScreen.slice(1); enabled: !win.bare; onActivated: win.visibility = win.visibility === Window.FullScreen ? Window.Windowed : Window.FullScreen }
    Shortcut {
        sequences: Keymap.back
        enabled: !win.bare                 // a show has its own
        onActivated: {
            if (win.leaveTool()) return;
            if (win.over.length) { win.over = ""; win.back(true) }
            else if (win.typing && !win.typing.activeFocus) win.back(true);
            else if (win.visibility === Window.FullScreen) win.visibility = Window.Windowed;
        }
    }
    Instantiator { model: win.tools.length; delegate: Shortcut { required property int index; sequence: win.keyOf(index); enabled: !win.bare; onActivated: win.aimTool(win.tools[index].key) } }

    function keyOf(i) { return "Alt+" + (i + 1) % 10 }        // ten at most: 1 to 9, and 0
    Shortcut { sequences: ["Menu", "Shift+F10"]; enabled: win.offer !== null && !win.bare; onActivated: win.offer() }

    AppKeys { anchors.fill: parent }
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: (d) => {
            const p = d.urls.length ? decodeURIComponent(d.urls[0].toString().replace(/^file:\/\//, "")) : "";
            if (!p.length) return;
            if (/\.(png|jpe?g|gif|webp|svg|bmp|tiff?)$/i.test(p)) win.pictureDropped(p); else win.openPath(p);
        }
    }
    signal pictureDropped(string path)

    // ── the tools
    Item {
        id: rail
        visible: !win.bare
        width: visible ? Theme.px(46) : 0
        height: parent.height
        z: 3
        Flickable {     // (scrolls in a window too low for all of them)
            id: tray
            y: Theme.s3
            width: parent.width
            height: Math.max(0, foot.y - y - Theme.s2)
            contentHeight: top.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            SmoothScroll { flickable: tray }
            Column {
                id: top
                Repeater {
                    model: win.tools
                    delegate: RailButton {
                        required property var modelData
                        required property int index
                        icon: modelData.icon
                        tip: modelData.tip + " (" + win.keyOf(index) + ")"
                        on: win.tool === modelData.key && win.leftShown
                        onClicked: win.openTool(modelData.key)
                    }
                }
            }
        }
        Column {
            id: foot
            y: parent.height - height - Theme.s3
            RailButton { visible: win.side !== null && !win.roomRight; icon: "list-bullets"; tip: "contents"; on: win.rightShown; onClicked: win.toggleRight() }
            RailButton { icon: "arrow-u-up-left"; tip: win.doc.undo ? "undo " + win.doc.undo + " (Ctrl+Z)" : "undo (Ctrl+Z)"; enabled: win.doc.canUndo === true; onClicked: win.run("edit.undo") }
            RailButton { icon: "arrow-u-up-right"; tip: win.doc.redo ? "redo " + win.doc.redo + " (Ctrl+Shift+Z)" : "redo (Ctrl+Shift+Z)"; enabled: win.doc.canRedo === true; onClicked: win.run("edit.redo") }
            RailButton { icon: "magnifying-glass"; tip: "find (Ctrl+F)"; on: win.tool === "find" && win.leftShown; onClicked: if (on) win.toggleLeft(); else win.openFind() }
            RailButton { icon: "folder"; tip: "files"; on: win.tool === "file" && win.leftShown; marked: win.doc.dirty === true || win.lost.length > 0; onClicked: win.openTool("file") }
        }
    }
    Rectangle { visible: !win.bare; x: rail.width; width: 1; height: parent.height; color: Theme.line; z: 3 }

    // ── the document
    Item {
        id: stage
        x: win.bare ? 0 : rail.width + 1 + (win.leftShown && win.roomLeft ? left.width + 1 : 0)
        width: parent.width - x - (win.rightShown && win.roomRight ? right.width + 1 : 0)
        height: parent.height
        clip: true
    }
    MouseArea { visible: win.over.length > 0; anchors.fill: stage; z: 1; onPressed: win.over = "" }
    Rectangle { visible: win.leftShown && win.roomLeft; x: left.x + left.width; width: 1; height: parent.height; color: Theme.line }
    Rectangle { visible: win.rightShown && win.roomRight; x: right.x - 1; width: 1; height: parent.height; color: Theme.line }

    // ── what the tool offers
    Item {
        id: left
        visible: win.leftShown
        z: 2
        x: rail.width + 1
        width: Theme.px(276)
        height: parent.height
        Loader { active: !win.roomLeft && win.leftShown; anchors.fill: parent; sourceComponent: Frost { source: stage; radius: 0; border.width: 0; deep: true } }
        Loader {
            id: panel
            anchors.fill: parent
            active: win.leftShown
            sourceComponent: { const t = win.tools.find(t => t.key === win.tool); return t ? t.page : win.tool === "find" ? findPage : filePage }
        }
    }
    Component { id: filePage; FilePage { app: win } }
    Component { id: findPage; FindPage { app: win } }

    Item {
        id: right
        visible: win.rightShown
        z: 2
        x: parent.width - width
        width: win.sideW
        height: parent.height
        Loader { active: !win.roomRight && win.rightShown; anchors.fill: parent; sourceComponent: Frost { source: stage; radius: 0; border.width: 0; deep: true } }
        Loader { anchors.fill: parent; active: win.rightShown; sourceComponent: win.side }
    }

    // only when it takes a moment. (Glass is made when it is shown and let go of after: what is still
    // there when the window goes looks for an overlay that has gone before it)
    Timer { id: late; property bool done: false; interval: 250; running: win.opening.length > 0; onRunningChanged: if (running) done = false; onTriggered: done = true }
    Loader {
        active: win.opening.length > 0 && late.done
        anchors.centerIn: stage
        sourceComponent: Frost {
            source: stage
            implicitWidth: wait.implicitWidth + Theme.s4 * 2; implicitHeight: Theme.px(36); radius: Theme.rControl
            Txt { id: wait; anchors.centerIn: parent; text: "Opening " + win.opening + "…"; font.weight: Theme.wStrong }
        }
    }
    Toast { id: toast; x: stage.x + (stage.width - width) / 2 }        // (of the window, not of the canvas: Qt lets go of the overlay before the canvas)
    AskCard { id: card }
    MenuCard { id: menu; onGone: win.back() }
    readonly property alias card: card
    readonly property alias menu: menu
}
