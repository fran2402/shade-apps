import QtQuick
import Shade
import ShadeOffice

// One color as a small field; none is a line across it. `line`: the color of an outline, drawn as one.
Item {
    id: w
    property string ink
    property bool line: false
    property string tip
    readonly property bool plain: ink.charAt(0) === "#"    // else none, or something that isn't one color
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.onPressAction: clicked()
    Rectangle {
        id: face
        anchors.fill: parent
        radius: Theme.rControl
        color: w.plain && !w.line ? w.ink : Theme.solidRaised
        border.width: 1
        border.color: area.containsMouse ? Theme.textPrimary : Theme.tick
        Rectangle { visible: w.line && w.plain; anchors.fill: parent; anchors.margins: 1; radius: parent.radius - 1; color: "transparent"; border.width: Theme.px(5); border.color: w.plain ? w.ink : "transparent" }
        Icon { visible: w.ink.length > 0 && !w.plain; anchors.centerIn: parent; name: "gradient"; size: Theme.px(13); color: Theme.textMuted }
        Item {
            visible: !w.ink.length
            anchors.fill: parent; anchors.margins: 1
            clip: true
            Rectangle { anchors.centerIn: parent; width: Math.hypot(parent.width, parent.height); height: Theme.px(2); color: Theme.red; rotation: -Math.atan2(parent.height, parent.width) * 180 / Math.PI }
        }
    }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: w.clicked() }
    KeyTarget { onGo: w.clicked() }
    Tip { target: area; text: Theme.cap(w.tip) }
}
