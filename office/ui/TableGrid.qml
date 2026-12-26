import QtQuick
import Shade
import ShadeOffice

// How large a table is to be: as many cells as the mouse has come over, or the arrow keys have gone to.
Item {
    id: g
    property int across: 10
    property int down: 6
    property int r: 0
    property int c: 0
    readonly property string told: r > 0 ? c + " × " + r : "choose a size"
    signal use(int rows, int cols)
    width: parent ? parent.width : 0
    height: cells.height
    readonly property real spacing: Theme.px(3)
    Accessible.role: Accessible.Button
    Accessible.name: Theme.cap(told)
    Grid {
        id: cells
        columns: g.across
        spacing: g.spacing
        Repeater {
            model: g.across * g.down
            delegate: Rectangle {
                required property int index
                readonly property int row: Math.floor(index / g.across) + 1
                readonly property int col: index % g.across + 1
                readonly property bool on: row <= g.r && col <= g.c
                width: Math.floor((g.width - (g.across - 1) * g.spacing) / g.across); height: Theme.px(15)
                radius: Theme.px(2)
                color: on ? Theme.soft(Theme.primary, 0.45) : Theme.inner
                border.width: 1
                border.color: on ? Theme.primary : Theme.soft(Theme.textFaint, 0.45)
                MouseArea { anchors.fill: parent; anchors.margins: -1; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onEntered: { g.r = parent.row; g.c = parent.col } onClicked: g.use(parent.row, parent.col) }
            }
        }
    }
    KeyTarget {
        anchors.margins: -Theme.px(3)
        onActiveFocusChanged: { g.r = activeFocus ? 1 : 0; g.c = activeFocus ? 1 : 0 }
        step: (dx, dy) => { if (dy < 0 && g.r <= 1 || dy > 0 && g.r >= g.down) return false; g.r = Math.max(1, g.r + dy); g.c = Math.max(1, Math.min(g.across, g.c + dx)); return true }
        onGo: g.use(Math.max(1, g.r), Math.max(1, g.c))
    }
    HoverHandler { onHoveredChanged: if (!hovered) { g.r = 0; g.c = 0 } }
}
