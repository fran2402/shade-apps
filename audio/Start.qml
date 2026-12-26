import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The home screen: what wasn't saved, what was open lately, and what a new session is to be.
Item {
    id: s
    required property var app
    readonly property bool roomy: width >= Theme.px(980)
    property bool asked: false
    readonly property var kinds: [
        { name: "Mono recording", sub: "1 track, mono", icon: "microphone", tracks: [{ name: "Recording", format: "mono", count: 1 }] },
        { name: "Stereo recording", sub: "1 track, stereo", icon: "=audiowave", tracks: [{ name: "Recording", format: "stereo", count: 1 }] },
        { name: "Podcast", sub: "2 voices and music", icon: "users", tracks: [{ name: "Host", format: "mono", count: 1 }, { name: "Guest", format: "mono", count: 1 }, { name: "Music", format: "stereo", count: 1 }] },
        { name: "Multitrack", sub: "4 stereo tracks", icon: "rows", tracks: [{ name: "Track", format: "stereo", count: 4 }] },
        { name: "Empty session", sub: "No tracks", icon: "file", tracks: [] }]
    property int kind: Store.number("audio/newKind", 1)
    property int rate: Store.number("audio/newRate", 48000)
    property int depth: Store.number("audio/newDepth", 24)
    property string name
    function begin() {
        Store.setValue("audio/newKind", kind); Store.setValue("audio/newRate", rate); Store.setValue("audio/newDepth", depth);
        app.create({ name: name.trim() || "Untitled", rate: rate, depth: depth, tracks: kinds[kind].tracks }, () => { if (app.tracks.length === 1) app.focusOn(app.tracks[0].id) });
    }
    component Title: Txt { font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
    Column {
        id: nav
        width: Theme.px(46)
        spacing: Theme.px(2)
        RailButton { icon: "house"; tip: "home"; on: true }
        Item { width: parent.width; height: Theme.px(9); Rectangle { anchors.centerIn: parent; width: Theme.px(22); height: 1; color: Theme.line } }
        RailButton { icon: "folder-open"; tip: "open (Ctrl+O)"; onClicked: s.app.chooseOpen() }
        RailButton { icon: "app-window"; tip: "new window"; onClicked: s.app.engine.openAnother("") }
    }
    RailButton { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; icon: "gear-six"; tip: "settings"; onClicked: s.app.settings() }
    Rectangle { id: sheet; x: nav.width; width: parent.width - x; height: parent.height; radius: Theme.rounding; color: Qt.rgba(0, 0, 0, 0.2); border.width: 1; border.color: Theme.hair }
    Flickable {
        id: home
        anchors.left: sheet.left; anchors.right: pane.visible ? pane.left : sheet.right; height: parent.height
        contentHeight: col.height + 2 * col.y
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: home }
        C.ScrollBar.vertical: Scroll {}
        Column {
            id: col
            x: Theme.px(28); y: Theme.px(24); width: parent.width - 2 * x
            spacing: Theme.px(28)
            Column {
                visible: s.app.lost.length > 0
                width: parent.width; spacing: Theme.s1
                Title { text: "Recovered sessions"; bottomPadding: Theme.s1 }
                Repeater {
                    model: s.app.lost
                    delegate: ListRow {
                        required property var modelData
                        boxed: true
                        icon: "clock-counter-clockwise"; text: modelData.name || "Untitled"
                        note: (modelData.recording ? "Unsaved recording from " : "Unsaved changes from ") + Qt.formatDateTime(new Date(modelData.saved * 1000), "d MMM, HH:mm")
                        onClicked: s.app.recover(modelData)
                        tools: SmallButton { icon: "trash"; tip: "discard"; onClicked: s.app.askFirst("Discard “" + (modelData.name || "Untitled") + "”?", "The recovered copy can't be restored afterwards.", [{ text: "discard", kind: "danger", run: () => s.app.ask("leftover", { id: modelData.id, discard: true }, () => s.app.lookForLost()) }]) }
                    }
                }
            }
            Column {
                width: parent.width; spacing: Theme.s2
                Item {
                    width: parent.width; height: Theme.control
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "New session"; font.pixelSize: Theme.fsDisplay }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        Button { compact: true; icon: "=audiomixer"; text: "demo session"; tip: "open a mixed sample session"; onClicked: s.app.create({ demo: true, name: "Demo" }) }
                        Button { compact: true; icon: "folder-open"; text: "open"; tip: "open audio or a session (Ctrl+O)"; onClicked: s.app.chooseOpen() }
                    }
                }
                Flow {
                    id: kf
                    width: parent.width; spacing: Theme.s2
                    readonly property int n: Math.max(2, Math.min(5, Math.floor((width + spacing) / Theme.px(150))))
                    Repeater {
                        model: s.kinds.length
                        delegate: Rectangle {
                            id: kd
                            required property int index
                            readonly property var k: s.kinds[index]
                            readonly property bool on: s.kind === index
                            width: Math.floor((kf.width - (kf.n - 1) * kf.spacing) / kf.n) ; height: Theme.px(104)
                            radius: Theme.rounding
                            color: on ? Theme.selBg : ka.containsMouse ? Theme.hoverBg : Theme.inner
                            border.width: on ? Theme.selOutline : 1; border.color: on ? Theme.primary : Theme.hair
                            Accessible.role: Accessible.Button; Accessible.name: k.name; Accessible.onPressAction: s.kind = index
                            Icon { x: Theme.s3; y: Theme.s3; name: kd.k.icon; size: Theme.px(22); color: kd.on ? Theme.primary : Theme.textBody }
                            Column { x: Theme.s3; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(10); width: parent.width - 2 * x; Txt { width: parent.width; elide: Text.ElideRight; text: kd.k.name; font.weight: Theme.wStrong } Txt { width: parent.width; elide: Text.ElideRight; text: kd.k.sub; color: Theme.textMuted; font.pixelSize: Theme.fsCaption } }
                            MouseArea { id: ka; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { s.kind = kd.index; s.asked = true } onDoubleClicked: s.begin() }
                            KeyTarget { onGo: { s.kind = kd.index; s.asked = true } }
                        }
                    }
                }
            }
            Column {
                id: recents
                width: parent.width; spacing: Theme.s3
                readonly property string q: find.text.trim().toLowerCase()
                readonly property var files: s.app.recent.filter(p => !q.length || s.app.fileName(p).toLowerCase().indexOf(q) >= 0)
                Item {
                    width: parent.width; height: Theme.px(28)
                    Title { anchors.verticalCenter: parent.verticalCenter; text: "Recent" }
                    Field { id: find; visible: s.app.recent.length > 0; anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Filter files"; Accessible.name: placeholder; onEscaped: { text = ""; s.app.back(true) } }
                }
                Txt { visible: s.app.recent.length > 0 && !recents.files.length; text: "No matching files"; color: Theme.textMuted }
                Hollow {
                    visible: !s.app.recent.length
                    icon: "=audiowave"
                    text: "Audio files and sessions you open or save appear here. Open or drop a file to edit it."
                    Button { icon: "folder-open"; text: "open"; tip: "open audio or a session (Ctrl+O)"; onClicked: s.app.chooseOpen() }
                }
                Repeater {
                    model: recents.files.length
                    delegate: Rectangle {
                        id: rf
                        required property int index
                        readonly property string p: recents.files[index] || ""
                        width: recents.width; height: Theme.px(58)
                        radius: Theme.rControl
                        color: fa.containsMouse || fh.hovered ? Theme.hoverBg : Theme.inner
                        Accessible.role: Accessible.Button; Accessible.name: s.app.fileName(p); Accessible.onPressAction: s.app.openPath(p)
                        HoverHandler { id: fh }
                        Icon { x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: /\.scraft$/i.test(rf.p) ? "rows" : "file-audio"; size: Theme.px(18); color: Theme.textMuted }
                        Column { x: Theme.px(44); anchors.verticalCenter: parent.verticalCenter; width: Math.min(Theme.px(260), parent.width * 0.42); Txt { width: parent.width; elide: Text.ElideMiddle; text: s.app.fileName(rf.p).replace(/\.scraft$/i, ""); textFormat: Text.PlainText; font.weight: Theme.wStrong } Txt { width: parent.width; elide: Text.ElideMiddle; text: s.app.short(s.app.folderOf(rf.p)); textFormat: Text.PlainText; color: Theme.textFaint; font.pixelSize: Theme.fsCaption } }
                        Image { x: Theme.px(44) + Math.min(Theme.px(260), parent.width * 0.42) + Theme.s4; width: parent.width - x - Theme.px(44); height: Theme.px(40); anchors.verticalCenter: parent.verticalCenter; source: Os.exists(s.app.posterOf(rf.p)) ? "file://" + s.app.posterOf(rf.p) : ""; cache: false; asynchronous: true; opacity: 0.85 }
                        MouseArea { id: fa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.app.openPath(rf.p) }
                        KeyTarget { onGo: s.app.openPath(rf.p) }
                        SmallButton { visible: fh.hovered; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; icon: "app-window"; tip: "open in new window"; onClicked: s.app.engine.openAnother(rf.p) }
                    }
                }
            }
        }
    }
    Item {
        id: pane
        visible: s.roomy || s.asked
        anchors.right: parent.right
        width: Theme.px(280); height: parent.height
        Rectangle { width: 1; height: parent.height; color: Theme.line }
        Column {
            x: Theme.s4; y: Theme.s4; width: parent.width - 2 * x
            spacing: Theme.s2
            component Name: Txt { color: Theme.textMuted; font.pixelSize: Theme.fsSmall; topPadding: Theme.px(6) }
            component Pick: Drop { anchors.verticalCenter: undefined; width: parent.width; implicitWidth: 0; implicitHeight: Theme.px(30); searchable: false }
            Title { height: Theme.px(28); verticalAlignment: Text.AlignVCenter; text: "Session settings"; font.pixelSize: Theme.fsLarge }
            Name { text: "Name" }
            Field { width: parent.width; implicitHeight: Theme.px(30); placeholder: "Untitled"; Accessible.name: "Session name"; input.onTextEdited: s.name = text; onAccepted: s.begin(); onEscaped: s.app.back(true) }
            Name { text: "Sample rate" }
            Pick { readonly property var all: [44100, 48000, 88200, 96000]; options: all.map(r => r / 1000 + " kHz"); current: s.rate / 1000 + " kHz"; onPicked: (i) => s.rate = all[i] }
            Name { text: "Bit depth" }
            Pick { readonly property var all: [[16, "16-bit"], [24, "24-bit"], [32, "32-bit float"]]; options: all.map(r => r[1]); current: (all.find(r => r[0] === s.depth) || all[1])[1]; onPicked: (i) => s.depth = all[i][0] }
        }
        Row {
            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
            x: Theme.s4; width: parent.width - 2 * x
            spacing: Theme.s2
            Button { visible: !s.roomy; width: (parent.width - Theme.s2) * 0.4; text: "close"; onClicked: s.asked = false }
            Button { width: s.roomy ? parent.width : (parent.width - Theme.s2) * 0.6; kind: "primary"; text: "create"; onClicked: s.begin() }
        }
    }
}
