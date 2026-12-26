import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeSlides

// shade slides: a presentation on DeckCraft's engine. The slide is in Stage.qml, its notes under it,
// all the slides at the right, a page per tool at the left; Show.qml is the running show.
Suite {
    id: win
    app: "slides"
    appName: "Slides"
    noun: "presentation"
    suffix: "pptx"
    openGlobs: ["*.pptx", "*.pptm", "*.potx", "*.ppsx", "*.ppt", "*.odp"]
    exports: [
        { text: "PDF", ext: "pdf", icon: "file-pdf", run: (p, then) => win.run("file.export", { path: p }, then) },
        { text: "PNG (this slide)", ext: "png", icon: "image", run: (p, then) => win.run("file.export", { path: p, index: win.slide.index }, then) }
    ]
    starts: [{ text: "blank presentation", icon: "file", arg: {} }]
    tools: [
        { key: "object", icon: "shapes", tip: "object", page: objectPage },
        { key: "text", icon: "text-aa", tip: "text", page: textPage },
        { key: "insert", icon: "plus-circle", tip: "insert", page: insertPage },
        { key: "picture", icon: "image", tip: "pictures", page: picturePage },
        { key: "layout", icon: "layout", tip: "layout & background", page: layoutPage },
        { key: "design", icon: "palette", tip: "theme", page: designPage },
        { key: "motion", icon: "sparkle", tip: "animation", page: motionPage },
        { key: "change", icon: "cards-three", tip: "transitions", page: changePage },
        { key: "show", icon: "presentation", tip: "slide show", page: showPage },
        { key: "comment", icon: "chat-circle-text", tip: "comments", page: commentPage }
    ]
    side: Component { SlideList { app: win } }
    sideW: Theme.px(208)
    bare: show.on === true
    // ── finding: the places are kept here, the engine finds them all at once
    property var places: []
    property int place: -1
    finder: ({
        find: (text, o, then) => { win.place = -1; if (!text.length) { win.places = []; then(0); return } office.run("text.find", { text: text, matchCase: o.matchCase, wholeWords: o.wholeWord }, (v) => { win.places = v || []; then(win.places.length); if (win.places.length) win.toPlace(1) }) },
        step: (by) => win.toPlace(by),
        replace: (text, by, all, o, then) => win.run("text.replace", Object.assign({ text: text, "with": by, matchCase: o.matchCase, wholeWords: o.wholeWord }, all || !win.places[win.place] ? {} : { at: win.places[win.place] }), (v) => then(v && v.replaced || 0))
    })
    function toPlace(by) {
        const n = places.length;
        if (!n) return;
        place = ((place < 0 ? (by > 0 ? -1 : 0) : place) + by + n) % n;
        const p = places[place], i = p.slide !== undefined ? p.slide : p.index;
        const pick = () => { if (p.shape !== undefined) office.run("selection.select", { id: p.shape }) };
        if (i !== undefined && i !== slide.index) office.run("slide.go", { index: i }, pick); else pick();
    }
    typing: stage.typing
    offer: () => stage.offerHere()
    leaveTool: () => stage.leaveTool()

    readonly property alias view: stage
    readonly property var deck: office.state.deck || ({ layouts: [], size: [960, 540], seconds: 0 })
    readonly property var slides: office.state.slides || []
    readonly property var slide: office.state.slide || ({ index: 0, animations: [], notes: "" })
    readonly property var sel: office.state.sel || ({ boxes: [], one: null })
    readonly property var one: sel.one || null
    readonly property var fmt: office.state.format || ({})
    readonly property var show: office.state.show || ({ on: false })
    // a color of the document as "#rrggbb": "" for none, "?" for one that isn't plain
    function inkOf(c) { if (!c) return ""; if (typeof c === "string") return c.charAt(0) === "#" ? c.slice(0, 7).toLowerCase() : "?"; const b = c.color || c, r = b.base && b.base.rgb || b; return typeof r === "string" ? r.slice(0, 7).toLowerCase() : r.r === undefined ? "?" : "#" + [r.r, r.g, r.b].map(n => n.toString(16).padStart(2, "0")).join("") }
    readonly property var hues: (office.state.colors || []).slice(4, 10).concat((office.state.colors || []).slice(0, 4)).map(c => String(c).toLowerCase())
    function nameOf(id) { const o = (office.state.objects || []).find(o => o.id === id); return o ? (o.text || o.name).replace(/\s+/g, " ") : "Object" }
    function clock(s) { const n = Math.round(s || 0); return Math.floor(n / 60) + ":" + String(n % 60).padStart(2, "0") }
    function go(id, p, then) { run(id, p || {}, then); back() }
    function toSlide(i) { office.run("slide.go", { index: i }); back() }

    // ── the clipboard
    property bool slidesLast: false           // the list at the right was clicked last: a copy is of slides
    function copy(cut) { office.ask("copy", { cut: cut === true, slides: slidesLast && !sel.boxes.length && !sel.text }, (v, e) => { if (e.length) say(plain(e), "warn"); else if (v && (v.text !== undefined || v.html !== undefined)) office.toClipboard(v) }) }
    function paste(plainly) { office.ask("paste", Object.assign(office.clipboard(), { plain: plainly === true }), (v, e) => { if (e.length) say(plain(e), "warn") }) }
    function insertPicture(p) { run("insert.picture", { path: p }, () => { tool = "picture"; back() }) }
    readonly property var pictureArgs: ["--accept", "insert", "--filters", JSON.stringify([{ name: "Pictures", globs: ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.svg", "*.bmp", "*.tif", "*.tiff"] }]), Os.home + "/Pictures"]
    function chooseAlbum() {
        choose("open", ["--title", "choose any picture in the folder", "--accept", "create album"].concat(pictureArgs.slice(2)), (p) => {
            const l = Os.list(folderOf(p)).filter(n => /\.(png|jpe?g|webp|gif|bmp)$/i.test(n)).slice(0, 200);
            run("insert.photoAlbum", { pictures: l.map(n => ({ path: folderOf(p) + "/" + n })), layout: "fit", frame: "none" });
        });
    }
    function choosePicture() { choose("open", ["--title", "insert picture"].concat(pictureArgs), insertPicture) }
    onPictureDropped: (p) => insertPicture(p)
    readonly property string says: doc.says || ""
    onSaysChanged: if (says.length) say(says)

    // ── the show
    property int before: Window.Windowed
    function present(here) { before = visibility; office.ask("show", { "do": "start", from: here ? slide.index : null }) }
    onBareChanged: if (bare) visibility = Window.FullScreen; else { visibility = before; back() }

    Component { id: objectPage; ObjectPage { app: win } }
    Component { id: textPage; TextPage { app: win } }
    Component { id: insertPage; InsertPage { app: win } }
    Component { id: picturePage; PicturePage { app: win } }
    Component { id: layoutPage; LayoutPage { app: win } }
    Component { id: designPage; DesignPage { app: win } }
    Component { id: motionPage; MotionPage { app: win } }
    Component { id: changePage; ChangePage { app: win } }
    Component { id: showPage; ShowPage { app: win } }
    Component { id: commentPage; CommentPage { app: win } }

    readonly property bool can: !bare
    Shortcut { sequences: Keymap.cut; enabled: win.can; onActivated: win.copy(true) }
    Shortcut { sequences: Keymap.copy; enabled: win.can; onActivated: win.copy(false) }
    Shortcut { sequences: Keymap.paste; enabled: win.can; onActivated: win.paste() }
    Shortcut { sequence: "Ctrl+Shift+V"; enabled: win.can; onActivated: win.paste(true) }
    Shortcut { sequences: Keymap.selectAll; enabled: win.can; onActivated: win.run(win.sel.text ? "text.selectAll" : "edit.selectAll") }
    Shortcut { sequences: Keymap.again; enabled: win.can; onActivated: win.run(win.sel.boxes.length ? "edit.duplicate" : "slide.duplicate") }
    Shortcut { sequences: Keymap.bold; enabled: win.can; onActivated: win.run("format.bold") }
    Shortcut { sequences: Keymap.italic; enabled: win.can; onActivated: win.run("format.italic") }
    Shortcut { sequences: Keymap.underline; enabled: win.can; onActivated: win.run("format.underline") }
    Shortcut { sequences: Keymap.strike; enabled: win.can; onActivated: win.run("format.strikethrough") }
    Shortcut { sequences: Keymap.link; enabled: win.can; onActivated: win.showTool("text") }
    Shortcut { sequence: "Ctrl+M"; enabled: win.can; onActivated: win.run("slide.new") }
    Shortcut { sequence: "Ctrl+G"; enabled: win.can; onActivated: win.run("arrange.group") }
    Shortcut { sequence: "Ctrl+Shift+G"; enabled: win.can; onActivated: win.run("arrange.ungroup") }
    Shortcut { sequence: "Ctrl+Up"; enabled: win.can && !win.sel.text; onActivated: win.run("arrange.bringForward") }
    Shortcut { sequence: "Ctrl+Down"; enabled: win.can && !win.sel.text; onActivated: win.run("arrange.sendBackward") }
    Shortcut { sequences: Keymap.turnLeft; enabled: win.can; onActivated: win.run("arrange.rotateLeft") }
    Shortcut { sequences: Keymap.turnRight; enabled: win.can; onActivated: win.run("arrange.rotateRight") }
    Shortcut { sequence: "Ctrl+Alt+M"; enabled: win.can; onActivated: win.showTool("comment") }
    Shortcut { sequence: "Ctrl+Shift+."; enabled: win.can; onActivated: win.run("format.grow") }
    Shortcut { sequence: "Ctrl+Shift+,"; enabled: win.can; onActivated: win.run("format.shrink") }
    Shortcut { sequences: Keymap.present; enabled: win.can; onActivated: win.present(false) }
    Shortcut { sequences: Keymap.presentHere; enabled: win.can; onActivated: win.present(true) }
    Shortcut { sequences: Keymap.zoomIn; enabled: win.can; onActivated: stage.zoomBy(1.15) }
    Shortcut { sequences: Keymap.zoomOut; enabled: win.can; onActivated: stage.zoomBy(1 / 1.15) }
    Shortcut { sequences: Keymap.zoomFit; enabled: win.can; onActivated: stage.chosen = 0 }

    Stage { id: stage; anchors.fill: parent; visible: !win.bare; app: win; notesH: notes.height }
    Notes { id: notes; visible: !win.bare; anchors.bottom: parent.bottom; width: parent.width; app: win }
    Loader { anchors.fill: parent; active: win.bare; sourceComponent: Show { app: win } }
}
