import QtQuick
import Shade
import ShadeDevelop

// The tone curve. "Regions": four amounts and where one ends and the next begins; drag the curve or
// the marks under it. Otherwise points on a channel: click to add one, drag it, double click (or
// drag it off the graph) to take it away.
Column {
    id: tc
    required property var develop
    property int channel: 0
    readonly property var names: ["regions", "master", "red", "green", "blue"]
    readonly property color ink: channel === 2 ? Theme.red : channel === 3 ? Theme.green : channel === 4 ? Theme.c("blue", "#61afef") : Theme.textPrimary
    readonly property var kept: {
        const p = develop.curves[names[channel]];
        return channel === 0 ? [] : p && p.length > 1 ? p : [[0, 0], [1, 1]];
    }
    property var held: null                 // the points while one is dragged
    readonly property var points: held || kept
    readonly property var regions: develop.curves.regions || []
    readonly property var splits: ["curve.splitShadows", "curve.splitMid", "curve.splitHighlights"]
    readonly property var amounts: ["curve.shadows", "curve.darks", "curve.lights", "curve.highlights"]
    spacing: Theme.s1

    // through the points without overshoot (Fritsch and Carlson), as the engine draws it
    function through(p) {
        const n = p.length, d = [], m = [];
        for (let i = 0; i < n - 1; i++) d.push((p[i + 1][1] - p[i][1]) / Math.max(1e-6, p[i + 1][0] - p[i][0]));
        for (let i = 0; i < n; i++) m.push(i === 0 ? d[0] : i === n - 1 ? d[n - 2] : d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
        for (let i = 0; i < n - 1; i++) {
            if (d[i] === 0) { m[i] = m[i + 1] = 0; continue; }
            const a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b;
            if (s > 9) { const t = 3 / Math.sqrt(s); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i]; }
        }
        return function (x) {
            if (x <= p[0][0]) return p[0][1];
            if (x >= p[n - 1][0]) return p[n - 1][1];
            let i = 0;
            while (x > p[i + 1][0]) i++;
            const h = p[i + 1][0] - p[i][0], t = (x - p[i][0]) / h, t2 = t * t, t3 = t2 * t;
            return (2 * t3 - 3 * t2 + 1) * p[i][1] + (t3 - 2 * t2 + t) * h * m[i] + (3 * t2 - 2 * t3) * p[i + 1][1] + (t3 - t2) * h * m[i + 1];
        };
    }

    Seg {
        width: parent.width
        height: Theme.controlSm
        fill: true
        model: [{ text: "regions" }, { text: "RGB" }, { text: "red" }, { text: "green" }, { text: "blue" }]
        currentIndex: 0
        onActivated: (i) => tc.channel = i
    }
    Rectangle {
        id: plot
        width: parent.width
        height: Math.round(width * 0.72)
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.22)
        border.width: 1
        border.color: Theme.line
        readonly property real pad: Theme.px(8)
        function px(x) { return pad + x * (width - 2 * pad) }
        function py(y) { return height - pad - y * (height - 2 * pad) }
        function vx(x) { return Math.max(0, Math.min(1, (x - pad) / (width - 2 * pad))) }
        function vy(y) { return Math.max(0, Math.min(1, (height - pad - y) / (height - 2 * pad))) }

        Canvas {
            id: cv
            anchors.fill: parent
            readonly property var drawn: [tc.points, tc.regions, tc.channel, tc.ink, width, height, tc.develop.now[tc.splits[0]], tc.develop.now[tc.splits[1]], tc.develop.now[tc.splits[2]]]
            onDrawnChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                c.lineWidth = 1;
                c.strokeStyle = String(Theme.hair);
                for (let i = 1; i < 4; i++) {
                    const at = tc.channel === 0 ? (tc.develop.now[tc.splits[i - 1]] || i * 25) / 100 : i / 4;
                    c.beginPath(); c.moveTo(plot.px(at), plot.py(0)); c.lineTo(plot.px(at), plot.py(1)); c.stroke();
                    c.beginPath(); c.moveTo(plot.px(0), plot.py(i / 4)); c.lineTo(plot.px(1), plot.py(i / 4)); c.stroke();
                }
                c.strokeStyle = String(Theme.tick);
                c.beginPath(); c.moveTo(plot.px(0), plot.py(0)); c.lineTo(plot.px(1), plot.py(1)); c.stroke();
                c.strokeStyle = String(tc.ink);
                c.lineWidth = Math.max(2, Theme.px(2));
                c.lineJoin = "round";
                c.beginPath();
                const f = tc.channel === 0 ? (x) => tc.regions.length ? tc.regions[Math.round(x * 64)] : x : tc.through(tc.points);
                const n = tc.channel === 0 ? 64 : 128;
                for (let i = 0; i <= n; i++) {
                    const y = Math.max(0, Math.min(1, f(i / n)));
                    if (i) c.lineTo(plot.px(i / n), plot.py(y)); else c.moveTo(plot.px(0), plot.py(y));
                }
                c.stroke();
            }
        }
        // the region under the pointer
        Rectangle {
            readonly property int r: tc.channel === 0 && area.region >= 0 ? area.region : -1
            readonly property var edge: [0].concat(tc.splits.map(s => (tc.develop.now[s] || 0) / 100)).concat([1])
            visible: r >= 0
            x: r >= 0 ? plot.px(edge[r]) : 0
            width: r >= 0 ? plot.px(edge[r + 1]) - x : 0
            y: 1; height: plot.height - 2
            color: Theme.inner
        }
        Repeater {
            model: tc.channel === 0 ? 0 : tc.points.length
            delegate: Rectangle {
                required property int index
                readonly property var p: tc.points[index] || [0, 0]
                readonly property bool on: area.point === index || area.near === index
                width: Theme.px(10); height: width; radius: width / 2
                x: plot.px(p[0]) - width / 2
                y: plot.py(p[1]) - height / 2
                color: on ? Theme.primary : tc.ink
                border.width: Theme.px(2)
                border.color: Theme.base
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: tc.channel === 0 ? Qt.SizeVerCursor : near >= 0 ? Qt.SizeAllCursor : Qt.CrossCursor
            property int point: -1
            property int near: -1
            property int region: -1
            property real from: 0
            property real start: 0
            function hit(m) {
                let best = -1, d = Theme.px(12);
                tc.points.forEach((p, i) => { const e = Math.hypot(plot.px(p[0]) - m.x, plot.py(p[1]) - m.y); if (e < d) { d = e; best = i } });
                return best;
            }
            function regionAt(x) { return tc.splits.filter(s => x * 100 >= (tc.develop.now[s] || 0)).length }
            onExited: if (!pressed) { near = -1; region = -1 }
            onPressed: (m) => {
                if (tc.channel === 0) {
                    region = regionAt(plot.vx(m.x));
                    from = tc.develop.now[tc.amounts[region]] || 0;
                    start = m.y;
                    tc.develop.begin("Tone curve");
                    return;
                }
                const p = tc.kept.map(q => [q[0], q[1]]);
                point = hit(m);
                if (point < 0) {
                    const x = plot.vx(m.x);
                    point = p.findIndex(q => q[0] > x);
                    if (point < 0) point = p.length;
                    p.splice(point, 0, [x, plot.vy(m.y)]);
                }
                tc.held = p;
                tc.develop.begin("Tone curve");
                move(m);
            }
            function move(m) {
                const p = tc.held.map(q => [q[0], q[1]]), i = point;
                const lo = i > 0 ? p[i - 1][0] + 0.01 : 0, hi = i < p.length - 1 ? p[i + 1][0] - 0.01 : 1;
                p[i] = [Math.max(lo, Math.min(hi, plot.vx(m.x))), plot.vy(m.y)];
                tc.held = p;
                tc.develop.run("develop.curve", { channel: tc.names[tc.channel], points: p });
            }
            onPositionChanged: (m) => {
                if (!pressed) { if (tc.channel === 0) region = regionAt(plot.vx(m.x)); else near = hit(m); return; }
                if (tc.channel === 0)
                    tc.develop.set(tc.amounts[region], Math.max(-100, Math.min(100, Math.round(from + (start - m.y) / plot.height * 250))));
                else if (tc.held)
                    move(m);
            }
            function drop(i) {
                if (i <= 0 || i >= tc.points.length - 1) return;
                tc.develop.run("develop.curve", { channel: tc.names[tc.channel], points: tc.points.filter((q, k) => k !== i) });
            }
            onReleased: (m) => {
                const off = Theme.px(24);
                if (tc.held && (m.x < -off || m.y < -off || m.x > width + off || m.y > height + off)) drop(point);
                point = -1;
                tc.held = null;
                tc.develop.end();
            }
            onDoubleClicked: (m) => { if (tc.channel > 0) drop(hit(m)) }
        }
        Txt {
            visible: tc.channel === 0 && area.region >= 0
            anchors.left: parent.left; anchors.top: parent.top; anchors.margins: Theme.s2
            text: Theme.cap(["shadows", "darks", "lights", "highlights"][Math.max(0, area.region)]) + "  " + Math.round(tc.develop.now[tc.amounts[Math.max(0, area.region)]] || 0)
            color: Theme.textMuted; font.pixelSize: Theme.fsCaption
        }
    }
    // where the regions meet
    Item {
        visible: tc.channel === 0
        width: parent.width
        height: Theme.px(16)
        Repeater {
            model: tc.splits
            delegate: Item {
                id: mark
                required property string modelData
                required property int index
                width: Theme.px(22); height: parent.height
                x: plot.px((tc.develop.now[modelData] || 0) / 100) - width / 2
                Icon { anchors.centerIn: parent; name: "triangle"; weight: "fill"; size: Theme.px(11); color: ma.containsMouse || ma.pressed ? Theme.primary : Theme.textFaint }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.SizeHorCursor
                    onPressed: tc.develop.begin("Tone curve")
                    onPositionChanged: (m) => { if (pressed) tc.develop.set(mark.modelData, Math.round(plot.vx(mapToItem(plot, m.x, 0).x) * 100)) }
                    onReleased: tc.develop.end()
                    onDoubleClicked: tc.develop.run("develop.resetControl", { control: mark.modelData })
                }
                Tip { target: ma; text: "region boundary (double-click to reset)" }
            }
        }
    }
    Column {
        width: parent.width
        visible: tc.channel === 0
        Repeater {
            model: ["highlights", "lights", "darks", "shadows"]
            delegate: Adjust { required property string modelData; width: tc.width; develop: tc.develop; control: "curve." + modelData; name: modelData; group: "curve" }
        }
    }
    PickRow {
        visible: tc.channel === 1
        width: parent.width
        name: "preset"
        current: ""
        options: (tc.develop.lists.curves || []).map(c => ({ text: c.name, value: c.name }))
        onPicked: (i, v) => tc.develop.run("curve.applyPreset", { name: v })
        IconButton { compact: true; icon: "arrow-counter-clockwise"; tip: "reset all channels"; onClicked: tc.develop.run("curve.reset", {}) }
    }
}
