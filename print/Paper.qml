import QtQuick
import Shade

// One side of a sheet, as it will come out: the paper in its own proportions, the pages on it where
// layout.cpp puts them. Without a document yet (an app that draws its pages after "Print") the places are
// numbered instead: what goes where, not what it looks like.
Rectangle {
    id: s
    property var side: null                 // { w, h, border, items } of the plan; null: nothing there
    property var doc: null                  // Pages, or null
    property bool gray: false
    property bool pickable: false
    signal picked(int page)
    readonly property real k: side ? width / side.w : 1     // px per mm

    color: "#ffffff"                        // paper is white whatever the theme
    clip: true

    Repeater {
        model: s.side ? s.side.items : []
        delegate: Item {
            id: cell
            required property var modelData
            readonly property var it: modelData
            x: it.cx * s.k; y: it.cy * s.k
            width: it.cw * s.k; height: it.ch * s.k
            clip: it.w > it.cw + 0.1 || it.h > it.ch + 0.1     // (what fits exactly would lose its line to rounding)
            Item {
                id: box
                x: (cell.it.x - cell.it.cx) * s.k; y: (cell.it.y - cell.it.cy) * s.k
                width: cell.it.w * s.k; height: cell.it.h * s.k
                Image {
                    visible: s.doc !== null
                    anchors.fill: parent
                    asynchronous: true
                    cache: false
                    retainWhileLoading: true
                    // steps of width, so resizing the window doesn't draw every page anew each pixel
                    source: s.doc && width > 0 ? "image://leaf/" + s.doc.key + "/" + cell.it.page + "/" + Math.min(4200, Math.ceil(width * Screen.devicePixelRatio / 120) * 120) + (s.gray ? "/gray" : "") : ""
                    smooth: true
                    mipmap: true
                }
                Rectangle {
                    visible: s.doc === null
                    anchors.fill: parent
                    anchors.margins: 6 * s.k
                    color: "transparent"
                    border.width: 1
                    border.color: "#c9ccd2"
                    Txt {
                        anchors.centerIn: parent
                        text: cell.it.page + 1
                        color: "#6a707b"
                        font.pixelSize: Math.max(Theme.fsBody, Math.min(parent.width, parent.height) * 0.28)
                        font.weight: Theme.wHeavy
                    }
                }
                Rectangle { visible: s.side !== null && s.side.border === true; anchors.fill: parent; color: "transparent"; border.width: Math.max(1, 0.18 * s.k); border.color: "#808080" }
            }
            HoverHandler { id: over; enabled: s.pickable }
            Rectangle {
                visible: s.pickable && (over.hovered || outArea.containsMouse)
                anchors { top: parent.top; right: parent.right; margins: Theme.px(5) }
                width: Theme.px(26); height: width
                radius: Theme.rControl
                color: outArea.containsMouse ? "#e0000000" : "#a0000000"
                Icon { anchors.centerIn: parent; name: "x"; size: Theme.px(13); color: "#ffffff" }
                MouseArea { id: outArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.picked(cell.it.page) }
                Tip { visible: outArea.containsMouse; text: "Exclude page " + (cell.it.page + 1) }
            }
        }
    }
}
