import QtQuick
import Shade
import ShadeOffice

// A number without ends: its letter is dragged, the number typed.
Item {
    id: s
    property string label
    property string name
    property real value: 0
    signal changed(real v, bool last)
    width: Theme.px(74); height: Theme.px(24)
    Rectangle { anchors.fill: parent; radius: Theme.rControl; color: Theme.inner; border.width: 1; border.color: sa.containsMouse || sa.pressed ? Theme.tick : "transparent" }
    Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: s.label; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy }
    MouseArea {
        id: sa
        width: Theme.px(20); height: parent.height
        hoverEnabled: true; preventStealing: true
        cursorShape: Qt.SizeHorCursor
        property real x0; property real was; property bool moved: false
        function at(e) { return Math.round((was + (mapToItem(null, e.x, 0).x - x0) * (e.modifiers & Qt.ShiftModifier ? 10 : 1)) * 10) / 10 }
        onPressed: (e) => { x0 = mapToItem(null, e.x, 0).x; was = s.value; moved = false }
        onPositionChanged: (e) => { if (pressed) { moved = true; s.changed(at(e), false) } }
        onReleased: (e) => { if (moved) s.changed(at(e), true) }
    }
    ValueBox { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; name: s.name + " " + s.label; size: Theme.fsSmall; color: "transparent"; text: Math.abs(s.value % 1) > 0.05 ? s.value.toFixed(1) : String(Math.round(s.value)); onTyped: (n) => { if (n.length) s.changed(n[0], true) } }
}
