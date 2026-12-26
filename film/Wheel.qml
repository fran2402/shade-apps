import QtQuick
import Shade
import ShadeOffice

// A tint: the angle is the hue, how far from the middle how much. Shift keeps the hue, a double
// click takes it out.
Item {
    id: w
    property var value: [0, 0]
    property string name
    signal changed(var v, bool last)
    readonly property var at: ma.held || value || [0, 0]
    implicitWidth: Theme.px(92); implicitHeight: width
    height: width
    Canvas {
        id: disc
        anchors.fill: parent
        readonly property real r: width / 2
        onWidthChanged: requestPaint()
        onPaint: {
            const c = getContext("2d");
            c.reset();
            if (r < 4) return;
            for (let a = 0; a < 360; a += 3) { c.beginPath(); c.moveTo(r, r); c.arc(r, r, r - 1, -(a + 4) * Math.PI / 180, -a * Math.PI / 180); c.closePath(); c.fillStyle = String(Qt.hsla(a / 360, 0.6, 0.5, 1)); c.fill() }
            const m = c.createRadialGradient(r, r, 0, r, r, r);
            m.addColorStop(0, String(Theme.solidRaised)); m.addColorStop(1, String(Theme.soft(Theme.solidRaised, 0)));
            c.beginPath(); c.arc(r, r, r, 0, 2 * Math.PI); c.fillStyle = m; c.fill();
        }
    }
    Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 1; border.color: ma.containsMouse ? Theme.textMuted : Theme.line }
    Rectangle { anchors.centerIn: parent; width: Theme.px(3); height: width; radius: width / 2; color: Theme.textFaint }
    Rectangle {
        width: Theme.px(14); height: width; radius: width / 2
        x: w.width / 2 + w.at[0] * (w.width / 2 - Theme.px(4)) - width / 2; y: w.height / 2 - w.at[1] * (w.height / 2 - Theme.px(4)) - height / 2
        color: Theme.textPrimary; border.width: Theme.px(2); border.color: Theme.primary
    }
    Accessible.role: Accessible.Slider
    Accessible.name: w.name
    MouseArea {
        id: ma
        property var held: null
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.CrossCursor
        function put(m, last) {
            const R = w.width / 2 - Theme.px(4);
            let x = (m.x - w.width / 2) / R, y = (w.height / 2 - m.y) / R, d = Math.min(1, Math.hypot(x, y)), a = Math.atan2(y, x);
            if (m.modifiers & Qt.ShiftModifier && Math.hypot(w.value[0], w.value[1]) > 0) a = Math.atan2(w.value[1], w.value[0]);
            held = [Math.cos(a) * d, Math.sin(a) * d];
            w.changed(held, last);
        }
        onPressed: (m) => put(m, false)
        onPositionChanged: (m) => { if (pressed) put(m, false) }
        onReleased: (m) => { put(m, true); held = null }
        onDoubleClicked: { held = null; w.changed([0, 0], true) }
    }
    KeyTarget { onGo: w.changed([0, 0], true) }
}
