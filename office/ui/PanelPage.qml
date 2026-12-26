import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade

// What stands in a side panel: Parts under each other, scrolling when there are more than fit.
Flickable {
    id: f
    default property alias parts: col.data
    contentWidth: width
    contentHeight: col.height + Theme.s3 * 2
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    Column { id: col; x: Theme.s3; y: Theme.s3; width: f.width - 2 * Theme.s3; spacing: Theme.s3 }
    // what the keyboard is at stays in sight
    readonly property Item at: Window.activeFocusItem
    onAtChanged: {
        if (!at || !at.keyTarget) return;
        for (let i = at; i; i = i.parent) if (i === col) {
            const y = at.mapToItem(col, 0, 0).y + col.y;
            if (y < contentY) contentY = Math.max(0, y - Theme.s3); else if (y + at.height > contentY + height) contentY = Math.min(contentHeight - height, y + at.height + Theme.s3 - height);
            return;
        }
    }
    SmoothScroll { flickable: f }
    C.ScrollBar.vertical: Scroll {}
}
