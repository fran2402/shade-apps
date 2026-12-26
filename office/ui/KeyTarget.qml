import QtQuick
import Shade

// Makes what it lies in work without a mouse: Tab stops here, Space or Enter does it, up and down go
// on to the one before or after. The outline shows only for the keyboard: a click never gives it the keys.
Item {
    id: t
    property bool stop: true                // Tab stops here (in a grid, only at one of them)
    property var step: null                 // (dx, dy) => true when it went somewhere itself
    readonly property bool keyTarget: true
    signal go()
    anchors.fill: parent
    activeFocusOnTab: stop && enabled
    function move(dx, dy) {
        if (step && step(dx, dy)) return;
        const n = dy ? nextItemInFocusChain(dy > 0) : null;
        if (n) n.forceActiveFocus(dy > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }
    Keys.onPressed: (e) => {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) return;
        e.accepted = true;
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) go();
        else if (e.key === Qt.Key_Up) move(0, -1);
        else if (e.key === Qt.Key_Down) move(0, 1);
        else if (e.key === Qt.Key_Left) move(-1, 0);
        else if (e.key === Qt.Key_Right) move(1, 0);
        else e.accepted = false;
    }
    Rectangle { visible: t.activeFocus; anchors.fill: parent; color: "transparent"; radius: Theme.rControl; border.width: 1; border.color: Theme.textPrimary }
}
