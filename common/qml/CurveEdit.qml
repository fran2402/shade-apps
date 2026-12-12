import QtQuick

// A cubic Bézier easing curve to shape by hand (Hyprland's `bezier = name, x1, y1, x2, y2`):
// the curve from (0, 0) to (1, 1) with its two handles to drag (y may overshoot, -0.5 … 1.5), and
// a dot below that moves with it. edited(x1, y1, x2, y2) on release.
Item {
    id: ce
    property real x1: 0
    property real y1: 0.75
    property real x2: 0.15
    property real y2: 1
    signal edited(real x1, real y1, real x2, real y2)

    implicitWidth: Theme.px(220)
    implicitHeight: plot.height + Theme.s3 + Theme.px(24)

    // y runs from -0.5 (bottom) to 1.5 (top): room for overshoot
    readonly property real pad: Theme.px(14)
    function px(vx) { return pad + vx * (plot.width - 2 * pad) }
    function py(vy) { return plot.height - pad - (vy + 0.5) / 2 * (plot.height - 2 * pad) }
    function vx(p) { return Math.max(0, Math.min(1, (p - pad) / (plot.width - 2 * pad))) }
    function vy(p) { return Math.max(-0.5, Math.min(1.5, (plot.height - pad - p) / (plot.height - 2 * pad) * 2 - 0.5)) }
    // the curve's y at time t (x solved by Newton on the x polynomial)
    function at(t) {
        function b(a1, a2, s) { return 3 * a1 * s * (1 - s) * (1 - s) + 3 * a2 * s * s * (1 - s) + s * s * s }
        let s = t;
        for (let i = 0; i < 8; i++) {
            const x = b(x1, x2, s) - t;
            const d = 3 * x1 * (1 - s) * (1 - s) + 6 * (x2 - x1) * s * (1 - s) + 3 * (1 - x2) * s * s;
            if (Math.abs(d) < 1e-6) break;
            s = Math.max(0, Math.min(1, s - x / d));
        }
        return b(y1, y2, s);
    }

    Rectangle {
        id: plot
        width: ce.width
        height: Math.min(ce.width, Theme.px(220))
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.22)
        border.width: 1
        border.color: Theme.line
        Canvas {
            id: cv
            anchors.fill: parent
            onPaint: {
                const c = getContext("2d"); c.reset();
                // 0 and 1 levels
                c.strokeStyle = String(Theme.hair); c.lineWidth = 1;
                for (const v of [0, 1]) { c.beginPath(); c.moveTo(ce.pad, ce.py(v)); c.lineTo(width - ce.pad, ce.py(v)); c.stroke(); }
                // handles
                c.strokeStyle = String(Theme.textFaint);
                c.beginPath(); c.moveTo(ce.px(0), ce.py(0)); c.lineTo(ce.px(ce.x1), ce.py(ce.y1)); c.stroke();
                c.beginPath(); c.moveTo(ce.px(1), ce.py(1)); c.lineTo(ce.px(ce.x2), ce.py(ce.y2)); c.stroke();
                // the curve
                c.strokeStyle = String(Theme.tertiary); c.lineWidth = Math.max(2, Theme.px(2));
                c.beginPath(); c.moveTo(ce.px(0), ce.py(0));
                c.bezierCurveTo(ce.px(ce.x1), ce.py(ce.y1), ce.px(ce.x2), ce.py(ce.y2), ce.px(1), ce.py(1));
                c.stroke();
            }
        }
        Repeater {
            model: 2
            delegate: Rectangle {
                id: knob
                required property int index
                readonly property real kx: index === 0 ? ce.x1 : ce.x2
                readonly property real ky: index === 0 ? ce.y1 : ce.y2
                width: Theme.px(14); height: width; radius: width / 2
                x: ce.px(kx) - width / 2
                y: ce.py(ky) - height / 2
                color: drag.pressed || drag.containsMouse ? Theme.primary : Theme.textPrimary
                border.width: Math.max(2, Theme.px(2))
                border.color: Theme.base
                MouseArea {
                    id: drag
                    anchors.fill: parent
                    anchors.margins: -Theme.px(6)
                    hoverEnabled: true
                    cursorShape: Qt.SizeAllCursor
                    onPositionChanged: (m) => {
                        if (!pressed) return;
                        const p = mapToItem(plot, m.x, m.y);
                        const nx = Math.round(ce.vx(p.x) * 100) / 100, ny = Math.round(ce.vy(p.y) * 100) / 100;
                        if (knob.index === 0) { ce.x1 = nx; ce.y1 = ny } else { ce.x2 = nx; ce.y2 = ny }
                    }
                    onReleased: ce.edited(ce.x1, ce.y1, ce.x2, ce.y2)
                }
            }
        }
    }
    // the motion, played over and over
    Rectangle {
        id: lane
        anchors.top: plot.bottom
        anchors.topMargin: Theme.s3
        width: ce.width
        height: Theme.px(24)
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.22)
        property real t: 0
        Rectangle {
            width: Theme.px(14); height: width; radius: Theme.px(3)
            anchors.verticalCenter: parent.verticalCenter
            x: Theme.px(5) + ce.at(lane.t) * (lane.width - width - Theme.px(10))
            color: Theme.tertiary
        }
        SequentialAnimation on t {
            loops: Animation.Infinite
            NumberAnimation { from: 0; to: 1; duration: 900 }
            PauseAnimation { duration: 600 }
            NumberAnimation { from: 1; to: 0; duration: 0 }
            PauseAnimation { duration: 300 }
        }
    }
    onX1Changed: cv.requestPaint()
    onY1Changed: cv.requestPaint()
    onX2Changed: cv.requestPaint()
    onY2Changed: cv.requestPaint()
    onWidthChanged: cv.requestPaint()
}
