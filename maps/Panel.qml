import QtQuick
import Shade

// A glass card floating over the map (search, the place, directions, layers): solid enough to read
// over any tiles, the 2 px outline of shade's popups.
Rectangle {
    radius: Theme.rounding
    color: Theme.panelSolid
    border.width: Theme.borderWidth
    border.color: Theme.border
    // the map underneath never gets these clicks or wheel turns
    MouseArea { anchors.fill: parent; z: -1; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
}
