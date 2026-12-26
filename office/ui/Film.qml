import QtQuick
import QtQuick.Effects
import Shade
import ShadeOffice

// A strip of frames the engine made, standing still at its first and played through while `play` is
// on: how an effect or a change of slide really goes. arg: what it is asked for ({ width } is added).
Item {
    id: f
    property var office
    property var arg: ({})
    // in the panel's own colors, not the document's; off where the document's colors are the choice
    property bool shade: true
    property bool accent: true              // (Write: colors as the accent, or in their own hue)
    function hex(c) { return String(Qt.rgba(c.r, c.g, c.b, 1)) }
    readonly property var colors: ({ ground: hex(Theme.solidRaised), ink: hex(Theme.textPrimary), accent: accent ? hex(Theme.primary) : null, hues: Theme.accents.map(hex) })
    readonly property var ask: Object.assign({ what: "try", width: px }, shade ? { shade: colors } : {}, arg)
    property int frames: 18
    property bool play: false
    property int at: -1                     // the frame shown; -1: the still one
    // (the engine is asked for whole pixels, the same whatever the panel's width)
    readonly property int px: Theme.px(88) * 2
    clip: true
    // rounded as the tile it lies in
    layer.enabled: true
    layer.effect: MultiEffect { maskEnabled: true; maskSource: cut; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
    Item { id: cut; anchors.fill: parent; layer.enabled: true; visible: false; Rectangle { anchors.fill: parent; radius: Theme.rControl } }
    Shot {
        id: s
        office: f.office
        key: "try:" + JSON.stringify(f.ask)
        arg: f.ask
        width: f.width * (f.arg.strip ? f.frames + 1 : 1)
        height: f.height
        // (the last frame stays a moment before it goes again)
        x: -Math.min(f.frames, f.at + 1) * f.width
        opacity: ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
    Timer { interval: 45; repeat: true; running: f.play && s.ready && !!f.arg.strip; onTriggered: f.at = f.at >= f.frames + 6 ? 0 : f.at + 1; onRunningChanged: if (!running) f.at = -1 }
}
