import QtQuick
import Shade

// What is chosen, in the picture itself: move it, pull a corner for its size, the knob over it to
// turn it. The layers of a title each on their own; a mask by its points.
Item {
    id: h
    required property var app
    property real k: 1                      // window pixels in one of the film's
    readonly property var it: app.clip
    readonly property bool title: it.kind === "title"
    property var layers: []
    readonly property var fx: Array.from(it.effects || [])
    readonly property var motion: fx.find(e => e.id === "motion") || null
    function val(e, id, d) { const p = e ? Array.from(e.params).find(p => p.id === id) : null; return p && p.value !== null && p.value !== undefined ? p.value : d }
    readonly property bool inside: app.now >= it.s && app.now < it.s + it.d
    readonly property var mask: app.sel.mask && app.sel.mask.clip === it.id && fx[app.sel.mask.effect] ? fx[app.sel.mask.effect].masks[app.sel.mask.mask] || null : null
    function read() { if (title) app.look("graphics.list", { clip: it.id }, (v) => layers = v.layers || []); else layers = [] }
    onItChanged: read()
    Component.onCompleted: read()
    readonly property int chosen: app.sel.layers.length ? app.sel.layers[0] : -1

    // where the picture of the clip lies, in the film's pixels
    readonly property var pos: held && held.pos ? held.pos : val(motion, "position", [app.seq.w / 2, app.seq.h / 2])
    readonly property var anchor_: val(motion, "anchor", [it.w / 2, it.h / 2])
    readonly property bool uniform: val(motion, "uniform_scale", true) === true
    readonly property real sc: (held && held.scale ? held.scale : val(motion, "scale", 100)) / 100
    readonly property real scw: uniform ? sc : val(motion, "scale_width", 100) / 100
    readonly property real turn: held && held.turn !== undefined ? held.turn : val(motion, "rotation", 0)
    property var held: null
    function put(o, last) {
        held = last ? null : Object.assign({}, held || {}, o);
        const i = motion.i;
        if (o.pos) app.setParam(i, "position", o.pos, last);
        if (o.scale !== undefined) app.setParam(i, "scale", o.scale, last);
        if (o.turn !== undefined) app.setParam(i, "rotation", o.turn, last);
    }

    // ── a clip, or a title as a whole
    Item {
        id: box
        visible: h.inside && h.motion !== null && !h.mask && (!h.title || h.layers.length === 0)
        width: h.it.w * h.scw * h.k; height: h.it.h * h.sc * h.k
        x: (h.pos[0] - h.anchor_[0] * h.scw) * h.k; y: (h.pos[1] - h.anchor_[1] * h.sc) * h.k
        transform: Rotation { origin.x: h.anchor_[0] * h.scw * h.k; origin.y: h.anchor_[1] * h.sc * h.k; angle: h.turn }
        Rectangle { anchors.fill: parent; color: "transparent"; border.width: Math.max(1, Theme.px(1)); border.color: Theme.primary; opacity: 0.9 }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.SizeAllCursor
            property point was; property var base
            property bool moved: false
            onPressed: (e) => { was = mapToItem(h, e.x, e.y); base = h.pos; moved = false }
            function at(e) { const p = mapToItem(h, e.x, e.y); let dx = (p.x - was.x) / h.k, dy = (p.y - was.y) / h.k; if (e.modifiers & Qt.ShiftModifier) { if (Math.abs(dx) > Math.abs(dy)) dy = 0; else dx = 0 }
                let x = base[0] + dx, y = base[1] + dy; const cx = h.app.seq.w / 2, cy = h.app.seq.h / 2, near = Theme.px(6) / h.k; if (Math.abs(x - cx) < near) x = cx; if (Math.abs(y - cy) < near) y = cy; h.lineX = x === cx && moved; h.lineY = y === cy && moved; return [Math.round(x * 10) / 10, Math.round(y * 10) / 10] }
            onPositionChanged: (e) => { if (!moved && Math.hypot(mapToItem(h, e.x, e.y).x - was.x, mapToItem(h, e.x, e.y).y - was.y) < 3) return; moved = true; h.put({ pos: at(e) }, false) }
            onReleased: (e) => { if (moved) h.put({ pos: at(e) }, true); h.lineX = h.lineY = false; h.app.back(true) }
            onDoubleClicked: h.app.toggle("program")
        }
        Repeater {
            model: 4
            delegate: Knob_ {
                required property int index
                x: (index % 2 ? box.width : 0) - width / 2; y: (index > 1 ? box.height : 0) - height / 2
                cursor: index === 0 || index === 3 ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                property real far; property real was
                onTook: (p) => { far = Math.hypot(p.x - h.pos[0] * h.k, p.y - h.pos[1] * h.k); was = h.sc * 100 }
                onPulled: (p, last) => h.put({ scale: Math.round(Math.max(1, was * Math.hypot(p.x - h.pos[0] * h.k, p.y - h.pos[1] * h.k) / Math.max(1, far)) * 10) / 10 }, last)
            }
        }
        Rectangle { x: box.width / 2; y: -Theme.px(20); width: 1; height: Theme.px(20); color: Theme.primary }
        Knob_ {
            round: true
            x: box.width / 2 - width / 2; y: -Theme.px(20) - height / 2
            cursor: Qt.CrossCursor
            property real base; property real was
            function dir(p) { return Math.atan2(p.y - h.pos[1] * h.k, p.x - h.pos[0] * h.k) * 180 / Math.PI }
            onTook: (p) => { base = dir(p); was = h.turn }
            onPulled: (p, last, e) => { let a = was + dir(p) - base; a = ((a + 180) % 360 + 360) % 360 - 180; h.put({ turn: e.modifiers & Qt.ShiftModifier ? Math.round(a / 15) * 15 : Math.round(a * 10) / 10 }, last) }
        }
    }
    property bool lineX: false
    property bool lineY: false
    Rectangle { visible: h.lineX; x: h.width / 2; width: 1; height: h.height; color: Theme.tertiary }
    Rectangle { visible: h.lineY; y: h.height / 2; height: 1; width: h.width; color: Theme.tertiary }

    // ── the layers of a title
    Repeater {
        model: h.inside && h.title && !h.mask ? h.layers.length : 0
        delegate: Item {
            id: ly
            required property int index
            readonly property var l: h.layers[h.layers.length - 1 - index] || ({ quad: [[0, 0], [0, 0], [0, 0], [0, 0]], layer: -1, position: [0, 0], enabled: false })
            readonly property var q: l.quad
            readonly property bool on: l.layer === h.chosen
            property real dx: 0
            property real dy: 0
            visible: l.enabled !== false
            // a turned layer: from its first corner, along its upper edge
            readonly property real ang: Math.atan2(q[1][1] - q[0][1], q[1][0] - q[0][0]) * 180 / Math.PI
            x: q[0][0] * h.k + dx; y: q[0][1] * h.k + dy
            width: Math.hypot(q[1][0] - q[0][0], q[1][1] - q[0][1]) * h.k; height: Math.hypot(q[3][0] - q[0][0], q[3][1] - q[0][1]) * h.k
            transform: Rotation { angle: ly.ang }
            Rectangle { anchors.fill: parent; color: "transparent"; border.width: ly.on || lm.containsMouse ? Math.max(1, Theme.px(1)) : 0; border.color: ly.on ? Theme.primary : Theme.soft(Theme.textPrimary, 0.7) }
            MouseArea {
                id: lm
                anchors.fill: parent; anchors.margins: -Theme.px(4)
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SizeAllCursor
                property point was
                property bool moved: false
                onPressed: (e) => { was = mapToItem(h, e.x, e.y); moved = false; if (!ly.on) h.app.run("graphics.selectLayer", { clip: h.it.id, layers: [ly.l.layer] }) }
                onPositionChanged: (e) => { if (!pressed) return; const p = mapToItem(h, e.x, e.y); if (!moved && Math.hypot(p.x - was.x, p.y - was.y) < 3) return; moved = true; ly.dx = p.x - was.x; ly.dy = e.modifiers & Qt.ShiftModifier ? 0 : p.y - was.y }
                onReleased: { if (moved) { const d = [ly.dx / h.k, ly.dy / h.k]; h.app.run("graphics.moveLayers", { clip: h.it.id, layers: [ly.l.layer], delta: d }, () => { ly.dx = 0; ly.dy = 0 }) } if (!writer.visible) h.app.back(true) }
                onDoubleClicked: if (ly.l.kind === "text") writer.start(ly.l, ly)
            }
            Knob_ {
                visible: ly.on
                x: parent.width - width / 2; y: parent.height - height / 2
                cursor: Qt.SizeFDiagCursor
                property real far; property real was
                function away(p) { return Math.max(1, Math.hypot(p.x - ly.q[0][0] * h.k, p.y - ly.q[0][1] * h.k)) }
                onTook: (p) => { far = away(p); was = ly.l.scale }
                onPulled: (p, last) => h.app.live("graphics.set", { clip: h.it.id, layer: ly.l.layer, props: { scale: Math.round(Math.max(2, was * away(p) / far)) } }, last)
            }
        }
    }
    Rectangle {
        id: writer
        property var l: null
        function start(layer, at) { l = layer; edit.text = layer.text || ""; x = Math.max(0, Math.min(h.width - width, at.x)); y = Math.max(0, Math.min(h.height - Theme.px(60), at.y + at.height + Theme.px(6))); visible = true; edit.forceActiveFocus(); edit.selectAll() }
        function keep() { if (!visible) return; visible = false; if (l && edit.text !== l.text) h.app.run("graphics.setText", { clip: h.it.id, layer: l.layer, text: edit.text }); h.app.back(true) }
        visible: false
        width: Theme.px(280); height: edit.implicitHeight + Theme.s4
        radius: Theme.rControl; color: Theme.panelSolid; border.width: 1; border.color: Theme.primary
        TextEdit { id: edit; anchors.fill: parent; anchors.margins: Theme.s2; wrapMode: TextEdit.Wrap; color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody; onActiveFocusChanged: if (!activeFocus) writer.keep()
            Keys.onEscapePressed: writer.keep()
            Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ShiftModifier) e.accepted = false; else writer.keep() } }
    }

    // ── a mask: in the clip's own pixels
    Item {
        id: ms
        visible: h.mask !== null && h.mask.path !== null && h.inside
        readonly property var pts: visible ? Array.from(h.mask.path.points) : []
        function toView(p) { const a = h.turn * Math.PI / 180, x = (p[0] - h.anchor_[0]) * h.scw, y = (p[1] - h.anchor_[1]) * h.sc; return Qt.point((h.pos[0] + x * Math.cos(a) - y * Math.sin(a)) * h.k, (h.pos[1] + x * Math.sin(a) + y * Math.cos(a)) * h.k) }
        function toClip(p) { const a = -h.turn * Math.PI / 180, x = p.x / h.k - h.pos[0], y = p.y / h.k - h.pos[1]; return [(x * Math.cos(a) - y * Math.sin(a)) / h.scw + h.anchor_[0], (x * Math.sin(a) + y * Math.cos(a)) / h.sc + h.anchor_[1]] }
        readonly property string line: {
            if (!pts.length) return "";
            const f = (p) => p.x.toFixed(1) + "," + p.y.toFixed(1), at = (q) => toView([q[0], q[1]]), out = (q) => toView([q[0] + q[4], q[1] + q[5]]), into = (q) => toView([q[0] + q[2], q[1] + q[3]]);
            let s = "M" + f(at(pts[0]));
            for (let i = 1; i <= pts.length; i++) { if (i === pts.length && !h.mask.path.closed) break; const a = pts[i - 1], b = pts[i % pts.length]; s += " C" + f(out(a)) + " " + f(into(b)) + " " + f(at(b)) }
            return s;
        }
        anchors.fill: parent
        Outline { anchors.fill: parent; path: ms.line }
        MouseArea {
            // inside: all of it
            readonly property var b: { let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9; for (const q of ms.pts) { const p = ms.toView(q); x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y) } return ms.pts.length ? [x0, y0, x1 - x0, y1 - y0] : [0, 0, 0, 0] }
            x: b[0]; y: b[1]; width: b[2]; height: b[3]
            preventStealing: true
            cursorShape: Qt.SizeAllCursor
            property var was
            onPressed: (e) => was = ms.toClip(mapToItem(h, e.x, e.y))
            function go(e, last) { const p = ms.toClip(mapToItem(h, e.x, e.y)), d = [p[0] - was[0], p[1] - was[1]]; was = p; h.app.live("masks.translate", { clip: h.it.id, effect: h.app.sel.mask.effect, mask: h.app.sel.mask.mask, delta: d }, last) }
            onPositionChanged: (e) => go(e, false)
            onReleased: (e) => { go(e, true); h.app.back(true) }
        }
        // between two points: one more
        Repeater {
            model: ms.visible && ms.pts.length < 40 ? h.mask.path.closed ? ms.pts.length : ms.pts.length - 1 : 0
            delegate: Knob_ {
                required property int index
                readonly property point p: { const a = ms.pts[index] || [0, 0, 0, 0, 0, 0], b = ms.pts[(index + 1) % ms.pts.length] || a, m = (i) => (a[i] + 3 * (a[i] + a[i + 4]) + 3 * (b[i] + b[i + 2]) + b[i]) / 8; return ms.toView([m(0), m(1)]) }
                small: true
                x: p.x - width / 2; y: p.y - height / 2
                cursor: Qt.PointingHandCursor
                onTapped: h.app.run("masks.addVertex", { clip: h.it.id, effect: h.app.sel.mask.effect, mask: h.app.sel.mask.mask, after: index, split: 0.5 })
            }
        }
        Repeater {
            model: ms.pts.length
            delegate: Knob_ {
                id: vx
                required property int index
                readonly property point p: ms.toView(ms.pts[index] || [0, 0])
                x: p.x - width / 2; y: p.y - height / 2
                cursor: Qt.CrossCursor
                onPulled: (p, last) => h.app.live("masks.moveVertex", { clip: h.it.id, effect: h.app.sel.mask.effect, mask: h.app.sel.mask.mask, vertex: index, to: ms.toClip(p) }, last)
                onMenu: (x, y) => { const a = h.app, o = { clip: h.it.id, effect: a.sel.mask.effect, mask: a.sel.mask.mask, vertex: index }; a.menuAt(vx, x, y, [{ text: "toggle smooth point", icon: "=makesmooth", key: "double-click", run: () => a.run("masks.toggleVertexSmooth", o) }, { text: "round corner", icon: "=converttoshape", run: () => a.run("masks.roundCorners", { clip: o.clip, effect: o.effect, mask: o.mask, radius: 40, vertices: [o.vertex] }) }, null, { text: "delete point", icon: "trash", enabled: ms.pts.length > 3, run: () => a.run("masks.removeVertex", o) }]) }
                onTwice: h.app.run("masks.toggleVertexSmooth", { clip: h.it.id, effect: h.app.sel.mask.effect, mask: h.app.sel.mask.mask, vertex: index })
            }
        }
    }

    component Knob_: Rectangle {
        id: kn
        property bool round: false
        property int cursor: Qt.ArrowCursor
        signal took(point p)
        signal pulled(point p, bool last, var e)
        signal twice()
        signal tapped()
        signal menu(real x, real y)
        property bool small: false
        opacity: small && !ka.containsMouse ? 0.6 : 1
        width: Theme.px(small ? 6 : 9); height: width; radius: round ? width / 2 : Theme.px(2)
        color: ka.pressed ? Theme.primary : Theme.textPrimary
        border.width: Math.max(1, Theme.px(1.5)); border.color: Theme.primary
        MouseArea {
            id: ka
            anchors.fill: parent; anchors.margins: -Theme.px(6)
            preventStealing: true
            cursorShape: kn.cursor
            property bool moved: false
            property point at
            hoverEnabled: kn.small
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: (e) => { moved = false; if (e.button === Qt.RightButton) { kn.menu(e.x, e.y); return } at = Qt.point(e.x, e.y); kn.took(mapToItem(h, e.x, e.y)) }
            onPositionChanged: (e) => { if (!(pressedButtons & Qt.LeftButton)) return; if (!moved && Math.hypot(e.x - at.x, e.y - at.y) < 2) return; moved = true; kn.pulled(mapToItem(h, e.x, e.y), false, e) }
            onReleased: (e) => { if (e.button !== Qt.LeftButton) return; if (!moved) kn.tapped(); else kn.pulled(mapToItem(h, e.x, e.y), true, e); h.app.back(true) }
            onDoubleClicked: kn.twice()
        }
    }
}
