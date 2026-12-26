import QtQuick
import QtQuick.Shapes
import Shade

// Spots on the photo: click or paint to add one, drag one to move it, drag where it copies from.
Item {
    id: h
    required property var app
    required property var develop
    readonly property var brush: app.healBrush
    readonly property bool eye: brush.mode === "eye"
    readonly property real unit: develop.perLong * width          // the photo's long edge, here
    property var path: []                                        // the stroke being painted
    property real eyeR: 0
    function px(p) { return Qt.point(p[0] * width, p[1] * height) }

    component Ring: Rectangle {
        property real r: 10
        property color ink: Theme.textPrimary
        property real cx: 0
        property real cy: 0
        x: cx - r; y: cy - r; width: 2 * r; height: 2 * r; radius: r
        color: "transparent"
        border.width: Theme.px(2); border.color: ink
        antialiasing: true
        // a dark rim, so it shows on light places too
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.5); antialiasing: true }
    }
    // a painted spot: a line around it, so that what became of the photo under it is seen
    component Around: Shape {
        id: around
        property var points: []
        property real r: 10
        property color ink: Theme.textPrimary
        property color fill: "transparent"
        readonly property var paths: visible ? h.develop.outline(points, r) : []
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Qt.rgba(0, 0, 0, 0.5); strokeWidth: Theme.px(2) + 2; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
            PathMultiline { paths: around.paths }
        }
        ShapePath {
            strokeColor: around.ink; strokeWidth: Theme.px(2); fillColor: around.fill; joinStyle: ShapePath.RoundJoin
            PathMultiline { paths: around.paths }
        }
    }
    // what a painted spot, or its source, is moved by
    component Pin: Rectangle {
        property point at
        property color ink: Theme.textPrimary
        width: Theme.px(12); height: width; radius: width / 2
        x: at.x - width / 2; y: at.y - height / 2
        color: ink
        border.width: Theme.px(2); border.color: Theme.base
    }
    Repeater {
        model: h.develop.spots
        delegate: Item {
            id: s
            required property var modelData
            required property int index
            readonly property bool on: index === h.develop.spot
            readonly property point at: h.px(modelData.points[0])
            readonly property point src: modelData.source ? h.px(modelData.source) : at
            readonly property bool painted: modelData.points.length > 1
            readonly property var points: painted ? modelData.points.map(p => h.px(p)) : []
            readonly property bool copies: on && !!modelData.source
            readonly property real r: Math.max(Theme.px(7), modelData.size * h.unit)
            Shape {
                visible: s.copies
                preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: Theme.primary; strokeWidth: Theme.px(1.5); strokeStyle: ShapePath.DashLine; startX: s.at.x; startY: s.at.y; PathLine { x: s.src.x; y: s.src.y } }
            }
            Around { visible: s.painted && s.copies; points: s.copies ? s.points.map(p => Qt.point(p.x + s.src.x - s.at.x, p.y + s.src.y - s.at.y)) : []; r: s.r; ink: Theme.secondary }
            Around { visible: s.painted; points: s.points; r: s.r; ink: s.on ? Theme.primary : Theme.textPrimary }
            Pin { visible: s.painted && s.copies; at: s.src; ink: Theme.secondary }
            Pin { visible: s.painted; at: s.at; ink: s.on ? Theme.primary : Theme.textPrimary }
            Ring { visible: !s.painted; r: s.r; cx: s.at.x; cy: s.at.y; ink: s.on ? Theme.primary : Theme.textPrimary }
            Ring { visible: !s.painted && s.copies; r: s.r; cx: s.src.x; cy: s.src.y; ink: Theme.secondary }
        }
    }
    Repeater {
        model: h.develop.redEyes
        delegate: Ring { required property var modelData; readonly property var c: modelData.center || [0, 0]; r: Math.max(Theme.px(8), (modelData.rx || 0.01) * h.unit); cx: c[0] * h.width; cy: c[1] * h.height; ink: Theme.red }
    }
    Around { visible: h.path.length > 0; points: h.path; r: h.brush.size * h.unit; ink: Theme.primary; fill: Theme.soft(Theme.primary, 0.25) }
    Ring { visible: h.eye && area.pressed; r: Math.max(2, h.eyeR); cx: area.from.x; cy: area.from.y; ink: Theme.red }
    Ring { visible: area.containsMouse && !h.eye && (area.what === "paint" || (area.what === "" && area.over === "")); r: Math.max(2, h.brush.size * h.unit); cx: area.mouseX; cy: area.mouseY }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: over.length ? Qt.SizeAllCursor : h.eye ? Qt.CrossCursor : Qt.BlankCursor
        property string what: ""
        property string over: ""
        property point from
        property point base
        property int index: -1
        // the chosen spot's source first, then whichever spot is there; a painted one by its pin, to paint over it again
        function hit(m) {
            const all = h.develop.spots, near = (p, s) => { const q = h.px(p); return Math.hypot(q.x - m.x, q.y - m.y) < (s.points.length > 1 ? Theme.px(11) : Math.max(Theme.px(9), s.size * h.unit)) };
            const c = all[h.develop.spot];
            if (c && c.source && near(c.source, c)) return ["source", h.develop.spot, c.source];
            for (let i = all.length - 1; i >= 0; i--) if (near(all[i].points[0], all[i])) return ["move", i, all[i].points[0]];
            return ["", -1, null];
        }
        onPressed: (m) => {
            from = Qt.point(m.x, m.y);
            const [w, i, at] = h.eye ? ["", -1, null] : hit(m);
            what = w.length ? w : h.eye ? "eye" : "paint";
            index = i;
            if (w.length) {
                base = h.px(at);
                if (i !== h.develop.spot) h.develop.run("spot.select", { index: i });
                h.develop.begin("Move spot");
            } else if (!h.eye) {
                h.path = [from];
            }
            h.eyeR = 0;
        }
        onPositionChanged: (m) => {
            if (!pressed) { over = h.eye ? "" : hit(m)[0]; return; }
            if (what === "paint") {
                const l = h.path[h.path.length - 1];
                if (Math.hypot(l.x - m.x, l.y - m.y) > Math.max(2, h.brush.size * h.unit / 4)) h.path = h.path.concat([Qt.point(m.x, m.y)]);
            } else if (what === "eye") {
                h.eyeR = Math.hypot(m.x - from.x, m.y - from.y);
            } else {
                const to = [(base.x + m.x - from.x) / h.width, (base.y + m.y - from.y) / h.height], p = { index: index };
                p[what === "source" ? "sourceTo" : "moveTo"] = to;
                h.develop.run("spot.update", p);
            }
        }
        onReleased: {
            const b = h.brush;
            if (what === "paint") {
                h.develop.run("spot.add", { mode: b.mode, points: h.path.map(p => [p.x / h.width, p.y / h.height]), size: b.size, feather: b.feather, opacity: b.opacity });
            } else if (what === "eye") {
                const r = Math.max(h.eyeR, Theme.px(8)) / h.unit;
                h.develop.run("redeye.add", { center: [from.x / h.width, from.y / h.height], rx: r, ry: r });
            } else {
                h.develop.end();
            }
            h.path = [];
            what = "";
        }
    }
}
