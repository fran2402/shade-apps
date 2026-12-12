import QtQuick
import Shade   // Store (C++)

// The interface scale, for any shade app window: Ctrl+Alt+= larger, Ctrl+Alt+- smaller,
// Ctrl+Alt+0 back to 100 %. One setting (Store.uiScale) shared by every app; a small chip
// shows the new value. Put one inside the window: ScaleKeys { anchors.fill: parent }
Item {
    id: root
    z: 1000              // the chip draws over the window's content
    readonly property var steps: [0.75, 0.85, 1, 1.1, 1.25, 1.4, 1.6, 1.8, 2, 2.25, 2.5]

    function step(d) {
        const s = Store.uiScale;
        let i = steps.findIndex(v => v >= s - 0.001);
        if (i < 0) i = steps.length - 1;
        if (d > 0 && steps[i] > s + 0.001) i -= 1;   // between two steps: go to the neighbor
        set(steps[Math.max(0, Math.min(steps.length - 1, i + d))]);
    }
    function set(v) { Store.uiScale = v; chip.opacity = 1; hide.restart(); }

    Shortcut { sequences: ["Ctrl+Alt+=", "Ctrl+Alt++"]; onActivated: root.step(1) }
    Shortcut { sequence: "Ctrl+Alt+-"; onActivated: root.step(-1) }
    Shortcut { sequence: "Ctrl+Alt+0"; onActivated: root.set(1) }

    Rectangle {
        id: chip
        opacity: 0
        visible: opacity > 0
        anchors.centerIn: parent
        width: label.implicitWidth + Theme.s4 * 2
        height: Theme.control
        radius: Theme.rounding
        color: Theme.panelSolid
        border.width: Theme.borderWidth
        border.color: Theme.border
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Txt {
            id: label
            anchors.centerIn: parent
            text: "interface " + Math.round(Store.uiScale * 100) + " %"
            color: Theme.textPrimary
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wStrong
        }
    }
    Timer { id: hide; interval: 900; onTriggered: chip.opacity = 0 }
}
