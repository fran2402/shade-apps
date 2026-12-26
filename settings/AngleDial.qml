import QtQuick
import Shade
import ShadeSettings

// The gradient edge's angle, as a compass: the ring is stroked with the gradient itself at that
// angle, from the hollow dot (`from` color) to the knob (`to` color); 0° runs left to right and
// angles turn clockwise, as Hyprland reads them. Drag anywhere on it; double-click resets; arrow
// keys step. Beside it, the four quarter turns to pick at once.
Vis {
    id: d
    property real value: 45
    property real step: 5
    property real resetTo: 45
    property color from: Theme.primary
    property color to: Theme.tertiary
    signal done(real v)
    readout: Math.round(value) + "°"
    typed: (n) => { value = ((Math.round(n[0]) % 360) + 360) % 360; done(value) }
    stageH: Theme.px(118)
    Accessible.role: Accessible.Dial

    function norm(a) { a = Math.round(a / step) * step; return ((a % 360) + 360) % 360 }
    function set(a, finish) { a = norm(a); if (a !== value) value = a; if (finish) done(value) }
    Keys.onLeftPressed: set(value - step, true)
    Keys.onRightPressed: set(value + step, true)
    Keys.onDownPressed: set(value - step, true)
    Keys.onUpPressed: set(value + step, true)

    Item {
        id: dial
        width: d.stageH; height: d.stageH
        readonly property real c: width / 2
        readonly property real ring: Theme.px(10)
        readonly property real rr: c - Theme.px(8)
        readonly property real rad: d.value * Math.PI / 180
        Canvas {
            id: cv
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const g = getContext("2d"); g.reset();
                const c = dial.c, r = dial.rr, a = dial.rad;
                // quarter ticks, outside the ring
                g.strokeStyle = Qt.rgba(1, 1, 1, 0.22); g.lineWidth = 1;
                for (let q = 0; q < 4; q++) { const t = q * Math.PI / 2; g.beginPath();
                    g.moveTo(c + Math.cos(t) * (r + dial.ring / 2 + 2), c + Math.sin(t) * (r + dial.ring / 2 + 2));
                    g.lineTo(c + Math.cos(t) * (r + dial.ring / 2 + 6), c + Math.sin(t) * (r + dial.ring / 2 + 6)); g.stroke() }
                const gr = g.createLinearGradient(c - Math.cos(a) * r, c - Math.sin(a) * r, c + Math.cos(a) * r, c + Math.sin(a) * r);
                gr.addColorStop(0, d.from); gr.addColorStop(1, d.to);
                g.beginPath(); g.arc(c, c, r, 0, Math.PI * 2, false);
                g.lineWidth = dial.ring; g.strokeStyle = gr; g.stroke();
                // the direction, faint, through the middle
                g.beginPath(); g.moveTo(c - Math.cos(a) * (r - dial.ring), c - Math.sin(a) * (r - dial.ring));
                g.lineTo(c + Math.cos(a) * (r - dial.ring - 6), c + Math.sin(a) * (r - dial.ring - 6));
                g.strokeStyle = Qt.rgba(1, 1, 1, 0.18); g.lineWidth = Math.max(1, Theme.px(2)); g.stroke();
                g.beginPath(); const ax = c + Math.cos(a) * (r - dial.ring - 2), ay = c + Math.sin(a) * (r - dial.ring - 2);
                g.moveTo(ax, ay); g.lineTo(ax - Math.cos(a - 0.5) * 7, ay - Math.sin(a - 0.5) * 7);
                g.moveTo(ax, ay); g.lineTo(ax - Math.cos(a + 0.5) * 7, ay - Math.sin(a + 0.5) * 7); g.stroke();
            }
            Connections { target: d; function onValueChanged() { cv.requestPaint() } function onFromChanged() { cv.requestPaint() } function onToChanged() { cv.requestPaint() } }
            Connections { target: Theme; function onScaleChanged() { cv.requestPaint() } }
        }
        // where it starts: hollow, in the `from` color
        Rectangle {
            width: dial.ring; height: width; radius: width / 2
            x: dial.c - Math.cos(dial.rad) * dial.rr - width / 2; y: dial.c - Math.sin(dial.rad) * dial.rr - height / 2
            color: Theme.inner; border.width: Math.max(2, Theme.px(2)); border.color: d.from
        }
        // where it goes: the knob, in the `to` color
        Rectangle {
            width: dial.ring + Theme.px(8); height: width; radius: width / 2
            x: dial.c + Math.cos(dial.rad) * dial.rr - width / 2; y: dial.c + Math.sin(dial.rad) * dial.rr - height / 2
            color: d.to
            border.width: Math.max(2, Theme.px(2)); border.color: ma.pressed || d.activeFocus ? Theme.primary : Theme.textPrimary
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function at(m) { return Math.atan2(m.y - dial.c, m.x - dial.c) * 180 / Math.PI }
            onPressed: (m) => { d.forceActiveFocus(); d.set(at(m), false) }
            onPositionChanged: (m) => { if (pressed) d.set(at(m), false) }
            onReleased: d.done(d.value)
            onDoubleClicked: d.set(d.resetTo, true)
        }
    }
    // the quarter turns, as arrows
    Grid {
        anchors.left: dial.right; anchors.leftMargin: Theme.s4
        anchors.verticalCenter: dial.verticalCenter
        columns: 4; spacing: Theme.px(6)
        Repeater {
            model: [0, 45, 90, 135, 180, 225, 270, 315]
            delegate: Rectangle {
                required property int modelData
                readonly property bool here: Math.round(d.value) === modelData
                width: Theme.px(28); height: width; radius: Theme.rControl
                color: here ? Theme.selBg : qa.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.16)
                border.width: here ? 1 : 0; border.color: Theme.primary
                Icon { anchors.centerIn: parent; name: "arrow-right"; size: Theme.px(14); rotation: parent.modelData; color: parent.here ? Theme.primary : Theme.textMuted }
                MouseArea { id: qa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.set(parent.modelData, true) }
                Tip { target: qa; text: parent.modelData + "°" }
            }
        }
    }
}
