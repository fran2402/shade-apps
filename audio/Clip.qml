import QtQuick
import QtQuick.Shapes
import Shade

// A stretch of a source on a track: its name, its wave, its fades, the line of its gain. Only the part in
// sight is as wide as an item: at the level of samples a clip would be millions of pixels.
Item {
    id: k
    required property var app
    required property var line
    property var row: null
    property var given: null
    readonly property var c: given ? line.shown(given) : ({ id: 0, name: "", start: 0, length: 1, offset: 0, stretch: 1, source: 0, kind: "", gain: 0, env: [], channels: 1, fadeIn: { length: 0 }, fadeOut: { length: 0 } })
    readonly property var t: row ? row.t : ({ id: 0, kind: "", channels: 1, mute: false })
    readonly property bool solo: line.solo !== null
    readonly property bool chosen: app.chosenClips.has(c.id)
    readonly property color ink: app.trackInk(t)
    readonly property bool dim: c.muted === true || t.mute === true
    readonly property real cap: row ? line.capOf(row) : 0
    readonly property real x0: line.xOf(c.start)
    readonly property real x1: line.xOf(c.start + c.length)
    visible: given !== null && row !== null && width > 0
    x: Math.max(-4, x0); width: Math.max(1, Math.min(line.lanesW + 4, x1) - x)
    y: row ? row.y : 0; height: row ? row.h : 0
    z: line.moved.has(c.id) ? 2 : 0
    opacity: line.moved.has(c.id) ? 0.85 : dim ? 0.45 : 1
    clip: true
    Rectangle {
        anchors.fill: parent; anchors.leftMargin: k.x0 < -4 ? -8 : 0; anchors.rightMargin: k.x1 > k.line.lanesW + 4 ? -8 : 0
        radius: Theme.px(3)
        color: k.solo ? "transparent" : Theme.soft(k.ink, 0.13)
        border.width: k.solo && k.row && k.row.t.clips.length < 2 ? 0 : k.chosen ? Theme.selOutline : 1
        border.color: k.chosen ? Theme.primary : Theme.soft(k.ink, 0.55)
    }
    Rectangle {
        visible: k.cap > 0
        x: 1; y: 1; width: parent.width - 2; height: k.cap - 1
        color: Theme.soft(k.ink, k.chosen ? 0.42 : 0.26)
        Icon { id: li; visible: k.c.locked === true || k.c.missing === true; x: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; name: k.c.missing ? "warning" : "lock-simple"; size: Theme.px(10); color: Theme.textPrimary }
        Txt { x: Math.max(li.visible ? Theme.px(18) : Theme.px(6), 0); width: parent.width - x - Theme.px(4); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: k.c.name + (Math.abs(k.c.gain) > 0.05 ? "   " + k.app.dB(k.c.gain) + " dB" : ""); textFormat: Text.PlainText; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
    }
    Item {
        id: body
        y: k.cap; width: parent.width; height: parent.height - y
        Txt { visible: k.c.missing === true && parent.width > Theme.px(90); anchors.centerIn: parent; text: "Missing file"; color: Theme.orange; font.pixelSize: Theme.fsSmall }
        Rectangle { visible: k.c.kind === "midi"; anchors.fill: parent; anchors.margins: Theme.px(6); radius: Theme.px(2); color: Theme.soft(k.ink, 0.3) }
        Repeater {
            model: k.c.kind === "audio" && k.c.source && !k.c.missing ? k.t.channels : 0
            delegate: Item {
                id: ch
                required property int index
                y: Math.round(body.height * index / k.t.channels); width: body.width; height: Math.round(body.height / k.t.channels)
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.soft(k.ink, 0.3) }
                Wave {
                    readonly property real away: (Math.max(0, k.line.timeAt(k.x) - k.c.start))        // samples of the clip left of the edge
                    x: Math.max(0, k.x0 - k.x); width: Math.max(1, Math.min(k.width - x, k.x1 - k.x - x)); height: parent.height - 1
                    office: k.app.engine; epoch: k.app.doc.epoch; source: k.c.source || 0; channel: Math.min(ch.index, k.c.channels - 1)
                    from: k.c.offset + (k.x0 < k.x ? (k.line.west + k.x * k.line.spp - k.c.start) / k.c.stretch : 0); span: width * k.line.spp / k.c.stretch
                    gain: Math.pow(10, k.c.gain / 20) * (k.t.invert ? -1 : 1)
                    envelope: { const e = k.c.env; if (!e.length) return []; const a = k.x0 < k.x ? k.line.west + k.x * k.line.spp - k.c.start : 0, w = width * k.line.spp; return e.map(p => [(p[0] - a) / w, p[1]]) }
                    color: k.ink
                }
                Rectangle { visible: ch.index > 0; width: parent.width; height: 1; color: Theme.soft(k.solo ? Theme.textPrimary : k.ink, 0.22) }
            }
        }
        // the fades: what they take away lies in the shade
        component FadeLine: Shape {
            id: f
            property var fade: ({ length: 0, shape: "Linear", bend: 0 })
            property bool out: false
            readonly property real w: fade.length / k.line.spp
            visible: fade.length > 0 && w > 1 && k.c.kind === "audio"
            x: out ? k.x1 - k.x - w : k.x0 - k.x; width: w; height: body.height
            preferredRendererType: Shape.CurveRenderer
            readonly property string curve: {
                const h = height, n = 24, s = String(fade.shape).toLowerCase(), at = (t) => { const v = /equal/.test(s) ? Math.sin(t * Math.PI / 2) : /^s/.test(s) ? 0.5 - 0.5 * Math.cos(t * Math.PI) : /exp/.test(s) ? t * t * t : /log/.test(s) ? 1 - Math.pow(1 - t, 3) : t; return Math.pow(v, Math.pow(2, -2 * (fade.bend || 0))) };
                let p = "";
                for (let i = 0; i <= n; i++) { const t = i / n; p += (i ? "L" : "M") + (t * w).toFixed(1) + " " + (h * (1 - at(out ? 1 - t : t))).toFixed(1) }
                return p;
            }
            ShapePath { strokeColor: "transparent"; fillColor: Qt.rgba(0, 0, 0, 0.34); PathSvg { path: f.visible ? f.curve + "L" + f.w + " 0L0 0Z" : "M0 0" } }
            ShapePath { strokeColor: Theme.textPrimary; strokeWidth: Math.max(1, Theme.px(1.2)); fillColor: "transparent"; PathSvg { path: f.visible ? f.curve : "M0 0" } }
        }
        FadeLine { fade: k.c.fadeIn }
        FadeLine { fade: k.c.fadeOut; out: true }
        // the gain over the clip
        Shape {
            visible: k.app.gainLine && k.c.kind === "audio"
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.yellow; strokeWidth: Math.max(1, Theme.px(1.4)); fillColor: "transparent"
                PathSvg { path: { if (!k.app.gainLine) return "M0 0"; const e = k.c.env, y = (v) => k.line.gainY(k.c.gain + v, body.height).toFixed(1), x = (t) => Math.max(-1e5, Math.min(1e5, k.line.xOf(k.c.start + t) - k.x)).toFixed(1); if (!e.length) return "M" + x(0) + " " + y(0) + "L" + x(k.c.length) + " " + y(0); return "M" + x(0) + " " + y(e[0][1]) + e.map(p => "L" + x(p[0]) + " " + y(p[1])).join("") + "L" + x(k.c.length) + " " + y(e[e.length - 1][1]) } }
            }
        }
        Repeater { model: k.app.gainLine ? k.c.env.length : 0; delegate: Rectangle { required property int index; readonly property var p: k.c.env[index] || [0, 0]; width: Theme.px(8); height: width; radius: width / 2; color: Theme.base; border.width: Theme.px(2); border.color: Theme.yellow; x: k.line.xOf(k.c.start + p[0]) - k.x - width / 2; y: k.line.gainY(k.c.gain + p[1], body.height) - height / 2 } }
    }
    // where the fades are pulled
    readonly property bool handles: c.kind === "audio" && (x1 - x0) > Theme.px(36) && (chosen || solo || hov.hovered)
    HoverHandler { id: hov }
    Rectangle { visible: k.handles; x: k.x0 - k.x + k.c.fadeIn.length / k.line.spp - (k.c.fadeIn.length ? width / 2 : 0); y: 1; width: Theme.px(9); height: width; radius: Theme.px(2); color: Theme.textPrimary; border.width: 1; border.color: Theme.base }
    Rectangle { visible: k.handles; x: k.x1 - k.x - k.c.fadeOut.length / k.line.spp - (k.c.fadeOut.length ? width / 2 : width); y: 1; width: Theme.px(9); height: width; radius: Theme.px(2); color: Theme.textPrimary; border.width: 1; border.color: Theme.base }
}
