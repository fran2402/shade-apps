import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// How a strip's fader (or another control of it) moves over the whole film: points on a line. A
// click on the empty line makes one, dragging moves it, the right button takes it away.
Rectangle {
    id: l
    required property var app
    property string strip
    property string lane: "volume"          // volume, pan
    property var keys: []                   // [[time, value]]
    property real rest: 0                   // where it stands without any
    readonly property bool pan: lane === "pan"
    property int held: -1
    property var at: [0, 0]
    readonly property real end: app.hasSeq ? Math.max(1, app.seq.end) : 1
    readonly property var pts: held >= 0 ? keys.map((k, i) => i === held ? at : k) : keys
    function xOf(t) { return Theme.px(6) + t / end * (width - Theme.px(12)) }
    function tOf(x) { return Math.max(0, Math.min(end, Math.round(app.snapFrame((x - Theme.px(6)) / (width - Theme.px(12)) * end)))) }
    function yOf(v) { const h = height - Theme.px(12), k = pan ? (v + 100) / 200 : v <= -60 ? 0 : v > 0 ? 0.7 + 0.3 * Math.min(1, v / 15) : 0.7 * Math.pow(10, v / 40); return Theme.px(6) + (1 - k) * h }
    function vOf(y) { const k = Math.max(0, Math.min(1, 1 - (y - Theme.px(6)) / (height - Theme.px(12)))); return pan ? Math.round(k * 200 - 100) : k <= 0.02 ? -90 : Math.round((k > 0.7 ? (k - 0.7) / 0.3 * 15 : Math.max(-60, 40 * Math.log10(k / 0.7))) * 10) / 10 }
    function told(v) { return pan ? (v === 0 ? "middle" : Math.abs(Math.round(v)) + (v < 0 ? " left" : " right")) : v <= -60 ? "−∞ dB" : (v > 0 ? "+" : "") + v.toFixed(1) + " dB" }
    width: parent ? parent.width : 0; height: Theme.px(74)
    radius: Theme.rControl; color: Theme.inner; clip: true
    Accessible.role: Accessible.Chart; Accessible.name: strip + " " + lane + " over time"
    Rectangle { x: Theme.px(6); width: parent.width - 2 * x; y: l.yOf(0); height: 1; color: Theme.line }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: l.keys.length ? Theme.primary : Theme.textFaint; strokeWidth: Math.max(1, Theme.px(1.5)); fillColor: "transparent"
            PathSvg { path: { const p = l.pts, f = (v) => v.toFixed(1); if (!p.length) return "M0," + f(l.yOf(l.rest)) + " L" + l.width + "," + f(l.yOf(l.rest)); return "M0," + f(l.yOf(p[0][1])) + p.map(k => " L" + f(l.xOf(k[0])) + "," + f(l.yOf(k[1]))).join("") + " L" + l.width + "," + f(l.yOf(p[p.length - 1][1])) } }
        }
    }
    Rectangle { x: l.xOf(l.app.now) - width / 2; width: Math.max(1, Theme.px(1)); height: parent.height; color: Theme.textMuted }
    MouseArea { id: ground; anchors.fill: parent; cursorShape: Qt.CrossCursor; hoverEnabled: true; onClicked: (e) => l.app.run("mixer.setKeyframe", { strip: l.strip, lane: l.lane, time: l.tOf(e.x), value: l.vOf(e.y) }) }
    Repeater {
        model: l.keys.length
        delegate: Rectangle {
            id: k
            required property int index
            readonly property var p: l.pts[index] || [0, 0]
            x: l.xOf(p[0]) - width / 2; y: l.yOf(p[1]) - height / 2
            width: Theme.px(9); height: width; radius: width / 2
            color: ka.containsMouse || l.held === index ? Theme.primary : Theme.solidRaised; border.width: Math.max(1, Theme.px(1.5)); border.color: Theme.primary
            MouseArea {
                id: ka
                anchors.fill: parent; anchors.margins: -Theme.px(5)
                hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.SizeAllCursor
                property bool went: false
                onPressed: (e) => { went = false; if (e.button === Qt.RightButton) l.app.run("mixer.deleteKeyframe", { strip: l.strip, lane: l.lane, time: k.p[0] }); else { l.at = k.p; l.held = k.index } }
                onPositionChanged: (e) => { if (!(pressedButtons & Qt.LeftButton)) return; went = true; const q = mapToItem(l, e.x, e.y); l.at = [l.tOf(q.x), l.vOf(q.y)] }
                onReleased: (e) => {
                    if (e.button !== Qt.LeftButton) return;
                    const from = l.keys[k.index][0], to = l.at;
                    if (went) l.app.run("mixer.moveKeyframe", { strip: l.strip, lane: l.lane, time: from, newTime: to[0], value: to[1] }, () => l.held = -1); else { l.held = -1; l.app.seek(from) }
                }
            }
        }
    }
    Txt { visible: l.held >= 0; anchors.right: parent.right; anchors.margins: Theme.px(6); anchors.top: parent.top; text: l.told(l.at[1]); font.pixelSize: Theme.fsCaption }
}
