import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// The tone curve: dark to light from left to right, and what it becomes from bottom to top. Click
// to add a point, drag it out of the box to take it away.
Column {
    id: c
    property var params: ({})
    signal changed(string key, var value, bool last)
    property int channel: 0
    readonly property string key: ["points", "red", "green", "blue"][channel]
    readonly property color ink: [Theme.textPrimary, Theme.red, Theme.green, Theme.c("blue", "#61afef")][channel]
    property var held: null                 // the points while one is dragged
    readonly property var points: held || (params[key] && params[key].length > 1 ? Array.from(params[key]).map(p => [p[0], p[1]]) : [[0, 0], [255, 255]])
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Seg {
        id: seg
        width: parent.width; fill: true; implicitHeight: Theme.px(28)
        model: [{ text: "all" }, { text: "red" }, { text: "green" }, { text: "blue" }]
        onActivated: (i) => c.channel = i
    }
    // a smooth line through the points that never overshoots them: as the engine draws it, near enough
    readonly property string line: {
        const p = points, n = p.length, w = box.width, h = box.height;
        const X = (i) => p[i][0] / 255 * w, Y = (i) => (1 - p[i][1] / 255) * h;
        const d = [], m = [];
        for (let i = 0; i < n - 1; i++) d.push((Y(i + 1) - Y(i)) / Math.max(1e-6, X(i + 1) - X(i)));
        for (let i = 0; i < n; i++) m.push(i === 0 ? d[0] : i === n - 1 ? d[n - 2] : (d[i - 1] + d[i]) / 2);
        let s = "M0," + Y(0) + " L" + X(0) + "," + Y(0);
        for (let i = 0; i < n - 1; i++) { const t = (X(i + 1) - X(i)) / 3; s += " C" + (X(i) + t) + "," + (Y(i) + m[i] * t) + " " + (X(i + 1) - t) + "," + (Y(i + 1) - m[i + 1] * t) + " " + X(i + 1) + "," + Y(i + 1) }
        return s + " L" + w + "," + Y(n - 1);
    }
    Rectangle {
        id: box
        width: parent.width; height: Math.min(width, Theme.px(210))
        radius: Theme.rControl
        color: Theme.inner
        clip: true
        Repeater { model: 3; delegate: Item { required property int index; anchors.fill: parent; Rectangle { x: parent.width * (index + 1) / 4; width: 1; height: parent.height; color: Theme.hair } Rectangle { y: parent.height * (index + 1) / 4; height: 1; width: parent.width; color: Theme.hair } } }
        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: Theme.tick; strokeWidth: 1; fillColor: "transparent"; startX: 0; startY: box.height; PathLine { x: box.width; y: 0 } }
            ShapePath { strokeColor: c.ink; strokeWidth: Theme.px(2); fillColor: "transparent"; PathSvg { path: c.line } } }
        Repeater {
            model: c.points.length
            delegate: Rectangle {
                required property int index
                readonly property var p: c.points[index] || [0, 0]
                width: Theme.px(9); height: width; radius: width / 2
                x: p[0] / 255 * box.width - width / 2; y: (1 - p[1] / 255) * box.height - height / 2
                color: area.at === index ? c.ink : Theme.solidRaised
                border.width: Theme.px(2); border.color: c.ink
            }
        }
        MouseArea {
            id: area
            property int at: -1
            property bool gone: false
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.CrossCursor
            function put(m, last) {
                const l = c.points.map(p => [p[0], p[1]]), end = at === 0 || at === l.length - 1;
                gone = !end && (m.x < -Theme.px(24) || m.y < -Theme.px(24) || m.x > width + Theme.px(24) || m.y > height + Theme.px(24));
                const lo = at > 0 ? l[at - 1][0] + 2 : 0, hi = at < l.length - 1 ? l[at + 1][0] - 2 : 255;
                l[at] = [Math.round(Math.max(lo, Math.min(hi, m.x / width * 255))), Math.round(Math.max(0, Math.min(255, (1 - m.y / height) * 255)))];
                c.held = l;
                c.changed(c.key, gone ? l.filter((p, i) => i !== at) : l, last);
            }
            onPressed: (m) => {
                const l = c.points.map(p => [p[0], p[1]]);
                at = l.findIndex(p => Math.hypot(p[0] / 255 * width - m.x, (1 - p[1] / 255) * height - m.y) < Theme.px(10));
                if (at < 0) { const x = Math.round(m.x / width * 255); at = l.filter(p => p[0] < x).length; l.splice(at, 0, [x, Math.round((1 - m.y / height) * 255)]); c.held = l }
                put(m, false);
            }
            onPositionChanged: (m) => { if (pressed) put(m, false) }
            onReleased: (m) => { put(m, true); at = -1; c.held = null }
        }
    }
    Txt { width: parent.width; wrapMode: Text.Wrap; text: "Click to add a point; drag it out of the graph to remove it"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
}
