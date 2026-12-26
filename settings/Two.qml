import QtQuick
import Shade

// Controls two to a line when there is room (each at least `min` wide), one per line otherwise:
// children take `cell` as their width.
Flow {
    id: t
    property real min: Theme.px(230)
    width: parent ? parent.width : 0
    spacing: Theme.px(8)
    readonly property real cell: width >= min * 2 + spacing ? (width - spacing) / 2 : width
}
