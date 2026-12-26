import QtQuick
import Shade

// The crop frame over the whole photo, which turns under it. Drag an edge, a corner, the middle to
// move it, or outside it to turn the photo. The item has the photo's place and size, unturned.
Item {
    id: cv
    required property var app
    required property var develop
    readonly property var c: develop.crop
    readonly property var r: c.rect || [0, 0, 1, 1]
    readonly property real cx: r[0] * width
    readonly property real cy: r[1] * height
    readonly property real cw: (r[2] - r[0]) * width
    readonly property real ch: (r[3] - r[1]) * height
    readonly property bool busy: area.pressed || app.turning
    readonly property real far: 4000
    readonly property var names: ["topLeft", "topRight", "bottomLeft", "bottomRight", "top", "bottom", "left", "right"]
    readonly property var spots: [[0, 0], [1, 0], [0, 1], [1, 1], [0.5, 0], [0.5, 1], [0, 0.5], [1, 0.5]]

    component Dim: Rectangle { color: Qt.rgba(0, 0, 0, cv.busy ? 0.45 : 0.62) }
    Dim { x: -cv.far; y: -cv.far; width: cv.width + 2 * cv.far; height: cv.far + cv.cy }
    Dim { x: -cv.far; y: cv.cy + cv.ch; width: cv.width + 2 * cv.far; height: cv.far }
    Dim { x: -cv.far; y: cv.cy; width: cv.far + cv.cx; height: cv.ch }
    Dim { x: cv.cx + cv.cw; y: cv.cy; width: cv.far; height: cv.ch }

    Rectangle {
        id: frame
        x: cv.cx; y: cv.cy; width: cv.cw; height: cv.ch
        color: "transparent"
        border.width: Theme.px(2)
        border.color: Theme.primary
        // thirds; a finer grid to level against while it turns
        Repeater {
            model: cv.app.turning || area.what === "turn" ? 9 : 2
            delegate: Item {
                required property int index
                readonly property int n: cv.app.turning || area.what === "turn" ? 10 : 3
                anchors.fill: parent
                opacity: cv.busy ? 0.5 : 0.22
                Rectangle { x: frame.width * (index + 1) / parent.n; width: 1; height: frame.height; color: "white" }
                Rectangle { y: frame.height * (index + 1) / parent.n; height: 1; width: frame.width; color: "white" }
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
        x: -cv.far; y: -cv.far
        width: cv.width + 2 * cv.far; height: cv.height + 2 * cv.far
        hoverEnabled: true
        preventStealing: true
        property string what: ""
        property string over: ""
        property var start
        property point from
        cursorShape: {
            const w = what.length ? what : over;
            return w === "move" ? Qt.SizeAllCursor : w === "turn" ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : w === "top" || w === "bottom" ? Qt.SizeVerCursor
                 : w === "left" || w === "right" ? Qt.SizeHorCursor : w === "topLeft" || w === "bottomRight" ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor;
        }
        function at(m) { return Qt.point(m.x - cv.far, m.y - cv.far) }
        function hit(p) {
            const near = Theme.px(14);
            for (let i = 0; i < 8; i++)
                if (Math.abs(cv.cx + cv.spots[i][0] * cv.cw - p.x) < near && Math.abs(cv.cy + cv.spots[i][1] * cv.ch - p.y) < near) return cv.names[i];
            const inX = p.x > cv.cx - near && p.x < cv.cx + cv.cw + near, inY = p.y > cv.cy - near && p.y < cv.cy + cv.ch + near;
            // anywhere along an edge
            if (inY && Math.abs(p.x - cv.cx) < near / 2) return "left";
            if (inY && Math.abs(p.x - cv.cx - cv.cw) < near / 2) return "right";
            if (inX && Math.abs(p.y - cv.cy) < near / 2) return "top";
            if (inX && Math.abs(p.y - cv.cy - cv.ch) < near / 2) return "bottom";
            return inX && inY ? "move" : "turn";
        }
        function angle(p) { return Math.atan2(p.y - cv.height / 2, p.x - cv.width / 2) * 180 / Math.PI }
        onPressed: (m) => {
            from = at(m);
            what = hit(from);
            start = { rect: cv.r, angle: cv.c.angle || 0 };
            cv.develop.begin(what === "turn" ? "Straighten" : "Crop");
        }
        onPositionChanged: (m) => {
            const p = at(m);
            if (!pressed) { over = hit(p); return; }
            if (what === "turn") {
                let a = start.angle + angle(p) - angle(from);
                a = ((a + 180) % 360 + 360) % 360 - 180;
                cv.develop.run("crop.straighten", { angle: Math.max(-45, Math.min(45, Math.round(a * 10) / 10)), from: start });
            } else {
                cv.develop.run("crop.drag", { handle: what, from: [from.x / cv.width, from.y / cv.height], to: [p.x / cv.width, p.y / cv.height],
                                              start: start.rect, keepRatio: !!(m.modifiers & Qt.ShiftModifier) });
            }
        }
        onReleased: { what = ""; cv.develop.end() }
        onDoubleClicked: cv.app.tool = "edit"
    }
}
