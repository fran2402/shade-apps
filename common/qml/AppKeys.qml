import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade   // Store (C++)

// The keys every shade app window shares. Put one inside the window: AppKeys { anchors.fill: parent }
//   Ctrl+Q                quit (closes the window, so its onClosing still runs)
//   Ctrl+Alt+= / - / 0    interface scale larger / smaller / back to 100 %: one setting
//                         (Store.uiScale) shared by every app, a small chip shows the new value
// The keys of all other shared actions are in Keymap; the app binds those it has. Don't add a Ctrl+Q
// of your own: a key bound twice in one window is ambiguous and never fires.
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
    function set(v) { Store.uiScale = v; chip.open(); hide.restart(); }

    Shortcut { sequences: Keymap.quit; onActivated: root.Window.window.close() }
    Shortcut { sequences: Keymap.interfaceLarger; onActivated: root.step(1) }
    Shortcut { sequences: Keymap.interfaceSmaller; onActivated: root.step(-1) }
    Shortcut { sequences: Keymap.interfaceReset; onActivated: root.set(1) }

    // a popup on the shared frosted surface, centred on the window; never takes focus
    C.Popup {
        id: chip
        focus: false; modal: false; closePolicy: C.Popup.NoAutoClose; padding: 0
        x: (root.width - width) / 2; y: (root.height - height) / 2
        width: label.implicitWidth + Theme.s4 * 2
        height: Theme.control
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } }
        background: Frost { follow: chip }
        contentItem: Item {
        Txt {
            id: label
            anchors.centerIn: parent
            text: "interface " + Math.round(Store.uiScale * 100) + " %"
            color: Theme.textPrimary
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wStrong
        }
        }
    }

    Timer { id: hide; interval: 900; onTriggered: chip.close() }
}
