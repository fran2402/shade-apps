import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// A curve by its points, both ways 0 … 1. `around`: what it does to one hue, lightness or richness
// after another: flat in the middle until a point is put in; `ground` is drawn along it.
Rectangle {
    id: c
    property var value: []
    property color ink: Theme.textPrimary
    property bool around: false
    property var ground: null               // (0 … 1) => color
    property real tall: around ? Theme.px(92) : Theme.px(190)
    signal changed(var points, bool last)
    property var held: null
    readonly property var points: held || Array.from(value || []).map(p => [p[0], p[1]])
    readonly property var flat: around && points.length === 0
    width: parent ? parent.width : 0; height: tall
    radius: Theme.rControl
    color: Theme.inner
    clip: true
    readonly property string line: {
        const p = points, n = p.length, w = width, h = height, f = (v) => v.toFixed(2);
        if (!n) return "M0," + f(h / 2) + " L" + f(w) + "," + f(h / 2);
        const X = (i) => p[i][0] * w, Y = (i) => (1 - p[i][1]) * h, d = [], m = [];
        for (let i = 0; i < n - 1; i++) d.push((Y(i + 1) - Y(i)) / Math.max(1e-6, X(i + 1) - X(i)));
        for (let i = 0; i < n; i++) m.push(n === 1 ? 0 : i === 0 ? d[0] : i === n - 1 ? d[n - 2] : d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
        let s = "M0," + f(Y(0)) + " L" + f(X(0)) + "," + f(Y(0));
        for (let i = 0; i < n - 1; i++) { const t = (X(i + 1) - X(i)) / 3; s += " C" + f(X(i) + t) + "," + f(Y(i) + m[i] * t) + " " + f(X(i + 1) - t) + "," + f(Y(i + 1) - m[i + 1] * t) + " " + f(X(i + 1)) + "," + f(Y(i + 1)) }
        return s + " L" + f(w) + "," + f(Y(n - 1));
    }
    Row { visible: c.ground !== null; anchors.fill: parent; opacity: 0.35; Repeater { model: c.ground ? 36 : 0; delegate: Rectangle { required property int index; width: c.width / 36; height: c.height; color: c.ground(index / 35) } } }
    Repeater { model: 3; delegate: Item { required property int index; anchors.fill: parent; Rectangle { visible: !c.ground; x: parent.width * (index + 1) / 4; width: 1; height: parent.height; color: Theme.hair } Rectangle { y: parent.height * (index + 1) / 4; height: 1; width: parent.width; color: c.around && index === 1 ? Theme.tick : Theme.hair } } }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: c.around ? "transparent" : Theme.tick; strokeWidth: 1; fillColor: "transparent"; startX: 0; startY: c.height; PathLine { x: c.width; y: 0 } }
        ShapePath { strokeColor: c.ink; strokeWidth: Theme.px(2); fillColor: "transparent"; PathSvg { path: c.line } }
    }
    Repeater {
        model: c.points.length
        delegate: Rectangle {
            required property int index
            readonly property var p: c.points[index] || [0, 0]
            width: Theme.px(9); height: width; radius: width / 2
            x: p[0] * c.width - width / 2; y: (1 - p[1]) * c.height - height / 2
            color: area.at === index ? c.ink : Theme.solidRaised
            border.width: Theme.px(2); border.color: c.ink
        }
    }
    MouseArea {
        id: area
        property int at: -1
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.CrossCursor
        function put(m, last) {
            const l = c.points.map(p => [p[0], p[1]]), end = !c.around && (at === 0 || at === l.length - 1), far = Theme.px(24);
            const gone = !end && (m.x < -far || m.y < -far || m.x > width + far || m.y > height + far);
            const lo = at > 0 ? l[at - 1][0] + 0.01 : 0, hi = at < l.length - 1 ? l[at + 1][0] - 0.01 : 1;
            l[at] = [Math.max(lo, Math.min(hi, m.x / width)), Math.max(0, Math.min(1, 1 - m.y / height))];
            c.held = l;
            c.changed(gone ? l.filter((p, i) => i !== at) : l, last);
        }
        onPressed: (m) => {
            const l = c.points.map(p => [p[0], p[1]]);
            at = l.findIndex(p => Math.hypot(p[0] * width - m.x, (1 - p[1]) * height - m.y) < Theme.px(10));
            if (at < 0) { const x = m.x / width; at = l.filter(p => p[0] < x).length; l.splice(at, 0, [x, 1 - m.y / height]); c.held = l }
            put(m, false);
        }
        onPositionChanged: (m) => { if (pressed) put(m, false) }
        onReleased: (m) => { put(m, true); at = -1; c.held = null }
        onDoubleClicked: { c.held = null; c.changed(c.around ? [] : [[0, 0], [1, 1]], true) }
    }
    Tip { target: area; text: "Click to add a point, drag it out to remove it, double-click to reset" }
}
