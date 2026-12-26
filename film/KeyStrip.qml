import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// How a setting moves over the clip: its values as a line, its keys on it to drag. A click goes to
// that moment; what a key does between it and the next is behind the right button.
Rectangle {
    id: s
    required property var app
    property int effect: 0
    property var p: ({ id: "", keys: [] })
    readonly property var it: app.clip
    readonly property real sp: Math.abs(it.speed || 1) || 1
    readonly property real a: it["in"]
    readonly property real span: Math.max(1, it.d * sp)
    readonly property var keys: Array.from(p.keys || [])
    property int held: -1
    property var many: []                   // the times of the ones chosen with Shift
    onKeysChanged: many = many.filter(t => keys.some(k => k.t === t))
    function refs() { return many.map(t => ({ clip: it.id, effect: effect, param: p.id, time: t })) }
    property real heldT: 0
    function xOf(t) { const k = (t - a) / span; return (it.rev ? 1 - k : k) * (width - Theme.px(12)) + Theme.px(6) }
    function tOf(x) { const k = Math.max(0, Math.min(1, (x - Theme.px(6)) / (width - Theme.px(12)))); return a + (it.rev ? 1 - k : k) * span }
    function seekTo(t) { app.seek(app.snapFrame(it.s + (it.rev ? a + span - t : t - a) / sp)) }
    // numbers as heights; the length of a point
    readonly property var heights: {
        const v = keys.map(k => typeof k.v === "number" ? k.v : Array.isArray(k.v) || k.v && k.v.length === 2 ? Math.hypot(k.v[0], k.v[1]) : 0);
        const lo = Math.min.apply(null, v), hi = Math.max.apply(null, v);
        return v.map(x => hi - lo < 1e-9 ? height / 2 : height - Theme.px(8) - (x - lo) / (hi - lo) * (height - Theme.px(16)));
    }
    width: parent ? parent.width : 0; height: Theme.px(38)
    radius: Theme.rControl; color: Theme.inner; clip: true
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.soft(Theme.primary, 0.8); strokeWidth: Math.max(1, Theme.px(1.5)); fillColor: "transparent"
            PathSvg {
                path: {
                    const n = s.keys.length, f = (v) => v.toFixed(1);
                    if (!n) return "";
                    const X = (i) => s.xOf(i === s.held ? s.heldT : s.keys[i].t), Y = (i) => s.heights[i] || 0;
                    let q = "M0," + f(Y(0)) + " L" + f(X(0)) + "," + f(Y(0));
                    for (let i = 0; i < n - 1; i++) {
                        const how = s.keys[i].how, next = s.keys[i + 1].how, x0 = X(i), x1 = X(i + 1), y0 = Y(i), y1 = Y(i + 1);
                        if (how === "Hold") q += " L" + f(x1) + "," + f(y0) + " L" + f(x1) + "," + f(y1);
                        else if (how === "Linear" && (next === "Linear" || next === "Hold")) q += " L" + f(x1) + "," + f(y1);
                        else q += " C" + f(x0 + (x1 - x0) * (how === "Linear" ? 0.1 : 0.4)) + "," + f(y0) + " " + f(x1 - (x1 - x0) * (next === "Linear" ? 0.1 : 0.4)) + "," + f(y1) + " " + f(x1) + "," + f(y1);
                    }
                    return q + " L" + f(s.width) + "," + f(Y(n - 1));
                }
            }
        }
    }
    Rectangle { x: s.xOf(s.it.t) - width / 2; width: Math.max(1, Theme.px(1)); height: parent.height; color: Theme.textMuted }
    MouseArea { anchors.fill: parent; preventStealing: true; cursorShape: Qt.PointingHandCursor; onPressed: (e) => s.seekTo(s.tOf(e.x)); onPositionChanged: (e) => s.seekTo(s.tOf(e.x)) }
    Repeater {
        model: s.keys.length
        delegate: Rectangle {
            id: key
            required property int index
            readonly property var k: s.keys[index] || ({ t: 0, how: "" })
            readonly property bool here: Math.abs(k.t - s.it.t) < s.app.fd * s.sp / 2
            x: s.xOf(s.held === index ? s.heldT : k.t) - width / 2; y: (s.heights[index] || 0) - height / 2
            width: Theme.px(9); height: width; rotation: k.how === "Hold" ? 0 : 45; radius: k.how === "Linear" || k.how === "Hold" ? Theme.px(1) : width / 2
            color: s.many.indexOf(k.t) >= 0 ? Theme.textPrimary : here || ka.containsMouse ? Theme.primary : Theme.solidRaised; border.width: Math.max(1, Theme.px(1.5)); border.color: Theme.primary
            MouseArea {
                id: ka
                anchors.fill: parent; anchors.margins: -Theme.px(5)
                hoverEnabled: true; preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.SizeHorCursor
                property bool moved: false
                onPressed: (e) => { moved = false; if (e.button === Qt.RightButton) { key.menu(e.x, e.y); return } s.held = key.index; s.heldT = key.k.t }
                onPositionChanged: (e) => { if (!(pressedButtons & Qt.LeftButton)) return; moved = true; s.heldT = s.a + s.app.snapFrame((s.tOf(mapToItem(s, e.x, 0).x) - s.a) / s.sp) * s.sp }
                onReleased: (e) => {
                    if (e.button !== Qt.LeftButton) return;
                    const from = key.k.t, to = Math.round(s.heldT);
                    if (!moved && e.modifiers & Qt.ShiftModifier) { s.held = -1; s.many = s.many.indexOf(from) >= 0 ? s.many.filter(t => t !== from) : s.many.concat([from]); return }
                    if (moved && to !== from && s.many.length > 1 && s.many.indexOf(from) >= 0) { s.app.run("effects.moveKeyframes", { keyframes: s.refs(), delta: Math.round((to - from) / s.sp) * (s.it.rev ? -1 : 1) }, () => { s.held = -1; s.many = [] }); return }
                    if (!moved) s.many = [];
                    if (moved && to !== from) s.app.run("effects.moveKeyframe", { clip: s.it.id, effect: s.effect, param: s.p.id, mediaTime: from, to: to }, () => s.held = -1); else { s.held = -1; if (!moved) s.seekTo(from) }
                }
            }
            function menu(x, y) {
                const a = s.app, o = { clip: s.it.id, effect: s.effect, param: s.p.id, mediaTime: key.k.t };
                const w = (n, v, had) => ({ text: n, icon: had === key.k.how ? "check" : "", run: () => a.run("effects.setInterpolation", Object.assign({ interpolation: v }, o)) });
                if (s.many.length > 1 && s.many.indexOf(key.k.t) >= 0) { a.menuAt(key, x, y, [{ text: "delete selected keyframes: " + s.many.length, icon: "trash", run: () => a.run("effects.deleteKeyframes", { keyframes: s.refs() }, () => s.many = []) }]); return }
                a.menuAt(key, x, y, [w("linear", "linear", "Linear"), w("auto Bézier", "autoBezier", "AutoBezier"), w("ease in", "easeIn", "EaseIn"), w("ease out", "easeOut", "EaseOut"), w("Bézier", "bezier", "Bezier"), w("hold", "hold", "Hold"), null, { text: "delete", icon: "trash", run: () => a.run("effects.deleteKeyframe", o) }]);
            }
        }
    }
}
