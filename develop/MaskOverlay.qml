import QtQuick
import QtQuick.Shapes
import Shade

// The chosen mask on the photo: a gradient's lines and an oval to drag, the brush, a pin for every
// other mask. New gradients are drawn here too.
Item {
    id: o
    required property var app
    required property var develop
    readonly property real unit: develop.perLong * width
    readonly property var m: develop.masks.find(q => q.id === develop.mask) || null
    readonly property bool painting: m !== null && m.parts.some(q => q.kind === "brush") && app.making === null
    readonly property var making: app.making
    // what can be taken hold of: { part, key, at }
    readonly property var grips: {
        const out = [];
        if (m && (!making || area.made)) m.parts.forEach((q, i) => {
            if (q.kind === "linear") {
                const a = px(q.start), b = px(q.end);
                out.push({ part: i, key: "start", at: a }, { part: i, key: "end", at: b }, { part: i, key: "both", at: Qt.point((a.x + b.x) / 2, (a.y + b.y) / 2) });
            } else if (q.kind === "radial") {
                out.push({ part: i, key: "tip", at: px(q.tip) }, { part: i, key: "side", at: px(q.side) }, { part: i, key: "center", at: px(q.center) });
            }
        });
        return out;
    }
    property var stroke: []
    function px(p) { return Qt.point(p[0] * width, p[1] * height) }
    function un(p) { return [p.x / width, p.y / height] }

    component Line: Rectangle {
        property point at
        property real turn
        width: 6000; height: Theme.px(1.5) + 2
        x: at.x - width / 2; y: at.y - height / 2
        rotation: turn
        color: Theme.textPrimary
        border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.45)       // (to stand out on a bright photo too)
        antialiasing: true
    }
    Item {
        anchors.fill: parent
        clip: true
        Repeater {
            model: o.m && (!o.making || area.made) ? o.m.parts : []
            delegate: Item {
                id: part
                required property var modelData
                readonly property bool lin: modelData.kind === "linear"
                readonly property bool rad: modelData.kind === "radial"
                readonly property point a: lin ? o.px(modelData.start) : rad ? o.px(modelData.center) : Qt.point(0, 0)
                readonly property point b: lin ? o.px(modelData.end) : rad ? o.px(modelData.tip) : Qt.point(0, 0)
                readonly property point s: rad ? o.px(modelData.side) : Qt.point(0, 0)
                readonly property real turn: Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI
                Line { visible: part.lin; at: part.a; turn: part.turn + 90 }
                Line { visible: part.lin; at: Qt.point((part.a.x + part.b.x) / 2, (part.a.y + part.b.y) / 2); turn: part.turn + 90; opacity: 0.45 }
                Line { visible: part.lin; at: part.b; turn: part.turn + 90; opacity: 0.7 }
                Shape {
                    visible: part.rad
                    x: part.a.x; y: part.a.y
                    rotation: part.turn
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.rgba(0, 0, 0, 0.45); strokeWidth: Theme.px(1.5) + 2; fillColor: "transparent"
                        PathAngleArc { centerX: 0; centerY: 0; startAngle: 0; sweepAngle: 360; radiusX: line.radiusX; radiusY: line.radiusY }
                    }
                    ShapePath {
                        strokeColor: Theme.textPrimary; strokeWidth: Theme.px(1.5); fillColor: "transparent"
                        PathAngleArc { id: line; centerX: 0; centerY: 0; startAngle: 0; sweepAngle: 360
                                       radiusX: Math.max(1, Math.hypot(part.b.x - part.a.x, part.b.y - part.a.y)); radiusY: Math.max(1, Math.hypot(part.s.x - part.a.x, part.s.y - part.a.y)) }
                    }
                }
            }
        }
    }
    Repeater {
        model: o.grips
        delegate: Rectangle {
            required property var modelData
            readonly property bool mid: modelData.key === "both" || modelData.key === "center"
            width: Theme.px(mid ? 14 : 12); height: width; radius: width / 2
            x: modelData.at.x - width / 2; y: modelData.at.y - height / 2
            color: mid ? Theme.primary : Theme.textPrimary
            border.width: Theme.px(2); border.color: Theme.base
        }
    }
    // the other masks: a pin where each is
    Repeater {
        model: o.making || o.painting ? [] : o.develop.masks.filter(q => q.id !== o.develop.mask)
        delegate: Rectangle {
            id: pin
            required property var modelData
            readonly property var q: modelData.parts[0] || ({})
            readonly property var at: q.center || (q.start ? [(q.start[0] + q.end[0]) / 2, (q.start[1] + q.end[1]) / 2] : null)
            visible: at !== null
            z: 2
            width: Theme.px(16); height: width; radius: width / 2
            x: at ? at[0] * o.width - width / 2 : 0
            y: at ? at[1] * o.height - height / 2 : 0
            color: pm.containsMouse ? Theme.primary : Theme.solidRaised
            border.width: Theme.px(2); border.color: Theme.textPrimary
            MouseArea { id: pm; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: o.develop.run("mask.select", { id: pin.modelData.id }) }
            Tip { target: pm; text: pin.modelData.name }
        }
    }
    // the brush: its size, and inside it where it starts to fade
    Rectangle {
        id: tip
        readonly property real r: Math.max(2, o.app.brush.size * o.unit)
        visible: o.painting && area.containsMouse && area.over < 0 && !area.grip
        x: area.mouseX - r; y: area.mouseY - r; width: 2 * r; height: 2 * r; radius: r
        color: "transparent"
        border.width: Theme.px(1.5); border.color: Theme.textPrimary
        antialiasing: true
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.5); antialiasing: true }
        Rectangle { anchors.centerIn: parent; width: parent.width * (1 - o.app.brush.feather / 100); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.soft(Theme.textPrimary, 0.6); antialiasing: true }
        Icon { visible: area.erasing; anchors.centerIn: parent; name: "eraser"; size: Theme.px(14) }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: o.making || o.painting ? 0 : -Theme.px(40)        // a handle may stand outside
        hoverEnabled: true
        preventStealing: true
        property int over: -1
        property var grip: null
        property var was: null
        property point from
        property bool erasing: o.app.brush.erase
        property bool made: false
        readonly property real off: o.making || o.painting ? 0 : Theme.px(40)
        cursorShape: o.making ? Qt.CrossCursor : over >= 0 ? Qt.SizeAllCursor : o.painting ? Qt.BlankCursor : Qt.ArrowCursor
        function at(m) { return Qt.point(m.x - off, m.y - off) }
        function hit(p) {
            let best = -1, d = Theme.px(13);
            o.grips.forEach((g, i) => { const e = Math.hypot(g.at.x - p.x, g.at.y - p.y); if (e < d) { d = e; best = i } });
            return best;
        }
        // (the engine takes the stroke so far each time, in place of what it had of it)
        function dab(more) {
            const b = o.app.brush;
            o.develop.run("mask.brushStroke", { points: o.stroke.map(o.un), size: b.size, feather: b.feather, flow: b.flow, density: b.density, erase: erasing, autoMask: b.autoMask, "continue": more });
        }
        onPressed: (m) => {
            const p = at(m), i = o.making ? -1 : hit(p);
            from = p;
            made = false;
            if (o.making) { o.develop.begin("New mask"); return; }
            if (i >= 0) {
                grip = o.grips[i];
                const q = o.m.parts[grip.part];
                was = q.kind === "linear" ? { a: o.px(q.start), b: o.px(q.end) } : { a: o.px(q.center), b: o.px(q.tip), ry: q.ry };
                o.develop.begin("Move mask");
                return;
            }
            if (o.painting) {
                erasing = o.app.brush.erase || !!(m.modifiers & Qt.AltModifier);
                o.develop.begin(erasing ? "Erase from mask" : "Brush");
                o.stroke = [p];
                dab(false);
                return;
            }
            m.accepted = false;         // nothing here to hold: the photo under it moves
        }
        onPositionChanged: (m) => {
            const p = at(m);
            if (!pressed) { over = hit(p); return; }
            if (o.making) {
                if (!made && Math.hypot(p.x - from.x, p.y - from.y) < 5) return;
                const lin = o.making.kind === "linear";
                const shape = lin ? { start: o.un(from), end: o.un(p) } : { center: o.un(from), tip: o.un(p), ry: Math.hypot(p.x - from.x, p.y - from.y) / o.unit * 0.75 };
                if (!made) {
                    made = true;
                    const what = Object.assign({ kind: o.making.kind }, shape);
                    if (o.making.op.length) { what.op = o.making.op; what.id = o.m.id; }
                    o.develop.run(o.making.op.length ? "mask.addComponent" : "mask.add", what);
                    grip = { part: o.making.op.length ? o.m.parts.length : 0 };
                } else {
                    o.develop.run("mask.shape", Object.assign({ part: grip.part }, shape));
                }
            } else if (grip) {
                const dx = p.x - from.x, dy = p.y - from.y, a = was.a, b = was.b, s = { part: grip.part };
                const moved = (q) => o.un(Qt.point(q.x + dx, q.y + dy));
                if (grip.key === "start") { s.start = moved(a); s.end = o.un(b); }
                else if (grip.key === "end") { s.start = o.un(a); s.end = moved(b); }
                else if (grip.key === "both") { s.start = moved(a); s.end = moved(b); }
                else if (grip.key === "center") { s.center = moved(a); s.tip = moved(b); }
                else if (grip.key === "tip") { s.center = o.un(a); s.tip = moved(b); }
                else { s.center = o.un(a); s.tip = o.un(b); s.ry = Math.max(0.005, Math.hypot(p.x - a.x, p.y - a.y) / o.unit); }
                o.develop.run("mask.shape", s);
            } else if (o.painting && o.stroke.length) {
                const l = o.stroke[o.stroke.length - 1];
                if (Math.hypot(l.x - p.x, l.y - p.y) < Math.max(2, o.app.brush.size * o.unit / 6)) return;
                o.stroke = o.stroke.concat([p]);
                dab(true);
            }
        }
        onReleased: {
            if (o.making && made) o.app.making = null;
            made = false;
            grip = null;
            o.stroke = [];
            o.develop.end();
            erasing = Qt.binding(() => o.app.brush.erase);
        }
    }
}
