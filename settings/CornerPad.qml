import QtQuick
import Shade
import ShadeSettings

// The window corner, three times its size: grab the knob where the curve meets the top edge and
// pull it sideways; the corner follows, in the window's own shape (`power`: 2 round, higher squarer, as
// Hyprland's rounding_power). Double-click resets; arrow keys step. A dotted line marks 1:1 size.
Vis {
    id: p
    property real value: 8
    property real from: 0
    property real to: 24
    property real resetTo: 8
    property real power: 2
    property color edge: Theme.primary
    signal moved(real v)
    signal done(real v)
    readout: Math.round(value) + " px"
    typed: (n) => set(n[0], true)
    stageH: Theme.px(112)
    Accessible.role: Accessible.Slider

    readonly property real k: (stageH - Theme.px(16)) / to      // drawn px per real px
    function set(v, finish) { v = Math.max(from, Math.min(to, Math.round(v))); if (v !== value) { value = v; moved(v) } if (finish) done(value) }
    Keys.onLeftPressed: set(value - 1, true)
    Keys.onDownPressed: set(value - 1, true)
    Keys.onRightPressed: set(value + 1, true)
    Keys.onUpPressed: set(value + 1, true)

    Item {
        id: st
        anchors.fill: parent
        readonly property real ox: Theme.px(10)       // the corner's square origin
        readonly property real oy: Theme.px(8)
        // a point on the corner curve, t 0..1 along it
        function pt(t) {
            const r = p.value * p.k, e = 2 / p.power, a = t * Math.PI / 2;
            return [ox + r - r * Math.pow(Math.cos(a), e), oy + r - r * Math.pow(Math.sin(a), e)];
        }
        // the knob's rail along the top edge
        Rectangle { x: st.ox; y: st.oy - height / 2; width: p.to * p.k; height: Math.max(1, Theme.px(2)); radius: height / 2; color: Qt.rgba(1, 1, 1, 0.10) }
        Canvas {
            id: cv
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const g = getContext("2d"); g.reset();
                const r = p.value * p.k, ox = st.ox, oy = st.oy, W = width, H = height;
                // the window: its body faint, its edge in the edge color
                g.beginPath();
                g.moveTo(ox, H);
                g.lineTo(ox, oy + r);
                for (let i = 0; i <= 40; i++) { const q = st.pt(i / 40); g.lineTo(q[0], q[1]) }
                g.lineTo(W, oy);
                g.lineTo(W, H); g.closePath();
                g.fillStyle = Qt.rgba(1, 1, 1, 0.05); g.fill();
                g.beginPath(); g.moveTo(ox, H); g.lineTo(ox, oy + r);
                for (let i = 0; i <= 40; i++) { const q = st.pt(i / 40); g.lineTo(q[0], q[1]) }
                g.lineTo(W, oy);
                g.lineWidth = Math.max(2, Theme.px(3)); g.strokeStyle = p.edge; g.stroke();
                // the title bar's three dots, for scale
                g.fillStyle = Qt.rgba(1, 1, 1, 0.16);
                for (let i = 0; i < 3; i++) { g.beginPath(); g.arc(W - Theme.px(18) - i * Theme.px(14), oy + Theme.px(18), Theme.px(3.5), 0, Math.PI * 2); g.fill() }
                // the same corner at 1:1, dotted, so the zoom is honest
                g.setLineDash([2, 3]); g.lineWidth = 1; g.strokeStyle = Qt.rgba(1, 1, 1, 0.35);
                const R = p.value, bx = W - Theme.px(48), by = H - Theme.px(30);
                g.beginPath(); g.moveTo(bx, by + 24); g.lineTo(bx, by + R);
                for (let i = 0; i <= 20; i++) { const a = i / 20 * Math.PI / 2, e = 2 / p.power;
                    g.lineTo(bx + R - R * Math.pow(Math.cos(a), e), by + R - R * Math.pow(Math.sin(a), e)) }
                g.lineTo(bx + 40, by); g.stroke();
            }
            Connections { target: p; function onValueChanged() { cv.requestPaint() } function onPowerChanged() { cv.requestPaint() } function onEdgeChanged() { cv.requestPaint() } }
        }
        Txt { x: parent.width - width - Theme.px(4); y: parent.height - Theme.px(48); text: "actual size"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
        // the knob, where the curve meets the top edge
        Rectangle {
            width: Theme.px(18); height: width; radius: width / 2
            x: st.ox + p.value * p.k - width / 2; y: st.oy - height / 2
            color: p.edge
            border.width: Math.max(2, Theme.px(2)); border.color: ma.pressed || p.activeFocus ? Theme.primary : Theme.textPrimary
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: Qt.SizeHorCursor
            preventStealing: true
            function at(m) { return (m.x - st.ox) / p.k }
            onPressed: (m) => { p.forceActiveFocus(); p.set(at(m), false) }
            onPositionChanged: (m) => { if (pressed) p.set(at(m), false) }
            onReleased: p.done(p.value)
            onDoubleClicked: p.set(p.resetTo, true)
        }
    }
}
