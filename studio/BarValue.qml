import QtQuick
import Shade

// A value in the options bar: its name and the number. Click the number to type; drag over the name to
// change it, as Photoshop does. moved(value, last).
Row {
    id: v
    property string name
    property string unit
    property real value: 0
    property bool known: true               // false: it has none yet, or several differ
    property real from: 0
    property real to: 100
    property real step: 1
    property real boxW: Theme.px(52)
    signal moved(real value, bool last)
    readonly property int places: step >= 1 ? 0 : step >= 0.1 ? 1 : 2
    function held(n) { return Math.max(from, Math.min(to, Number(n.toFixed(places)))) }
    height: Theme.px(28)
    spacing: Theme.px(5)
    opacity: enabled ? 1 : 0.4
    Txt {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        text: Theme.cap(v.name)
        color: rub.containsMouse || rub.pressed ? Theme.textPrimary : Theme.textMuted
        font.pixelSize: Theme.fsSmall
        MouseArea {
            id: rub
            property real at
            property real was
            anchors.fill: parent; anchors.margins: -Theme.px(4)
            hoverEnabled: true
            preventStealing: true
            enabled: v.known
            cursorShape: Qt.SplitHCursor
            // (large values in larger steps, so that a drag reaches them)
            function now(m) { const span = Math.min(v.to - v.from, Math.max(100, was * 2)); return v.held(was + (m.x - at) * Math.max(v.step, span / 300)) }
            onPressed: (m) => { at = m.x; was = v.value }
            onPositionChanged: (m) => { if (pressed) v.moved(now(m), false) }
            onReleased: (m) => { if (m.x !== at) v.moved(now(m), true) }
        }
    }
    ValueBox {
        anchors.verticalCenter: parent.verticalCenter
        width: v.boxW; height: Theme.px(26)
        size: Theme.fsSmall
        name: v.name
        text: v.known ? Number(v.value.toFixed(v.places)) + v.unit : "–"
        onTyped: (n) => { if (n.length) v.moved(v.held(n[0]), true) }
    }
}
