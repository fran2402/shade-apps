import QtQuick
import Shade

// A player menu: the shared glass Popup with a section head (accent icon, CAPS name, a quiet
// note on the right) over its body. Main opens it lined up with the button that asked for it:
// its bottom at `bottom`, one edge on the button's (`fromRight`), and it grows out of that corner.
// (The shared Popup's rise animates y, which would cut the bottom binding as the menu changes height.)
Popup {
    id: m
    property real bottom: 0
    property bool fromRight: true
    y: bottom - height
    transformOrigin: fromRight ? Item.BottomRight : Item.BottomLeft
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motionMs; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Theme.motionMs * 1.5; easing.type: Easing.OutExpo }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: 80 }
        NumberAnimation { property: "scale"; to: 0.97; duration: 80 }
    }
    property string icon
    property string title
    property string context
    property Item at: null      // the button it opened from
    default property alias body: box.data
    width: Theme.px(320)
    contentItem: Column {
        spacing: Theme.s2
        Section { width: parent.width; icon: m.icon; text: m.title; context: m.context }
        Column { id: box; width: parent.width; spacing: Theme.px(2) }
    }
}
