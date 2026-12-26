import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// All of the picture, small, with what is seen of it framed. Drag the frame to look elsewhere.
Frost {
    id: o
    required property var app
    required property var board
    readonly property var all: board.all
    readonly property point origin: Qt.point(all[0], all[1])
    readonly property real zoom: Math.min(Theme.px(180) / Math.max(1, all[2]), Theme.px(140) / Math.max(1, all[3]))
    readonly property real k: zoom
    width: Math.max(Theme.px(40), all[2] * k) + 2 * Theme.px(6)
    height: Math.max(Theme.px(24), all[3] * k) + 2 * Theme.px(6)
    Item {
        id: face
        anchors.centerIn: parent
        width: o.all[2] * o.k; height: o.all[3] * o.k
        clip: true
        Paper { anchors.fill: parent; board: o; papers: o.board.papers }
        Easel { anchors.fill: parent; what: "whole"; office: o.app.engine; origin: o.origin; corner: o.board.corner; zoom: o.k }
        Item {
            readonly property point mid: o.board.middle
            x: (mid.x - o.origin.x) * o.k - width / 2; y: (mid.y - o.origin.y) * o.k - height / 2
            width: o.board.width / o.board.zoom * o.k; height: o.board.height / o.board.zoom * o.k
            rotation: -o.board.turn
            Rectangle { anchors.fill: parent; color: Theme.soft(Theme.primary, 0.12); border.width: Theme.px(2); border.color: Theme.primary }
        }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            Accessible.name: "Navigator: drag to pan"
            function go(m) { o.board.lookAt(o.origin.x + m.x / o.k, o.origin.y + m.y / o.k) }
            onPressed: (m) => go(m)
            onPositionChanged: (m) => go(m)
        }
    }
}
