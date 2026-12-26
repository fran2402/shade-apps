import QtQuick
import QtQuick.Window
import Shade

// What lies under the picture where the canvas or an artboard is, and nothing on the pasteboard around
// them: a checkerboard if something is transparent there, else the paper's own color, which is what is
// seen until the picture of a new view has arrived. `board` says where it is looked at from (origin, zoom).
Item {
    id: p
    required property var board
    property var papers: []                 // [[x, y, w, h], …]
    property bool ready: true
    property var grounds: null              // of each paper: its color, "" when it is transparent, null when unknown
    Repeater {
        model: p.papers.length
        delegate: Item {
            id: one
            required property int index
            readonly property var r: p.papers[index] || [0, 0, 0, 0]
            readonly property real l: (r[0] - p.board.origin.x) * p.board.zoom
            readonly property real t: (r[1] - p.board.origin.y) * p.board.zoom
            readonly property real w: r[2] * p.board.zoom
            readonly property real h: r[3] * p.board.zoom
            readonly property var ground: p.grounds === null ? "" : p.grounds[index]
            Rectangle { visible: !!one.ground; x: sheet.x; y: sheet.y; width: sheet.width; height: sheet.height; color: one.ground || "transparent" }
            Rectangle { x: one.l - 1; y: one.t - 1; width: one.w + 2; height: one.h + 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.5) }
            Image {
                id: sheet
                // (only the part in sight: a tile per eight pixels of a large zoom would be many)
                visible: p.ready && one.ground === "" && width > 0 && height > 0
                // (whole pixels: it would shine through the picture's edge)
                readonly property real k: Screen.devicePixelRatio
                x: Math.max(0, Math.ceil(one.l * k) / k); y: Math.max(0, Math.ceil(one.t * k) / k)
                width: Math.max(0, Math.min(p.width, Math.floor((one.l + one.w) * k) / k) - x); height: Math.max(0, Math.min(p.height, Math.floor((one.t + one.h) * k) / k) - y)
                source: "qrc:/ShadeStudio/checker.png"
                fillMode: Image.Tile
                horizontalAlignment: Image.AlignLeft; verticalAlignment: Image.AlignTop
                smooth: false
            }
        }
    }
}
