import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// How a setting of a track moves over time: points on a line. A click makes one, a drag moves it, the right
// button takes it away. `param` as the engine calls it: volume, pan, plugin:a:threshold.
Rectangle {
    id: l
    required property var app
    required property var line
    property var t: null
    property string param: "volume"
    readonly property var info: app.laneInfo(t, param)
    readonly property var kept: { const q = t ? t.lanes.find(x => x.param === l.param) : null; return q ? Array.from(q.points) : [] }
    property var draft: null
    readonly property var pts: draft || kept
    readonly property real lo: info.from
    readonly property real hi: info.to
    function yOf(v) { const m = Theme.px(7); return m + (1 - (Math.max(lo, Math.min(hi, v)) - lo) / (hi - lo)) * (height - 2 * m) }
    function vOf(y) { const m = Theme.px(7), k = Math.max(0, Math.min(1, 1 - (y - m) / (height - 2 * m))), v = lo + k * (hi - lo); return info.step ? Math.round(v / info.step) * info.step : v }
    function put(p, last) { app.tweak({ "do": "lane", track: t.id, param: param, points: p }, last) }
    color: Qt.rgba(0, 0, 0, 0.3)
    clip: true
    Rectangle { width: parent.width; height: 1; color: Theme.hair }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: l.kept.length || l.draft ? l.app.trackInk(l.t) : Theme.textFaint; strokeWidth: Math.max(1, Theme.px(1.5)); fillColor: "transparent"
            PathSvg { path: { const p = l.pts, w = l.width, x = (t) => Math.max(-1e5, Math.min(1e5, l.line.xOf(t))).toFixed(1), y = (v) => l.yOf(v).toFixed(1); if (!p.length) return "M0 " + y(l.info.value) + "L" + w + " " + y(l.info.value); return "M" + Math.min(0, x(p[0][0])) + " " + y(p[0][1]) + p.map(q => "L" + x(q[0]) + " " + y(q[1])).join("") + "L" + Math.max(w, x(p[p.length - 1][0])) + " " + y(p[p.length - 1][1]) } }
        }
    }
    Repeater { model: l.pts.length; delegate: Rectangle { required property int index; readonly property var p: l.pts[index] || [0, 0]; width: Theme.px(9); height: width; radius: width / 2; color: index === area.at ? Theme.textPrimary : Theme.solidRaised; border.width: Theme.px(2); border.color: l.app.trackInk(l.t); x: l.line.xOf(p[0]) - width / 2; y: l.yOf(p[1]) - height / 2 } }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: at >= 0 ? Qt.SizeAllCursor : Qt.CrossCursor
        property int at: -1
        property bool went: false
        function near(e) { return l.pts.findIndex(p => Math.abs(l.line.xOf(p[0]) - e.x) < Theme.px(7) && Math.abs(l.yOf(p[1]) - e.y) < Theme.px(9)) }
        onPressed: (e) => {
            const i = near(e);
            went = false;
            if (e.button === Qt.RightButton) { if (i >= 0) l.put(l.kept.filter((p, n) => n !== i), true); at = -1; return }
            const p = l.kept.map(q => [q[0], q[1]]);
            if (i < 0) { const t = Math.round(l.line.timeAt(e.x)); p.push([t, l.vOf(e.y)]); p.sort((a, b) => a[0] - b[0]); l.draft = p; at = p.findIndex(q => q[0] === t); went = true } else { l.draft = p; at = i }
        }
        onPositionChanged: (e) => {
            if (!(pressedButtons & Qt.LeftButton) || at < 0) { at = near(e); return }
            went = true;
            const p = l.draft.slice(), a = at > 0 ? p[at - 1][0] + 1 : 0, b = at < p.length - 1 ? p[at + 1][0] - 1 : Infinity;
            p[at] = [Math.max(a, Math.min(b, l.line.snap(l.line.timeAt(Math.max(0, e.x))))), e.modifiers & Qt.ShiftModifier ? p[at][1] : l.vOf(e.y)];
            l.line.snapped = -1;
            l.draft = p;
            l.put(p, false);
        }
        onReleased: (e) => { if (e.button === Qt.LeftButton && went) l.put(l.draft, true); hold.restart() }
    }
    Timer { id: hold; interval: 300; onTriggered: if (!area.pressed) l.draft = null }
    Txt { visible: area.at >= 0 && l.pts[area.at] !== undefined; readonly property var p: l.pts[area.at] || [0, 0]; x: Math.min(l.width - width - 4, l.line.xOf(p[0]) + Theme.px(10)); y: Math.max(0, Math.min(l.height - height, l.yOf(p[1]) - height / 2)); text: visible ? l.info.format(p[1]) : ""; font.pixelSize: Theme.fsCaption }
}
