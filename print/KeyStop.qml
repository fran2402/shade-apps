import QtQuick
import Shade

// Makes a control reachable without a mouse: Tab stops here, the arrows go to the neighbor (step), Space
// does it (go). A ring shows where the keys are.
Item {
    id: k
    property string name
    property string value
    property int role: Accessible.ComboBox
    signal step(int by)
    signal go()
    anchors.fill: parent
    activeFocusOnTab: enabled
    Accessible.role: role
    Accessible.name: value.length ? name + ": " + value : name
    Accessible.focusable: true
    Accessible.onPressAction: go()
    Accessible.onIncreaseAction: step(1)
    Accessible.onDecreaseAction: step(-1)
    Keys.onPressed: (e) => {
        if (e.modifiers & ~Qt.KeypadModifier) return;
        if (e.key === Qt.Key_Left || e.key === Qt.Key_Up) { step(-1); e.accepted = true }
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_Down) { step(1); e.accepted = true }
        else if (e.key === Qt.Key_Space) { go(); e.accepted = true }
    }
    Rectangle { visible: k.activeFocus; anchors.fill: parent; anchors.margins: -Theme.px(2); radius: Theme.rControl + Theme.px(2); color: "transparent"; border.width: 1; border.color: Theme.textPrimary }
}
