import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The start screen, in the editor's own frame: the ribbon where the tools are, then recent files under
// the presets used most, all the presets, or the templates; a new document's settings at the right.
Item {
    id: s
    required property var app
    property string view: "home"            // home, new, templates
    readonly property bool narrow: width < Theme.px(860)
    readonly property bool roomy: width >= Theme.px(1080)
    property bool asked: false              // the settings are wanted where there is no room to have them always

    // ── what a new document can be: [name, width, height, unit, ppi, icon]
    readonly property var kinds: [["saved", "Saved", "bookmark-simple"], ["photo", "Photo", "image"], ["print", "Print", "printer"], ["art", "Art & Illustration", "bezier-curve"], ["web", "Web", "globe"], ["mobile", "Mobile", "device-mobile"], ["film", "Film & Video", "film-strip"]]
    readonly property var presets: ({
        photo: [["Default Photo", 1500, 1000, "px", 300], ["Landscape 3 : 2", 3000, 2000, "px", 300], ["Landscape 4 : 3", 4000, 3000, "px", 300], ["Portrait 4 × 6", 4, 6, "in", 300], ["Portrait 5 × 7", 5, 7, "in", 300], ["Portrait 8 × 10", 8, 10, "in", 300], ["10 × 15 cm", 100, 150, "mm", 300], ["13 × 18 cm", 130, 180, "mm", 300]],
        print: [["A4", 210, 297, "mm", 300], ["A3", 297, 420, "mm", 300], ["A5", 148, 210, "mm", 300], ["A6 Postcard", 105, 148, "mm", 300], ["US Letter", 8.5, 11, "in", 300], ["US Legal", 8.5, 14, "in", 300], ["Tabloid", 11, 17, "in", 300], ["Business Card", 85, 55, "mm", 300], ["DL Flyer", 99, 210, "mm", 300], ["Poster 50 × 70", 500, 700, "mm", 150]],
        art: [["Logo", 1000, 1000, "px", 72], ["Icon", 512, 512, "px", 72], ["Poster 18 × 24", 18, 24, "in", 150], ["Postcard", 6, 4, "in", 300], ["Square Canvas", 2000, 2000, "px", 300], ["Sticker Sheet", 210, 297, "mm", 300], ["Digital Canvas 4K", 3840, 2160, "px", 72], ["Comic Page", 6.875, 10.4375, "in", 300]],
        web: [["Web 1920", 1920, 1080, "px", 72], ["Web 1366", 1366, 768, "px", 72], ["Web 1280", 1280, 800, "px", 72], ["Square Post", 1080, 1080, "px", 72], ["Portrait Post", 1080, 1350, "px", 72], ["Banner 728 × 90", 728, 90, "px", 72], ["Link Preview", 1200, 630, "px", 72], ["Favicon", 64, 64, "px", 72]],
        mobile: [["Phone", 390, 844, "px", 72], ["Phone Large", 430, 932, "px", 72], ["Phone Compact", 360, 640, "px", 72], ["Story", 1080, 1920, "px", 72], ["Tablet 11″", 834, 1194, "px", 72], ["Tablet 13″", 1024, 1366, "px", 72], ["Watch", 205, 251, "px", 72], ["App Icon", 1024, 1024, "px", 72]],
        film: [["HDTV 1080p", 1920, 1080, "px", 72], ["UHD 4K", 3840, 2160, "px", 72], ["DCI 4K", 4096, 2160, "px", 72], ["HD 720p", 1280, 720, "px", 72], ["DCI 2K", 2048, 1080, "px", 72], ["Vertical Video", 1080, 1920, "px", 72], ["Thumbnail", 1280, 720, "px", 72]]
    })
    property var mine: Store.list("studio/sizes").map(k => { try { return JSON.parse(k) } catch (e) { return null } }).filter(k => k).map(k => k.length > 4 ? k : [k[0], k[1], k[2], "px", k[3]])
    function keep(l) { mine = l; Store.setValue("studio/sizes", l.map(k => JSON.stringify(k))) }
    function listOf(k) { return k === "saved" ? mine : presets[k] || [] }
    // what is begun most, on the first page: [kind, place in it]
    readonly property var quick: [["photo", 0], ["print", 0], ["web", 0], ["web", 3], ["web", 4], ["mobile", 0], ["mobile", 3], ["art", 0], ["film", 1], ["print", 7]]

    // ── the one being set up. Kept in its own unit, as typed
    property string kind: Store.value("studio/newKind", "photo")
    property var d: ({ preset: "Default Photo", name: "Untitled-1", w: 1500, h: 1000, unit: "px", dpi: 300, boards: 0, mode: "rgb", depth: 8, paper: "white" })
    function put(o) { d = Object.assign({}, d, o) }
    function px(v, unit, dpi) { return Math.round(v * app.unitOf(unit, dpi)) }
    readonly property int pw: px(d.w, d.unit, d.dpi)
    readonly property int ph: px(d.h, d.unit, d.dpi)
    readonly property bool fits: pw >= 1 && ph >= 1 && pw <= 30000 && ph <= 30000
    function take(k, z) { put({ preset: z[0], w: z[1], h: z[2], unit: z[3], dpi: z[4], mode: "rgb", boards: k === "photo" || k === "film" || k === "saved" ? 0 : 1 }) }
    function inUnit(u) { const k = app.unitOf(d.unit, d.dpi) / app.unitOf(u, d.dpi), r = (v) => +(v * k).toFixed(u === "px" ? 0 : u === "in" ? 3 : 2); put({ unit: u, w: r(d.w), h: r(d.h) }) }
    function begin() {
        if (!fits) { app.say("Width and height must be between 1 and 30,000 pixels", "warn"); return }
        Store.setValue("studio/newKind", kind);
        app.unit = d.unit;
        app.create({ width: pw, height: ph, dpi: d.dpi, background: d.paper, name: d.name, mode: d.mode, depth: d.depth, artboards: d.boards });
    }
    function setUp(k, z) { kind = k; take(k, z); asked = true }
    function isOn(z) { return d.preset === z[0] && (d.w === z[1] && d.h === z[2] || d.w === z[2] && d.h === z[1]) }
    function standing(k, z) { return { name: z[0], sub: +z[1].toFixed(2) + " × " + +z[2].toFixed(2) + " " + z[3], w: z[1], h: z[2], icon: kinds.find(x => x[0] === k)[2] } }
    function iconOf(p) { return /\.(pcraft|psd|psb)$/i.test(p) ? "stack" : /\.(svg|svgz|ai|eps|pdf)$/i.test(p) ? "bezier-curve" : "image" }
    // what a file looks like: as it was here last, or itself
    function pictureOf(p) { const t = app.thumbOf(p); return Os.exists(t) ? t : /\.(png|jpe?g|webp|gif|bmp|svg)$/i.test(p) ? p : "" }
    readonly property var shelfNow: Os.isDir(app.shelf) ? Os.list(app.shelf, ["*.pcraft"]) : []
    property var shelf: shelfNow
    function full(p) { return p.charAt(0) === "/" ? p : app.shelf + "/" + p }

    component Title: Txt { font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
    // ── the ribbon
    Column {
        id: nav
        width: Theme.px(46)
        spacing: Theme.px(2)
        RailButton { icon: "house"; tip: "Home"; on: s.view === "home"; onClicked: s.view = "home" }
        RailButton { icon: "file-plus"; tip: "All Presets"; on: s.view === "new"; onClicked: { s.view = "new"; s.asked = true } }
        RailButton { icon: "files"; tip: "Templates"; on: s.view === "templates"; onClicked: s.view = "templates" }
        Item { width: parent.width; height: Theme.px(9); Rectangle { anchors.centerIn: parent; width: Theme.px(22); height: 1; color: Theme.line } }
        RailButton { icon: "folder-open"; tip: "Open (Ctrl+O)"; onClicked: s.app.chooseOpen() }
    }
    RailButton { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; icon: "gear-six"; tip: "Preferences"; onClicked: s.app.preferences() }

    Rectangle {
        id: sheet
        x: nav.width; width: parent.width - x; height: parent.height
        radius: Theme.rounding
        color: Qt.rgba(0, 0, 0, 0.2)
        border.width: 1; border.color: Theme.hair
    }
    // ── the page
    Flickable {
        id: home
        anchors.left: sheet.left; anchors.right: pane.visible ? pane.left : sheet.right; height: parent.height
        contentHeight: page.height + 2 * page.y
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: home }
        C.ScrollBar.vertical: Scroll {}
        Column {
            id: page
            x: Theme.px(28); y: Theme.px(24); width: parent.width - 2 * x
            spacing: Theme.px(28)
            // unsaved work comes first
            Column {
                visible: s.view === "home" && s.app.lost.length > 0
                width: parent.width; spacing: Theme.px(4)
                Title { text: "Recovered Files"; bottomPadding: Theme.px(4) }
                Repeater {
                    model: s.app.lost
                    delegate: ListRow {
                        required property var modelData
                        boxed: true
                        icon: "clock-counter-clockwise"
                        text: modelData.title || "Untitled"
                        note: "Unsaved changes from " + Qt.formatDateTime(new Date(modelData.time * 1000), "d MMM, HH:mm")
                        onClicked: s.app.recover(modelData)
                        tools: SmallButton { icon: "trash"; tip: "Discard"; onClicked: s.app.engine.ask("forget", { id: modelData.id }, () => s.app.lookForLost()) }
                    }
                }
            }
            Column {
                visible: s.view === "home"
                width: parent.width; spacing: Theme.s2
                Item {
                    width: parent.width; height: Theme.control
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "New Document"; font.pixelSize: Theme.fsDisplay }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        Button { compact: true; text: "All Presets"; onClicked: { s.view = "new"; s.asked = true } }
                        Button { compact: true; icon: "folder-open"; text: "Open"; tip: "Ctrl+O"; onClicked: s.app.chooseOpen() }
                    }
                }
                Shelf {
                    width: parent.width; tall: Theme.px(96); one: true
                    readonly property var all: s.quick.map(q => s.presets[q[0]][q[1]])
                    items: all.map((z, i) => s.standing(s.quick[i][0], z))
                    current: all.findIndex(z => s.isOn(z))
                    onPicked: (i) => s.setUp(s.quick[i][0], all[i])
                    onChosen: (i) => { s.setUp(s.quick[i][0], all[i]); s.begin() }
                }
                Flow {
                    width: parent.width; spacing: Theme.s1
                    Repeater {
                        model: [["image", "Photomerge", "Combines overlapping photos into a panorama", () => s.app.merges("panorama")], ["sun", "Merge to HDR", "Combines several exposures of one scene", () => s.app.merges("hdr")], ["stack", "Load Files into Stack", "Opens each image as a layer", () => s.app.merges("stack")], ["film-strip", "Video Frames to Layers", "Imports a video or GIF", () => s.app.mergeVideo()]]
                        delegate: Button { required property var modelData; compact: true; icon: modelData[0]; text: modelData[1]; tip: modelData[2]; onClicked: modelData[3]() }
                    }
                }
            }
            Column {
                visible: s.view === "home"
                width: parent.width; spacing: Theme.s3
                readonly property var files: s.app.recent.filter(p => Os.exists(p) && (!find.text.trim().length || s.app.fileName(p).toLowerCase().indexOf(find.text.trim().toLowerCase()) >= 0))
                id: recents
                Item {
                    width: parent.width; height: Theme.px(28)
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "Recent" }
                    Row {
                        visible: s.app.recent.length > 0
                        anchors.right: parent.right
                        spacing: Theme.s2
                        Field { id: find; width: Theme.px(190); implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Filter recent files"; Accessible.name: "Filter recent files"; onEscaped: { text = ""; s.app.back(true) } }
                        SmallButton { id: asGrid; width: Theme.px(28); height: Theme.px(28); property bool list: Store.flag("studio/recentList", false); icon: list ? "grid-four" : "list-bullets"; tip: list ? "Thumbnail View" : "List View"; onClicked: { list = !list; Store.setValue("studio/recentList", list) } }
                    }
                }
                Txt { visible: s.app.recent.length > 0 && !recents.files.length; text: "No matching files"; color: Theme.textMuted }
                Hollow {
                    visible: !s.app.recent.length
                    icon: "image"
                    text: "Files you open or save appear here. Open a photo, SVG, AI, PDF or PSD file, or drop it on this window."
                    Button { icon: "folder-open"; text: "Open"; tip: "Ctrl+O"; onClicked: s.app.chooseOpen() }
                }
                Gallery {
                    visible: !asGrid.list
                    width: parent.width
                    items: asGrid.list ? [] : recents.files.map(p => { const t = Os.info(p).modified; return { path: p, title: s.app.fileName(p), sub: t ? Qt.formatDateTime(new Date(t), "d MMM yyyy") : "", tip: s.app.short(p), icon: s.iconOf(p), picture: s.pictureOf(p) } })
                    actions: [{ icon: "x", tip: "Remove from Recent", run: (m) => s.app.dropRecent(m.path) }]
                    onOpened: (m) => s.app.openPath(m.path)
                }
                Column {
                    visible: asGrid.list
                    width: parent.width
                    Repeater {
                        model: asGrid.list ? recents.files : []
                        delegate: ListRow { required property var modelData; height: Theme.px(34); icon: s.iconOf(modelData); text: s.app.fileName(modelData); sub: s.app.short(s.app.folderOf(modelData)); onClicked: s.app.openPath(modelData); tools: SmallButton { icon: "x"; tip: "Remove from Recent"; onClicked: s.app.dropRecent(modelData) } }
                    }
                }
            }
            Column {
                visible: s.view === "templates"
                width: parent.width; spacing: Theme.s3
                Title { text: "Templates"; font.pixelSize: Theme.fsDisplay }
                Txt { visible: !s.shelf.length; width: Math.min(parent.width, Theme.px(560)); wrapMode: Text.Wrap; text: "No templates yet. Open a document and choose Save as Template in Document Setup."; color: Theme.textMuted }
                Gallery {
                    width: parent.width; lead: false; tall: Theme.px(180)
                    items: s.view === "templates" ? s.shelf.map(k => { const p = s.full(k); return { key: k, path: p, title: s.app.fileName(p).replace(/\.pcraft$/, ""), sub: "Template", icon: "files", picture: s.pictureOf(p) } }) : []
                    actions: [{ icon: "trash", tip: "Move to Trash", run: (m) => { if (Os.trash(m.path)) s.shelf = s.shelf.filter(k => k !== m.key) } }]
                    onOpened: (m) => s.app.fromTemplate(m.path)
                }
            }
            // every preset there is, by what it is for
            Title { visible: s.view === "new"; text: "All Presets"; font.pixelSize: Theme.fsDisplay }
            Repeater {
                model: s.view === "new" ? s.kinds.filter(k => s.listOf(k[0]).length) : []
                delegate: Column {
                    id: part
                    required property var modelData
                    readonly property var all: s.listOf(modelData[0])
                    width: page.width; spacing: Theme.s1
                    Title { text: part.modelData[1] }
                    Shelf {
                        width: parent.width; tall: Theme.px(76)
                        items: part.all.map(z => s.standing(part.modelData[0], z))
                        current: s.kind === part.modelData[0] ? part.all.findIndex(z => s.isOn(z)) : -1
                        removeTip: part.modelData[0] === "saved" ? "Delete Preset" : ""
                        onPicked: (i) => s.setUp(part.modelData[0], part.all[i])
                        onChosen: (i) => { s.setUp(part.modelData[0], part.all[i]); s.begin() }
                        onRemoved: (i) => s.keep(s.mine.filter((_, k) => k !== i))
                    }
                }
            }
        }
    }
    Item {
        id: pane
        visible: s.view !== "templates" && (s.roomy || s.asked)
        anchors.right: parent.right
        width: Theme.px(s.narrow ? 264 : 300); height: parent.height
        Rectangle { width: 1; height: parent.height; color: Theme.line }
        Flickable {
            id: more
            anchors.top: parent.top; anchors.bottom: go.top; width: parent.width
            contentHeight: form.height + 2 * Theme.s4
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            SmoothScroll { flickable: more }
            C.ScrollBar.vertical: Scroll {}
            Column {
                id: form
                x: Theme.s4; y: Theme.s4; width: parent.width - 2 * x
                spacing: Theme.s2
                component Name: Txt { color: Theme.textMuted; font.pixelSize: Theme.fsSmall; topPadding: Theme.px(6) }
                component Pick: Drop { anchors.verticalCenter: undefined; width: parent.width; implicitWidth: 0; implicitHeight: Theme.px(30); searchable: false }
                Item {
                    width: parent.width; height: Theme.px(28)
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "Document Settings"; font.pixelSize: Theme.fsLarge }
                    SmallButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "bookmark-simple"; tip: "Save Preset"; onClicked: { const n = s.d.name.trim() || "Preset"; s.keep(s.mine.filter(z => z[0] !== n).concat([[n, s.d.w, s.d.h, s.d.unit, s.d.dpi]])); s.put({ preset: n }); s.app.say("“" + n + "” was added to Saved", "done") } }
                }
                // the document as it will be: its proportions and how many artboards
                Item {
                    id: look
                    width: parent.width; height: Theme.px(150)
                    readonly property int across: Math.ceil(Math.sqrt(Math.max(1, s.d.boards)))
                    readonly property int down: Math.ceil(Math.max(1, s.d.boards) / across)
                    readonly property real gap: across > 1 ? Theme.px(5) : 0
                    readonly property real k: Math.min((width - gap * (across - 1)) / across / Math.max(1, s.pw), (height - Theme.s3 - gap * (down - 1)) / down / Math.max(1, s.ph))
                    Grid {
                        anchors.centerIn: parent
                        columns: look.across; spacing: look.gap
                        Repeater { model: Math.max(1, s.d.boards); delegate: Rectangle { width: Math.max(1, Math.floor(s.pw * look.k)); height: Math.max(1, Math.floor(s.ph * look.k)); radius: Theme.px(2); color: Theme.soft(Theme.primary, 0.14); border.width: 1; border.color: Theme.primary } }
                    }
                }
                Field { width: parent.width; implicitHeight: Theme.px(30); text: s.d.name; Accessible.name: "Document name"; input.onTextEdited: s.d.name = text; onAccepted: s.begin(); onEscaped: s.app.back(true) }
                Name { text: "Width" }
                Row {
                    width: parent.width; spacing: Theme.s2
                    ValueBox { width: Theme.px(96); height: Theme.px(30); name: "Width"; text: String(s.d.w); onTyped: (n) => { if (n.length && n[0] > 0) s.put({ w: n[0] }) } }
                    Pick { width: parent.width - Theme.px(96) - Theme.s2; options: s.app.units.map(u => s.app.unitName(u)); current: s.app.unitName(s.d.unit); onPicked: (i) => s.inUnit(s.app.units[i]) }
                }
                Row {
                    width: parent.width; spacing: Theme.s2
                    Column {
                        width: Theme.px(96); spacing: Theme.px(4)
                        Name { text: "Height" }
                        ValueBox { width: parent.width; height: Theme.px(30); name: "Height"; text: String(s.d.h); onTyped: (n) => { if (n.length && n[0] > 0) s.put({ h: n[0] }) } }
                    }
                    Column {
                        width: Theme.px(68); spacing: Theme.px(4)
                        Name { text: "Orientation" }
                        Row {
                            spacing: Theme.px(4)
                            Repeater {
                                model: ["Portrait", "Landscape"]
                                delegate: Rectangle {
                                    id: way
                                    required property int index
                                    required property string modelData
                                    readonly property bool on: s.d.w !== s.d.h && (index ? s.d.w > s.d.h : s.d.w < s.d.h)
                                    width: Theme.px(30); height: width; radius: Theme.rControl
                                    color: on ? Theme.selBg : wa.containsMouse ? Theme.hoverBg : Theme.inner
                                    Accessible.role: Accessible.Button; Accessible.name: modelData; Accessible.checked: on
                                    Rectangle { anchors.centerIn: parent; width: Theme.px(way.index ? 16 : 11); height: Theme.px(way.index ? 11 : 16); radius: 1; color: "transparent"; border.width: Theme.px(1.5); border.color: way.on ? Theme.primary : Theme.textMuted }
                                    MouseArea { id: wa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (!way.on) s.put({ w: s.d.h, h: s.d.w }) }
                                    KeyTarget { onGo: if (!way.on) s.put({ w: s.d.h, h: s.d.w }) }
                                    Tip { target: wa; text: way.modelData }
                                }
                            }
                        }
                    }
                    Column {
                        width: parent.width - Theme.px(164) - 2 * Theme.s2; spacing: Theme.px(4)
                        Name { text: "Artboards" }
                        ValueBox { width: parent.width; height: Theme.px(30); name: "Artboards"; text: s.d.boards ? String(s.d.boards) : "None"; onTyped: (n) => s.put({ boards: n.length ? Math.max(0, Math.min(100, Math.round(n[0]))) : 0 }) }
                    }
                }
                Name { text: "Resolution (pixels per inch)" }
                ValueBox { width: parent.width; height: Theme.px(30); name: "Resolution"; text: String(s.d.dpi); onTyped: (n) => { if (n.length) s.put({ dpi: Math.max(1, Math.min(2400, Math.round(n[0]))) }) } }
                Name { text: "Color Mode" }
                Row {
                    width: parent.width; spacing: Theme.s2
                    readonly property var modes: [["rgb", "RGB Color"], ["cmyk", "CMYK Color"], ["gray", "Grayscale"], ["lab", "Lab Color"]]
                    id: cm
                    Pick { width: (parent.width - Theme.s2) * 0.56; options: cm.modes.map(m => m[1]); current: cm.modes.find(m => m[0] === s.d.mode)[1]; onPicked: (i) => s.put({ mode: cm.modes[i][0] }) }
                    Pick { width: (parent.width - Theme.s2) * 0.44; options: ["8 bit", "16 bit", "32 bit"]; current: s.d.depth + " bit"; onPicked: (i) => s.put({ depth: [8, 16, 32][i] }) }
                }
                Name { text: "Background Contents" }
                Pick { readonly property var papers: [["white", "White"], ["black", "Black"], ["transparent", "Transparent"]]; options: papers.map(p => p[1]); current: papers.find(p => p[0] === s.d.paper)[1]; onPicked: (i) => s.put({ paper: papers[i][0] }) }
                Txt { topPadding: Theme.px(4); text: s.pw.toLocaleString(Qt.locale("en"), "f", 0) + " × " + s.ph.toLocaleString(Qt.locale("en"), "f", 0) + " pixels"; color: s.fits ? Theme.textFaint : Theme.red; font.pixelSize: Theme.fsSmall }
            }
        }
        Row {
            id: go
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
            x: Theme.s4; width: parent.width - 2 * x
            spacing: Theme.s2
            Button { visible: !s.roomy; width: (parent.width - Theme.s2) * 0.4; text: "Close"; onClicked: { s.asked = false; if (s.view === "new") s.view = "home" } }
            Button { width: s.roomy ? parent.width : (parent.width - Theme.s2) * 0.6; kind: "primary"; text: "Create"; tip: "Enter"; onClicked: s.begin() }
        }
    }
}
