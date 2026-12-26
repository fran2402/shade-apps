import QtQuick
import Shade

// The part that will stay: drag its edges and corners, or the whole of it. It may reach past the
// picture, which makes the canvas larger. Enter keeps it, Esc leaves things as they were.
Item {
    id: cv
    required property var app
    required property Item board
    readonly property var r: app.crop
    readonly property real cx: Math.round((r.x - board.origin.x) * board.zoom)
    readonly property real cy: Math.round((r.y - board.origin.y) * board.zoom)
    readonly property real cw: Math.round(r.w * board.zoom)
    readonly property real ch: Math.round(r.h * board.zoom)
    readonly property var spots: [[0, 0], [1, 0], [0, 1], [1, 1], [0.5, 0], [0.5, 1], [0, 0.5], [1, 0.5]]

    component Dim: Rectangle { color: Qt.rgba(0, 0, 0, area.pressed ? 0.45 : 0.62) }
    Dim { width: cv.width; height: Math.max(0, cv.cy) }
    Dim { y: cv.cy + cv.ch; width: cv.width; height: Math.max(0, cv.height - y) }
    Dim { y: cv.cy; width: Math.max(0, cv.cx); height: cv.ch }
    Dim { x: cv.cx + cv.cw; y: cv.cy; width: Math.max(0, cv.width - x); height: cv.ch }
    Rectangle {
        id: frame
        x: cv.cx; y: cv.cy; width: cv.cw; height: cv.ch
        color: "transparent"
        border.width: Theme.px(2); border.color: Theme.primary
        Repeater {
            model: 2
            delegate: Item {
                required property int index
                anchors.fill: parent
                opacity: area.pressed ? 0.5 : 0.22
                Rectangle { x: frame.width * (index + 1) / 3; width: 1; height: frame.height; color: "white" }
                Rectangle { y: frame.height * (index + 1) / 3; height: 1; width: frame.width; color: "white" }
            }
        }
    }
    Repeater {
        model: cv.spots
        delegate: Rectangle {
            required property var modelData
            required property int index
            readonly property bool corner: index < 4
            width: Theme.px(corner ? 14 : modelData[1] === 0.5 ? 6 : 20)
            height: Theme.px(corner ? 14 : modelData[1] === 0.5 ? 20 : 6)
            x: cv.cx + modelData[0] * cv.cw - width / 2
            y: cv.cy + modelData[1] * cv.ch - height / 2
            radius: Theme.px(2)
            color: Theme.textPrimary
            border.width: Theme.px(2); border.color: Theme.primary
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        property var grip: null             // [-1 … 1, -1 … 1]: which edge; [0, 0]: all of it
        property var over: null
        property var start
        property point from
        cursorShape: { const g = grip || over; return !g ? Qt.ArrowCursor : !g[0] && !g[1] ? Qt.SizeAllCursor : !g[0] ? Qt.SizeVerCursor : !g[1] ? Qt.SizeHorCursor : g[0] === g[1] ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor }
        function hit(m) {
            const near = Theme.px(12), l = Math.abs(m.x - cv.cx) < near, rr = Math.abs(m.x - cv.cx - cv.cw) < near, t = Math.abs(m.y - cv.cy) < near, bb = Math.abs(m.y - cv.cy - cv.ch) < near;
            if (m.x < cv.cx - near || m.x > cv.cx + cv.cw + near || m.y < cv.cy - near || m.y > cv.cy + cv.ch + near) return null;
            return [rr ? 1 : l ? -1 : 0, bb ? 1 : t ? -1 : 0];
        }
        onPressed: (m) => { from = Qt.point(m.x, m.y); grip = hit(m); start = cv.r }
        onPositionChanged: (m) => {
            if (!pressed) { over = hit(m); return }
            if (!grip) return;
            const dx = (m.x - from.x) / cv.board.zoom, dy = (m.y - from.y) / cv.board.zoom, s = start, g = grip;
            if (!g[0] && !g[1]) { cv.app.setCrop({ x: s.x + dx, y: s.y + dy, w: s.w, h: s.h }); return }
            let w = Math.max(1, s.w + g[0] * dx), h = Math.max(1, s.h + g[1] * dy);
            const ratio = cv.app.cropRatio || (m.modifiers & Qt.ShiftModifier ? s.w / s.h : 0);
            if (ratio) { if (g[0] && (!g[1] || w / h > ratio)) h = w / ratio; else w = h * ratio }
            // the side across from the one that is held stays
            cv.app.setCrop({ x: g[0] < 0 ? s.x + s.w - w : g[0] > 0 || !ratio ? s.x : s.x + (s.w - w) / 2, y: g[1] < 0 ? s.y + s.h - h : g[1] > 0 || !ratio ? s.y : s.y + (s.h - h) / 2, w: w, h: h });
        }
        onReleased: grip = null
        onDoubleClicked: cv.app.keepCrop()
        onWheel: (w) => { if (w.modifiers & Qt.ControlModifier) cv.board.zoomTo(cv.board.zoom * Math.pow(1.0025, w.angleDelta.y), w.x, w.y); else cv.board.pan(w.angleDelta.x / 2, w.angleDelta.y / 2) }
    }
}
