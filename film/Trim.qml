import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// A cut looked at closely: the last picture before it and the first after it. Pulling one of them
// trims that side, pulling the line between them moves the cut.
Item {
    id: t
    required property var app
    property var edit: null                    // what the engine says of the cut
    readonly property bool sound: edit !== null && !(edit.outgoing || edit.incoming || ({ video: true })).video
    readonly property string kind: edit ? String(edit.kind) : "roll"
    signal done()
    function read() { app.look("trim.monitor", {}, (v) => { if (t) { t.edit = v && v.active ? v : null; if (!t.edit) t.done() } }) }
    function by(n) { if (n) app.run("trim.nudge", { frames: n }, read) }
    function pick(side) { const s = side === "out" ? edit.outgoing : side === "in" ? edit.incoming : edit.outgoing || edit.incoming; if (s) app.run("trim.selectEditPoint", { clip: s.clip, edge: side === "in" || side === "roll" && !edit.outgoing ? "in" : "out", kind: side === "roll" ? "roll" : "ripple" }, read) }
    // J and L let the cut run, faster each time; K leaves it where it is
    property real speed: 0
    function run(way) {
        if (!way) { halt(); return }
        if (app.playing) app.stop();
        app.look("trim.shuttle", { direction: way > 0 ? "forward" : "reverse", clock: Date.now() / 1000 }, (v) => { if (!t) return; t.speed = v.speed; if (!v.speed) t.halt() });
    }
    function halt() { if (!speed) return; speed = 0; app.run("trim.shuttleStop", { clock: Date.now() / 1000 }, read) }
    property int gone: 0                    // frames it has run
    property bool asked: false
    onSpeedChanged: if (!speed) { gone = 0; asked = false }
    Timer { interval: 60; repeat: true; running: t.speed !== 0; onTriggered: { if (t.asked) return; t.asked = true; t.app.look("trim.tick", { clock: Date.now() / 1000 }, (v) => { if (!t) return; t.asked = false; const d = v && v.dynamic; if (!d) { t.speed = 0; return } t.gone = d.offsetFrames; t.read(); if (d.atLimit) t.halt() }) } }
    Connections { target: t.app; function onPull(way) { t.run(way) } }
    Component.onDestruction: if (speed) app.run("trim.shuttleStop", { clock: Date.now() / 1000 })
    function hear() { const a = app, at = edit.editTime; if (a.playing) { a.stop(); return } a.play("program", 1, { at: Math.max(0, at - a.second), from: Math.max(0, at - a.second), to: Math.min(a.seq.end, at + a.second), loop: true }) }
    Component.onCompleted: read()
    readonly property var watched: app.seq
    readonly property string points: JSON.stringify(app.sel.edits)
    onWatchedChanged: read()
    onPointsChanged: read()
    Rectangle { anchors.fill: parent; radius: Theme.rounding; color: Theme.base }
    Row {
        id: two
        x: Theme.s3; y: Theme.s3
        width: parent.width - 2 * x; height: parent.height - y - foot.height - Theme.s2
        spacing: Theme.s2
        component Side: Item {
            id: s
            property var c: null
            property string edge: "out"
            readonly property bool on: t.kind === "roll" || t.kind.toLowerCase().indexOf("trim") >= 0 && t.edit && t.edit.edge === edge || t.kind === "ripple" && t.edit && t.edit.edge === edge
            width: (two.width - two.spacing) / 2; height: two.height
            property real pulled: 0
            readonly property alias pic: box
            Rectangle {
                id: box
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property real r: t.app.seq ? t.app.seq.w / t.app.seq.h : 16 / 9
                width: Math.min(parent.width, (parent.height - Theme.px(42)) * r); height: width / r
                y: (parent.height - Theme.px(42) - height) / 2
                radius: Theme.px(3); color: "black"
                Shot { visible: s.c !== null && s.c.video === true; anchors.fill: parent; office: t.app.engine; key: visible ? "trim-" + s.edge : ""; arg: ({ draw: "clip", clip: s.c ? s.c.clip : 0, t: s.c ? s.c.time : 0, h: Math.round(Math.min(1080, box.height * Screen.devicePixelRatio)) }) }
                Wave { visible: s.c !== null && !s.c.video; anchors.fill: parent; anchors.margins: Theme.s3; office: visible ? t.app.engine : null; item: visible ? s.c.item : 0; from: s.c ? s.c.mediaTime / t.app.second - (s.edge === "out" ? 1 : 0) : 0; span: 1; color: t.app.kindInk("audio") }
                Txt { visible: s.c === null; anchors.centerIn: parent; text: "No clip"; color: Theme.textFaint }
                Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: s.on && s.c ? Theme.selOutline : 1; border.color: s.on && s.c ? Theme.primary : Theme.hair }
                MouseArea {
                    anchors.fill: parent
                    enabled: s.c !== null; preventStealing: true; cursorShape: Qt.SizeHorCursor
                    property real x0
                    onPressed: (e) => { x0 = e.x; s.pulled = 0; t.pick(s.edge) }
                    onPositionChanged: (e) => s.pulled = Math.round((e.x - x0) / Theme.px(8))
                    onReleased: { const n = s.pulled; s.pulled = 0; t.by(n) }
                }
                Rectangle { visible: s.pulled !== 0; anchors.centerIn: parent; width: pt.width + Theme.s4; height: Theme.px(28); radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.7); Txt { id: pt; anchors.centerIn: parent; color: "white"; font.weight: Theme.wStrong; text: (s.pulled > 0 ? "+" : "−") + Math.abs(s.pulled) + (Math.abs(s.pulled) === 1 ? " frame" : " frames") } }
            }
            Txt { id: nm; y: box.y + box.height + Theme.px(5); anchors.horizontalCenter: box.horizontalCenter; width: Math.min(implicitWidth, box.width); elide: Text.ElideMiddle; textFormat: Text.PlainText; text: s.c ? s.c.name : ""; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            Txt { anchors.top: nm.bottom; anchors.horizontalCenter: box.horizontalCenter; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; text: s.c ? (s.edge === "out" ? "Ends at " : "Begins at ") + t.app.tc(s.c.mediaTime, { fd: t.app.fd, base: t.app.seq.base, startFrame: 0, drop: false }) : "" }
        }
        Side { id: left; edge: "out"; c: t.edit ? t.edit.outgoing : null }
        Side { edge: "in"; c: t.edit ? t.edit.incoming : null }
    }
    // the cut itself
    Rectangle {
        id: line
        property int pulled: 0
        visible: t.edit !== null && t.edit.outgoing !== null && t.edit.incoming !== null
        anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: pulled * Theme.px(8)
        y: two.y + left.pic.y; width: Theme.px(3); height: left.pic.height; radius: 1
        color: t.kind === "roll" || la.containsMouse ? Theme.primary : Theme.textFaint
        Accessible.role: Accessible.Slider; Accessible.name: "Edit point"
        MouseArea {
            id: la
            anchors.fill: parent; anchors.leftMargin: -Theme.px(8); anchors.rightMargin: -Theme.px(8)
            hoverEnabled: true; preventStealing: true; cursorShape: Qt.SplitHCursor
            property real x0
            onPressed: (e) => { x0 = mapToItem(t, e.x, 0).x; t.pick("roll") }
            onPositionChanged: (e) => { if (pressed) line.pulled = Math.round((mapToItem(t, e.x, 0).x - x0) / Theme.px(8)) }
            onReleased: { const n = line.pulled; line.pulled = 0; t.by(n) }
        }
        Tip { target: la; text: "Drag to move the cut" }
    }
    Row {
        id: foot
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2; anchors.horizontalCenter: parent.horizontalCenter
        height: Theme.px(28); spacing: Theme.px(4)
        readonly property int many: t.edit ? t.edit.largeTrimOffset || 5 : 5
        Seg { implicitHeight: Theme.px(28); model: [{ text: "outgoing" }, { text: "cut" }, { text: "incoming" }]; currentIndex: t.kind === "roll" ? 1 : t.edit && t.edit.edge === "in" ? 2 : 0; onActivated: (i) => t.pick(["out", "roll", "in"][i]) }
        Item { width: Theme.s2; height: 1 }
        Button { compact: true; height: parent.height; text: "−" + foot.many; tip: t.app.tipOf("trim back", "trim.backwardMany"); onClicked: t.by(-foot.many) }
        Button { compact: true; height: parent.height; text: "−1"; tip: t.app.tipOf("trim back 1 frame", "trim.backward"); onClicked: t.by(-1) }
        Button { compact: true; height: parent.height; kind: "primary"; icon: t.app.playing ? "pause" : "repeat"; tip: "loop playback around cut"; onClicked: t.hear() }
        Button { compact: true; height: parent.height; text: "+1"; tip: t.app.tipOf("trim forward 1 frame", "trim.forward"); onClicked: t.by(1) }
        Button { compact: true; height: parent.height; text: "+" + foot.many; tip: t.app.tipOf("trim forward", "trim.forwardMany"); onClicked: t.by(foot.many) }
        Item { width: Theme.s2; height: 1 }
        Button { compact: true; height: parent.height; kind: t.speed < 0 ? "primary" : "plain"; icon: "rewind"; tip: "trim in reverse (J). Press again to speed up"; onClicked: t.run(-1) }
        Button { compact: true; height: parent.height; enabled: t.speed !== 0; text: t.speed !== 0 ? (t.gone > 0 ? "+" : t.gone < 0 ? "−" : "") + Math.abs(t.gone) : "here"; tip: "stop trimming (K)"; onClicked: t.halt() }
        Button { compact: true; height: parent.height; kind: t.speed > 0 ? "primary" : "plain"; icon: "fast-forward"; tip: "trim forward (L). Press again to speed up"; onClicked: t.run(1) }
        Item { width: Theme.s2; height: 1 }
        Button { compact: true; height: parent.height; icon: "magic-wand"; text: "fade"; tip: "apply default transition"; onClicked: { const s = t.edit.outgoing || t.edit.incoming; t.app.run(t.sound ? "sequence.applyAudioTransition" : "sequence.applyVideoTransition", { clip: s.clip, edge: t.edit.outgoing ? "out" : "in" }) } }
        Button { compact: true; height: parent.height; text: "done"; onClicked: t.done() }
    }
}
