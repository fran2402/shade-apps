import QtQuick
import Shade
import ShadeOffice

// One track in the mixer: left to right, its level beside its meter, muted, alone, armed.
Item {
    id: f
    required property var app
    property var t: ({ id: 0, name: "", kind: "audio", volume: 0, pan: [0], channels: 1, inserts: [], mute: false, solo: false, arm: false })
    readonly property color ink: app.trackInk(t)
    readonly property var level: app.meters.tracks[t.id] || [0, 0]
    readonly property real cut: (app.meters.reduction || {})[t.id] || 0
    property real held: NaN
    readonly property real db: isNaN(held) ? t.volume : held
    function yOf(d) { return (1 - app.faderPos(d)) * (track.height - knob.height) }
    function dbAt(y) { return app.faderDb(1 - Math.max(0, Math.min(1, y / (track.height - knob.height)))) }
    width: Theme.px(68)
    Rectangle { anchors.fill: parent; anchors.margins: Theme.px(1); radius: Theme.rControl; color: f.app.chosenTracks.has(f.t.id) ? Theme.selBg : Theme.soft(Theme.textPrimary, 0.03) }
    Rectangle { x: Theme.px(8); width: parent.width - 2 * x; y: Theme.px(2); height: Theme.px(2); radius: 1; color: f.ink }
    Txt { id: nm; y: Theme.px(8); anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, f.width - Theme.px(8)); elide: Text.ElideRight; text: f.t.name; textFormat: Text.PlainText; font.weight: Theme.wStrong; font.pixelSize: Theme.fsCaption }
    MouseArea { anchors.left: parent.left; anchors.right: parent.right; height: nm.y + nm.height + Theme.px(4); hoverEnabled: true; id: na; cursorShape: Qt.PointingHandCursor; onClicked: f.app.select({ tracks: [f.t.id] }); onDoubleClicked: f.app.rename(f.t.name, (n) => f.app.run("track.rename", { track: f.t.id, name: n })) }
    Tip { target: na; text: f.t.name }
    // left to right: a stereo track has one for each side
    Column {
        id: pans
        y: Theme.px(28); x: Theme.px(8); width: parent.width - 2 * x
        height: Theme.px(28)
        spacing: Theme.px(2)
        Repeater {
            model: f.t.kind === "master" ? 0 : f.t.pan.length
            delegate: Item {
                id: pan
                required property int index
                width: parent.width; height: Theme.px(13)
                property real held: NaN
                readonly property real v: isNaN(held) ? f.t.pan[index] || 0 : held
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(3); radius: 1; color: Theme.inner }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; x: parent.width / 2 + Math.min(0, pan.v) * parent.width / 2; width: Math.abs(pan.v) * parent.width / 2; height: Theme.px(3); color: f.ink }
                Rectangle { x: (pan.v + 1) / 2 * (parent.width - width); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(5); height: Theme.px(11); radius: Theme.px(2); color: Theme.textPrimary }
                Accessible.role: Accessible.Slider; Accessible.name: f.t.name + " pan"
                MouseArea {
                    id: pa
                    anchors.fill: parent
                    hoverEnabled: true; preventStealing: true; cursorShape: Qt.SizeHorCursor
                    function at(e) { const v = Math.round((e.x / pan.width * 2 - 1) * 100) / 100; return Math.max(-1, Math.min(1, Math.abs(v) < 0.05 ? 0 : v)) }
                    function put(last) { f.app.live("mix.pan", { tracks: [f.t.id], pan: pan.held, index: pan.index }, last) }
                    onPositionChanged: (e) => { if (pressed) { pan.held = at(e); put(false) } }
                    onReleased: if (!isNaN(pan.held)) { put(true); pe.restart() }
                    onDoubleClicked: { pan.held = 0; put(true); pe.restart() }
                }
                Timer { id: pe; interval: 250; onTriggered: if (!pa.pressed) pan.held = NaN }
                Tip { target: pa; text: "Pan " + f.app.panText(pan.v) }
            }
        }
    }
    Item {
        id: track
        anchors.top: pans.bottom; anchors.topMargin: Theme.px(6); anchors.bottom: box.top; anchors.bottomMargin: Theme.px(6)
        width: parent.width
        // how loud, and how much a compressor takes off
        Row {
            id: ms
            x: Theme.px(10); height: parent.height; spacing: Theme.px(2)
            Repeater { model: f.t.channels > 1 ? 2 : 1; delegate: Rectangle { required property int index; width: f.t.channels > 1 ? Theme.px(5) : Theme.px(12); height: track.height; radius: Theme.px(2); color: Qt.rgba(0, 0, 0, 0.3); readonly property real v: f.app.meterPos(f.level[index]); Item { anchors.bottom: parent.bottom; width: parent.width; height: Math.round(parent.height * parent.v); clip: true; Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: track.height; radius: Theme.px(2); gradient: Gradient { GradientStop { position: 0; color: Theme.red } GradientStop { position: 0.08; color: Theme.yellow } GradientStop { position: 0.3; color: Theme.green } } } } } }
            Rectangle { visible: f.cut > 0.05; width: Theme.px(3); height: Math.min(track.height, track.height * f.cut / 24); radius: 1; color: Theme.orange }
        }
        Rectangle { x: Theme.px(44); width: Theme.px(3); height: parent.height; radius: 1; color: Theme.inner }
        Repeater { model: [12, 6, 0, -6, -12, -24, -48]; delegate: Rectangle { required property int modelData; x: Theme.px(36); width: modelData === 0 ? Theme.px(19) : Theme.px(6); height: 1; y: Math.round(f.yOf(modelData) + knob.height / 2); color: modelData === 0 ? Theme.textMuted : Theme.line } }
        Rectangle { id: knob; x: Theme.px(36); width: Theme.px(19); height: Theme.px(28); y: f.yOf(f.db); radius: Theme.px(4); color: va.pressed || va.containsMouse ? Theme.textPrimary : Theme.textBody; Rectangle { anchors.centerIn: parent; width: parent.width - Theme.px(6); height: Theme.px(2); color: Theme.base } }
        MouseArea {
            id: va
            property real off
            x: Theme.px(32); width: Theme.px(28); height: parent.height
            hoverEnabled: true; preventStealing: true; cursorShape: Qt.SizeVerCursor
            Accessible.role: Accessible.Slider; Accessible.name: f.t.name + " volume"
            function put(last) { f.app.live("mix.volume", { tracks: [f.t.id], db: f.held }, last) }
            onPressed: (e) => off = e.y >= knob.y && e.y <= knob.y + knob.height ? e.y - knob.y : knob.height / 2
            onPositionChanged: (e) => { if (pressed) { f.held = f.dbAt(e.y - off); put(false) } }
            onReleased: if (!isNaN(f.held)) { put(true); ve.restart() }
            onDoubleClicked: { f.held = 0; put(true); ve.restart() }
        }
        Timer { id: ve; interval: 250; onTriggered: if (!va.pressed) f.held = NaN }
    }
    ValueBox { id: box; anchors.bottom: keys.top; anchors.bottomMargin: Theme.px(4); anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(54); implicitWidth: 0; size: Theme.fsCaption; name: f.t.name + " volume"; text: f.app.dB(f.db); onTyped: (n) => { if (n.length) f.app.run("mix.volume", { tracks: [f.t.id], db: Math.max(-144, Math.min(12, n[0])) }) } }
    Row {
        id: keys
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(4); anchors.horizontalCenter: parent.horizontalCenter
        SmallButton { icon: f.t.mute ? "speaker-x" : "speaker-high"; on: f.t.mute === true; tip: f.t.mute ? "unmute" : "mute"; onClicked: f.app.run("mix.mute", { tracks: [f.t.id], value: !f.t.mute }) }
        SmallButton { visible: f.t.kind !== "master"; icon: "headphones"; on: f.t.solo === true; tip: "solo"; onClicked: f.app.run("mix.solo", { tracks: [f.t.id], value: !f.t.solo }) }
    }
}
