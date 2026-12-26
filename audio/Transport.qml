import QtQuick
import Shade
import ShadeOffice

// Where the playhead is, large; playing and recording; what is selected; how loud it is.
Rectangle {
    id: t
    required property var app
    required property var line
    height: Theme.px(62)
    radius: Theme.rounding
    color: Qt.rgba(0, 0, 0, 0.2)
    border.width: 1; border.color: Theme.hair
    readonly property bool roomy: width > Theme.px(1080)
    // the time, typed over
    Item {
        id: time
        x: Theme.s3; width: Math.max(Theme.px(176), tm.implicitWidth + Theme.px(30)); height: parent.height
        Txt { id: tm; visible: !typed.visible; anchors.verticalCenter: parent.verticalCenter; text: t.app.fmt(t.app.now); font.pixelSize: Theme.fs(26); font.weight: Theme.wHeavy; font.features: ({ "tnum": 1 }); color: t.app.recording ? Theme.red : Theme.textPrimary }
        MouseArea { id: ta; anchors.fill: tm; hoverEnabled: true; cursorShape: Qt.IBeamCursor; onClicked: typed.start() }
        Tip { target: ta; text: "Playhead position" }
        Field { id: typed; visible: false; anchors.verticalCenter: parent.verticalCenter; width: parent.width - Theme.px(30); Accessible.name: "Playhead position"
            function start() { text = t.app.fmt(t.app.now); visible = true; input.forceActiveFocus(); input.selectAll() }
            function shut() { visible = false; t.app.back(true) }
            input.onActiveFocusChanged: if (!input.activeFocus) visible = false
            onAccepted: { const v = t.app.readTime(text, t.app.now); shut(); if (!isNaN(v)) { t.app.seek(v); t.line.show(v) } }
            onEscaped: shut() }
        SmallButton { id: how; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "=audiotimeformat"; tip: "time format"; onClicked: t.app.menuAt(how, 0, -Theme.px(12) - t.app.formats.length * Theme.px(28), t.app.formats.map(f => ({ text: f.text, icon: t.app.format === f.value ? "check" : "", run: () => t.app.format = f.value }))) }
    }
    Row {
        id: keys
        anchors.left: time.right; anchors.leftMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(3)
        IconButton { icon: "skip-back"; tip: "go to start (Home)"; onClicked: { t.app.seek(0); t.line.scrollTo(0) } }
        IconButton { icon: t.app.playing && !t.app.recording ? "stop" : "play"; kind: "primary"; tip: t.app.playing ? "stop (Space)" : "play (Space)"; onClicked: t.app.toggle() }
        IconButton { icon: "record"; fg: Theme.red; checked: t.app.recording; tip: t.app.recording ? "stop recording (Shift+Space)" : t.app.ranged ? "punch record over selection (Shift+Space)" : "record (Shift+Space)"; onClicked: t.app.record() }
        IconButton { icon: "skip-forward"; tip: "go to end (End)"; onClicked: { t.app.seek(t.app.song.end); t.line.show(t.app.song.end) } }
        Item { width: Theme.px(4); height: 1 }
        IconButton { icon: "repeat"; checked: t.app.sel.loop === true; tip: "loop playback (L)"; onClicked: t.app.run("options.loop_playback") }
        IconButton { id: tempo; icon: "=audiometronome"; checked: t.app.sel.click === true; tip: "metronome. Right-click: tempo"; onClicked: t.app.run("options.click")
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: t.app.rename(String(+t.app.bpm.toFixed(2)), (s) => { const v = Number(s.replace(",", ".")); if (v >= 5 && v <= 999) t.app.run("event.tempo", { bpm: v }); else t.app.say("The tempo must be 5 to 999 BPM", "warn") }) } }
    }
    // the selection
    Row {
        id: range
        visible: t.width > Theme.px(970)
        anchors.left: keys.right; anchors.leftMargin: Theme.px(22); anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        readonly property var s: t.line.range
        component Time: Column {
            id: c
            property string name
            property real at: 0
            signal typed(real v)
            spacing: Theme.px(3)
            Txt { text: c.name; color: Theme.textFaint; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong; anchors.horizontalCenter: parent.horizontalCenter }
            ValueBox { width: Theme.px(92); size: Theme.fsSmall; name: "selection " + c.name.toLowerCase(); text: t.app.fmt(c.at); onTyped: (n, w) => { const v = t.app.readTime(w, c.at); if (!isNaN(v)) c.typed(v) } }
        }
        Time { name: "Start"; at: range.s.start; onTyped: (v) => t.app.select(t.app.range(v, Math.max(v, range.s.end))) }
        Time { name: "End"; at: range.s.end; onTyped: (v) => t.app.select(t.app.range(Math.min(v, range.s.start), v)) }
        Time { name: "Duration"; at: range.s.end - range.s.start; onTyped: (v) => t.app.select(t.app.range(range.s.start, range.s.start + v)) }
    }
    // how loud
    Item {
        id: loud
        visible: t.roomy
        anchors.right: bar.left; anchors.rightMargin: Theme.s4; anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(104); height: Theme.px(38)
        readonly property var l: t.app.meters.loudness || ({})
        Txt { id: lv; anchors.right: parent.right; text: (loud.l.integrated === null || loud.l.integrated === undefined ? "−∞" : t.app.dB(loud.l.integrated).replace("+", "")) + " LUFS"; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsBody }
        Txt { anchors.right: parent.right; anchors.bottom: parent.bottom; text: "Integrated"; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
        MouseArea { id: la; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: t.app.engine.ask("loudness.reset") }
        Tip { target: la; text: "Integrated loudness. Click to reset" }
    }
    LevelBar { id: bar; app: t.app; anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; width: Math.max(Theme.px(180), Math.min(Theme.px(420), t.width - (range.visible ? range.x + range.width : keys.x + keys.width) - (loud.visible ? Theme.px(136) : 0) - Theme.px(36))); height: Theme.px(46) }
}
