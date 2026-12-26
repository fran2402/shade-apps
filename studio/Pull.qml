import QtQuick
import Shade

// Points to pull a layer into another shape by hand: a net over it (`warp`), one flat side of something
// (`lean`: first laid on, then pulled), or the wall, floor or table a copy is put on (`lay`).
Item {
    id: p
    required property var app
    required property var board
    readonly property var on: app.pull || ({ kind: "", cols: 1, rows: 1, points: [] })
    readonly property int cols: on.cols
    readonly property int rows: on.rows
    readonly property var points: on.points
    function sx(q) { return (q[0] - board.origin.x) * board.zoom }
    function sy(q) { return (q[1] - board.origin.y) * board.zoom }
    Canvas {
        id: net
        anchors.fill: parent
        readonly property string dep: [JSON.stringify(p.points), p.board.origin.x, p.board.origin.y, p.board.zoom, width, height].join()
        onDepChanged: requestPaint()
        // (through the points as softly as the picture itself is bent)
        function along(c, l) {
            const q = l.map(a => [p.sx(a), p.sy(a)]), straight = p.on.kind !== "warp";
            c.moveTo(q[0][0], q[0][1]);
            for (let i = 0; i + 1 < q.length; i++) {
                if (straight) { c.lineTo(q[i + 1][0], q[i + 1][1]); continue }
                const t = (k) => { const a = q[Math.max(0, k - 1)], b = q[Math.min(q.length - 1, k + 1)], d = k > 0 && k < q.length - 1 ? 6 : 3; return [(b[0] - a[0]) / d, (b[1] - a[1]) / d] }, a = t(i), b = t(i + 1);
                c.bezierCurveTo(q[i][0] + a[0], q[i][1] + a[1], q[i + 1][0] - b[0], q[i + 1][1] - b[1], q[i + 1][0], q[i + 1][1]);
            }
        }
        onPaint: {
            const c = getContext("2d"), w = p.cols + 1;
            c.reset();
            if (p.points.length < w * (p.rows + 1)) return;
            c.beginPath();
            for (let r = 0; r <= p.rows; r++) along(c, p.points.slice(r * w, r * w + w));
            for (let k = 0; k <= p.cols; k++) along(c, Array.from({ length: p.rows + 1 }, (_, r) => p.points[r * w + k]));
            c.lineWidth = 3; c.strokeStyle = "rgba(0,0,0,0.5)"; c.stroke();
            c.lineWidth = 1.25; c.strokeStyle = String(Theme.primary); c.stroke();
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        property int held: -1
        property point from
        property var start: []
        cursorShape: held >= 0 || near(mouseX, mouseY) >= 0 ? Qt.PointingHandCursor : Qt.SizeAllCursor
        function near(x, y) { let b = -1, d = Theme.px(14); p.points.forEach((q, i) => { const e = Math.hypot(p.sx(q) - x, p.sy(q) - y); if (e < d) { d = e; b = i } }); return b }
        onPressed: (m) => { p.app.back(true); held = near(m.x, m.y); from = Qt.point(m.x, m.y); start = p.points }
        onPositionChanged: (m) => { if (pressed) go(m, false) }
        onReleased: (m) => { go(m, true); held = -1 }
        // a point, or all of them when it is dragged between them
        function go(m, last) {
            const dx = (m.x - from.x) / p.board.zoom, dy = (m.y - from.y) / p.board.zoom;
            if (!dx && !dy) return;
            p.app.pullTo(start.map((q, i) => held < 0 || i === held ? [q[0] + dx, q[1] + dy] : q), last);
        }
        onWheel: (w) => w.accepted = false
    }
    Repeater {
        model: p.points.length
        delegate: Rectangle {
            required property int index
            readonly property var q: p.points[index] || [0, 0]
            x: p.sx(q) - width / 2; y: p.sy(q) - height / 2
            width: Theme.px(12); height: width; radius: width / 2
            color: activeFocus || area.held === index ? Theme.primary : Theme.textPrimary
            border.width: Theme.px(2); border.color: Theme.primary
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: "Point " + (index + 1) + ": the arrow keys move it"
            Keys.onPressed: (e) => {
                const far = e.modifiers & Qt.ShiftModifier ? 10 : 1, by = { [Qt.Key_Left]: [-far, 0], [Qt.Key_Right]: [far, 0], [Qt.Key_Up]: [0, -far], [Qt.Key_Down]: [0, far] }[e.key];
                if (!by) return;
                p.app.pullTo(p.points.map((q, i) => i === index ? [q[0] + by[0], q[1] + by[1]] : q), true);
                e.accepted = true;
            }
        }
    }
}
