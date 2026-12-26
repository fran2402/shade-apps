import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The layers one after another, as the pictures of an animation. The lowest comes first.
PanelPage {
    id: page
    required property var app
    readonly property var motion: app.doc.moving || ({ fps: 8, stays: false, holds: {}, frame: null })
    readonly property var frames: app.layers.filter(l => !l.deep).slice().reverse()
    readonly property int shownAt: frames.findIndex(f => f.id === motion.frame)
    property bool playing: false
    property int part: 100
    function hold(f) { return Math.max(1, Number((motion.holds || {})[f.id]) || 1) }
    function show(i) { app.engine.ask("frame", i < 0 || !frames[i] ? {} : { id: frames[i].id }) }
    function time(p) { app.ask("timing", Object.assign({ fps: motion.fps, stays: motion.stays, holds: motion.holds || {} }, p)) }
    // what is shown again when the page is left
    Component.onDestruction: if (motion.frame !== null) app.engine.ask("frame", {})
    Timer {
        running: page.playing && page.frames.length > 1
        repeat: true
        interval: Math.max(16, 1000 / page.motion.fps * (page.shownAt >= 0 ? page.hold(page.frames[page.shownAt]) : 1))
        onTriggered: page.show((page.shownAt + 1) % page.frames.length)
    }
    Part {
        icon: "=paneltimeline"
        text: "Timeline"
        context: page.frames.length + (page.frames.length === 1 ? " frame" : " frames")
        Txt { width: parent.width; wrapMode: Text.Wrap; text: page.frames.length < 2 ? "Each layer is a frame. Add layers, or import a video." : "Each layer is a frame, from bottom to top. Duration sets how many frames it is held."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Row {
            visible: page.frames.length > 1
            spacing: Theme.s2
            Button { compact: true; kind: page.playing ? "plain" : "primary"; icon: page.playing ? "pause" : "play"; text: page.playing ? "pause" : "play"; onClicked: page.playing = !page.playing }
            Button { compact: true; icon: "=panellayers"; text: "All Layers"; tip: "Show All Layers"; enabled: page.motion.frame !== null; onClicked: { page.playing = false; page.show(-1) } }
        }
        Repeater {
            model: page.frames.length
            delegate: Rectangle {
                id: f
                required property int index
                readonly property var m: page.frames[index] || ({ id: 0, name: "" })
                readonly property bool on: page.shownAt === index
                width: parent.width; height: Theme.px(40)
                radius: Theme.rControl
                color: on ? Theme.selBg : area.containsMouse ? Theme.inner : "transparent"
                Accessible.role: Accessible.ListItem
                Accessible.name: "Frame " + (index + 1) + ": " + m.name
                MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { page.playing = false; page.show(f.index) } }
                KeyTarget { onGo: { page.playing = false; page.show(f.index) } }
                Txt { id: nr; x: Theme.px(6); width: Theme.px(20); anchors.verticalCenter: parent.verticalCenter; text: String(f.index + 1); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Rectangle {
                    id: pic
                    x: Theme.px(28); anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(32); height: width; radius: Theme.px(3); color: Qt.rgba(1, 1, 1, 0.14); border.width: 1; border.color: Theme.hair
                    Shot { anchors.fill: parent; anchors.margins: Theme.px(2); office: page.app.engine; key: "thumb:f" + f.m.id; arg: ({ id: f.m.id, size: Math.round(Theme.px(28) * Screen.devicePixelRatio) }) }
                }
                Txt { anchors.left: pic.right; anchors.leftMargin: Theme.s2; anchors.right: beats.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: f.m.name; font.pixelSize: Theme.fsSmall }
                NumBox { id: beats; anchors.right: parent.right; anchors.rightMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(84); name: "Duration"; value: String(page.hold(f.m)); onTyped: (v) => { const h = Object.assign({}, page.motion.holds || {}); h[f.m.id] = Math.max(1, Math.min(600, Math.round(v))); page.time({ holds: h }) } }
            }
        }
        SlideLine { visible: page.frames.length > 1; name: "Frames per second"; nameW: Theme.px(110); from: 1; to: 60; resetTo: 8; value: page.motion.fps; onDone: (v) => page.time({ fps: Math.round(v) }) }
        SwitchLine { visible: page.frames.length > 1; name: "Keep previous frames visible"; on: page.motion.stays === true; onToggled: (v) => page.time({ stays: v }) }
    }
    Part {
        visible: page.frames.length > 1
        icon: "gif"
        text: "Export Animated GIF"
        SlideLine { name: "Size"; from: 10; to: 100; step: 5; resetTo: 100; value: page.part; format: (v) => Math.round(v) + "%"; onMoved: (v) => page.part = v }
        Item {
            width: parent.width; height: Theme.control
            Txt { anchors.verticalCenter: parent.verticalCenter; color: Theme.textFaint; font.pixelSize: Theme.fsSmall; text: Math.round(page.app.doc.w * page.part / 100) + " × " + Math.round(page.app.doc.h * page.part / 100) + " px, " + (page.frames.reduce((n, f) => n + page.hold(f), 0) / page.motion.fps).toFixed(1) + " s" }
            Button { anchors.right: parent.right; compact: true; kind: "primary"; icon: "export"; text: "Export…"; onClicked: page.app.exportMotion(page.part / 100) }
        }
    }
    Part {
        icon: "film-slate"
        text: "Import Video"
        Choices { list: true; columns: 1; model: [{ text: "Video Frames to Layers…", icon: "folder-open" }]; onPicked: page.app.mergeVideo() }
    }
}
