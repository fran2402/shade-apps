import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The home screen, in the editor's own frame: the ribbon where the media's is, the frame sizes a project
// can have over the recent projects, and its settings at the right.
Item {
    id: s
    required property var app
    property string view: "home"            // home, templates
    readonly property bool roomy: width >= Theme.px(1080)
    property bool asked: false              // the settings are wanted where there is no room to have them always
    readonly property var sizes: [["Full HD 1080p", 1920, 1080, "16:9"], ["UHD 4K", 3840, 2160, "16:9"], ["DCI 4K", 4096, 2160, "1.90"], ["Scope 2K", 2048, 858, "2.39"], ["Vertical HD", 1080, 1920, "9:16"], ["Square", 1080, 1080, "1:1"], ["Portrait", 1080, 1350, "4:5"], ["Vertical 4K", 2160, 3840, "9:16"], ["HD 720p", 1280, 720, "16:9"], ["DCI 2K", 2048, 1080, "1.90"]]
    readonly property var rates: [23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 120]
    readonly property var spaces: [["rec709", "Rec. 709 (SDR)"], ["rec2100-hlg", "Rec. 2100 HLG (HDR)"], ["rec2100-pq", "Rec. 2100 PQ (HDR)"]]
    // as it was set up last time
    property var d: Object.assign({ w: 1920, h: 1080, fps: 25, rate: 48000, space: "rec709" }, Os.exists(kept) ? Os.readJson(kept) || {} : {}, { name: "" })
    readonly property string kept: Os.dataDir("shade-film") + "/new-project.json"
    function put(o) { d = Object.assign({}, d, o) }
    function side(n) { return Math.max(16, Math.min(16384, Math.round(n))) }
    property var templates: []
    function lookForTemplates() { app.look("file.templates", {}, (v) => { if (s) s.templates = Array.from(v) }) }
    Component.onCompleted: lookForTemplates()
    function begin() {
        const z = d, a = app;
        Os.writeJson(kept, { w: z.w, h: z.h, fps: z.fps, rate: z.rate, space: z.space });
        const come = () => { a.came(); a.library = "media"; a.page = "clip" };
        a.leaveDoc(() => a.ask("new", { name: z.name.trim() || "Untitled" }, () => a.run("file.newSequence", { name: "Sequence 1", width: z.w, height: z.h, fps: z.fps, sampleRate: z.rate },
            () => { if (z.space === "rec709") come(); else a.run("sequence.colorSettings", { workingSpace: z.space }, come) })));
    }
    component Title: Txt { font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }

    // ── the ribbon
    Column {
        id: nav
        width: Theme.px(46)
        spacing: Theme.px(2)
        RailButton { icon: "house"; tip: "home"; on: s.view === "home"; onClicked: s.view = "home" }
        RailButton { icon: "stamp"; tip: "templates"; on: s.view === "templates"; onClicked: { s.view = "templates"; s.lookForTemplates() } }
        Item { width: parent.width; height: Theme.px(9); Rectangle { anchors.centerIn: parent; width: Theme.px(22); height: 1; color: Theme.line } }
        RailButton { icon: "folder-open"; tip: "open (Ctrl+O)"; onClicked: s.app.chooseOpen() }
        RailButton { icon: "app-window"; tip: "new window"; onClicked: s.app.engine.openAnother("") }
    }
    RailButton { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; icon: "gear-six"; tip: "settings"; onClicked: s.app.settings() }
    Rectangle {
        id: sheet
        x: nav.width; width: parent.width - x; height: parent.height
        radius: Theme.rounding
        color: Qt.rgba(0, 0, 0, 0.2)
        border.width: 1; border.color: Theme.hair
    }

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
                width: parent.width; spacing: Theme.s1
                Title { text: "Recovered projects"; bottomPadding: Theme.s1 }
                Repeater {
                    model: s.app.lost
                    delegate: ListRow {
                        required property var modelData
                        boxed: true
                        icon: "clock-counter-clockwise"
                        text: modelData.projectName || "Untitled"
                        note: "Unsaved changes from " + Qt.formatDateTime(new Date(modelData.savedUnix * 1000), "d MMM, HH:mm")
                        onClicked: s.app.recover(modelData)
                        tools: SmallButton { icon: "trash"; tip: "discard"; onClicked: s.app.run("file.discardRecovery", { id: modelData.id }, () => s.app.lookForLost()) }
                    }
                }
            }
            Column {
                visible: s.view === "home"
                width: parent.width; spacing: Theme.s2
                Item {
                    width: parent.width; height: Theme.control
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "New project"; font.pixelSize: Theme.fsDisplay }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        Button { compact: true; icon: "film-slate"; text: "demo project"; tip: "open an edited sample project"; onClicked: s.app.create({ demo: true }) }
                        Button { compact: true; icon: "folder-open"; text: "open"; tip: "open a project or media (Ctrl+O)"; onClicked: s.app.chooseOpen() }
                    }
                }
                Shelf {
                    width: parent.width; tall: Theme.px(96); one: true
                    items: s.sizes.map(z => ({ name: z[0], sub: z[1] + " × " + z[2], w: z[1], h: z[2], mark: z[3] }))
                    current: s.sizes.findIndex(z => z[1] === s.d.w && z[2] === s.d.h)
                    onPicked: (i) => { s.put({ w: s.sizes[i][1], h: s.sizes[i][2] }); s.asked = true }
                    onChosen: (i) => { s.put({ w: s.sizes[i][1], h: s.sizes[i][2] }); s.begin() }
                }
            }
            Column {
                id: recents
                visible: s.view === "home"
                width: parent.width; spacing: Theme.s3
                readonly property string q: find.text.trim().toLowerCase()
                readonly property var files: s.app.recent.filter(p => !q.length || p.name.toLowerCase().indexOf(q) >= 0)
                Item {
                    width: parent.width; height: Theme.px(28)
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "Recent projects" }
                    Field { id: find; visible: s.app.recent.length > 0; anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Filter projects"; Accessible.name: placeholder; onEscaped: { text = ""; s.app.back(true) } }
                }
                Txt { visible: s.app.recent.length > 0 && !recents.files.length; text: "No matching projects"; color: Theme.textMuted }
                Hollow {
                    visible: !s.app.recent.length
                    icon: "film-strip"
                    text: "Projects you open or save appear here. Open or drop a project, media, or a timeline from another editor (FCPXML, OTIO, EDL, AAF)."
                    Button { icon: "folder-open"; text: "open"; tip: "open a project or media (Ctrl+O)"; onClicked: s.app.chooseOpen() }
                    Button { icon: "film-slate"; text: "open demo project"; tip: "an edited sample project"; onClicked: s.app.create({ demo: true }) }
                }
                Gallery {
                    width: parent.width
                    items: recents.files.map(p => ({ path: p.path, title: p.name.replace(/\.fcproj$/i, ""), sub: Qt.formatDateTime(new Date(p.modified * 1000), "d MMM yyyy"), tip: s.app.short(p.path), icon: "film-slate", picture: Os.exists(s.app.posterOf(p.path)) ? s.app.posterOf(p.path) : "" }))
                    actions: [{ icon: "app-window", tip: "open in new window", run: (m) => s.app.engine.openAnother(m.path) }]
                    onOpened: (m) => s.app.openPath(m.path)
                }
            }
            Column {
                visible: s.view === "templates"
                width: parent.width; spacing: Theme.s3
                Title { text: "Templates"; font.pixelSize: Theme.fsDisplay }
                Txt { visible: !s.templates.length; width: Math.min(parent.width, Theme.px(560)); wrapMode: Text.Wrap; text: "No templates yet. Open a project and choose Save as template in project settings."; color: Theme.textMuted }
                Gallery {
                    width: parent.width; lead: false; tall: Theme.px(180)
                    items: s.templates.map(t => ({ path: t.path, title: t.name, sub: "Template", tip: s.app.short(t.path), icon: "stamp", picture: "" }))
                    actions: [{ icon: "folder-open", tip: "show in files", run: (m) => Os.detach(["shade-files", m.path]) }]
                    onOpened: (m) => s.app.leaveDoc(() => s.app.run("file.newProjectFromTemplate", { template: m.path, name: m.title }, s.app.came))
                }
            }
        }
    }

    // ── what the new project will be
    Item {
        id: pane
        visible: s.view === "home" && (s.roomy || s.asked)
        anchors.right: parent.right
        width: Theme.px(s.width < Theme.px(860) ? 264 : 300); height: parent.height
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
                Title { height: Theme.px(28); verticalAlignment: Text.AlignVCenter; text: "Project settings"; font.pixelSize: Theme.fsLarge }
                // the frame, with the title-safe and action-safe margins the monitors show
                Item {
                    id: look
                    width: parent.width; height: Theme.px(150)
                    readonly property real k: Math.min(width / s.d.w, (height - Theme.s3) / s.d.h)
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.max(2, Math.round(s.d.w * look.k)); height: Math.max(2, Math.round(s.d.h * look.k))
                        radius: Theme.px(2); color: Theme.soft(Theme.primary, 0.14); border.width: 1; border.color: Theme.primary
                        Repeater { model: [0.9, 0.8]; delegate: Rectangle { required property real modelData; anchors.centerIn: parent; width: Math.round(parent.width * modelData); height: Math.round(parent.height * modelData); color: "transparent"; border.width: 1; border.color: Theme.soft(Theme.primary, 0.32) } }
                    }
                }
                Field { width: parent.width; implicitHeight: Theme.px(30); placeholder: "Untitled"; Accessible.name: "Project name"; input.onTextEdited: s.d.name = text; onAccepted: s.begin(); onEscaped: s.app.back(true) }
                Name { text: "Frame size" }
                Row {
                    id: size
                    width: parent.width; spacing: Theme.s2
                    readonly property real half: (width - turn.width - 2 * spacing) / 2
                    NumBox { width: size.half; height: Theme.px(30); name: "width"; value: String(s.d.w); onTyped: (n) => s.put({ w: s.side(n) }) }
                    NumBox { width: size.half; height: Theme.px(30); name: "height"; value: String(s.d.h); onTyped: (n) => s.put({ h: s.side(n) }) }
                    SmallButton { id: turn; width: Theme.px(30); height: width; icon: "arrows-clockwise"; tip: "swap width and height"; onClicked: s.put({ w: s.d.h, h: s.d.w }) }
                }
                Name { text: "Frame rate" }
                Pick { options: s.rates.map(r => r + " fps"); current: s.d.fps + " fps"; onPicked: (i) => s.put({ fps: s.rates[i] }) }
                Name { text: "Working color space" }
                Pick { options: s.spaces.map(x => x[1]); current: s.spaces.find(x => x[0] === s.d.space)[1]; onPicked: (i) => s.put({ space: s.spaces[i][0] }) }
                Name { text: "Audio sample rate" }
                Pick { readonly property var all: [44100, 48000, 88200, 96000]; options: all.map(r => r / 1000 + " kHz"); current: s.d.rate / 1000 + " kHz"; onPicked: (i) => s.put({ rate: all[i] }) }
            }
        }
        Row {
            id: go
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
            x: Theme.s4; width: parent.width - 2 * x
            spacing: Theme.s2
            Button { visible: !s.roomy; width: (parent.width - Theme.s2) * 0.4; text: "close"; onClicked: s.asked = false }
            Button { width: s.roomy ? parent.width : (parent.width - Theme.s2) * 0.6; kind: "primary"; text: "create"; onClicked: s.begin() }
        }
    }
}
