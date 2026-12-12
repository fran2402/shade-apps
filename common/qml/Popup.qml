import QtQuick
import QtQuick.Controls.Basic as T

// A floating glass card (menus, small dialogs): 2 px outline, 5 px corners, ease-out fade + rise.
T.Popup {
    id: pop
    padding: Theme.s3
    margins: Theme.s2          // never past the window's edge
    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motionMs; easing.type: Easing.OutCubic }
            NumberAnimation { property: "y"; from: pop.y + Theme.px(4); to: pop.y; duration: Theme.motionMs; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 80 } }
    background: Rectangle {
        radius: Theme.rounding
        color: Theme.panelSolid
        border.width: Theme.borderWidth
        border.color: Theme.border
    }
}
