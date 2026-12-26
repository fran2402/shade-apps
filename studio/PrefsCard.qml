import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice
import ShadeStudio

// The few settings there are, and the keys that can be changed: click one, then press another.
Popup {
    id: c
    required property var app
    property string waiting: ""             // the name of the one that is being given another key
    readonly property var own: [["find", "Ctrl+K", "Search"], ["swap", "X", "Switch Foreground / Background Colors"], ["plain", "D", "Default Colors"], ["smaller", "[", "Decrease Brush Size"], ["larger", "]", "Increase Brush Size"], ["rulers", Keymap.rulers[0], "Rulers"], ["grid", "Ctrl+'", "Grid"], ["guides", "Ctrl+;", "Show Guides"], ["lockguides", "Ctrl+Alt+;", "Lock Guides"], ["view", "F7", "Outline View"], ["before", "F8", "Before / After"], ["prefs", "Ctrl+,", "Preferences"]]
    readonly property var tools: { const out = []; for (const g of Tools.groups) for (const n of g) out.push([n, Tools.usual[n] || "", Tools.all[n].text + " Tool"]); return out }
    readonly property var rows: { const w = words.text.trim().toLowerCase(), l = own.concat(tools); return w.length ? l.filter(k => k[2].toLowerCase().indexOf(w) >= 0 || c.app.key(k[0], k[1]).toLowerCase() === w) : l }
    function give(name, k) {
        const all = Object.assign({}, app.ownKeys), row = own.concat(tools).find(r => r[0] === name), usual = row[1];
        // the one that had it has none then
        if (k.length) for (const r of own.concat(tools)) if (r[0] !== name && app.key(r[0], r[1]) === k) all[r[0]] = "";
        if (k === usual) delete all[name]; else all[name] = k;
        app.ownKeys = all;
        waiting = "";
    }
    // the keys every shade app shares stay theirs
    readonly property var taken: { const l = ["Ctrl+W"]; for (const n of ["quit", "undo", "redo", "cut", "copy", "paste", "selectAll", "save", "saveCopy", "open", "create", "exportAs", "find", "again", "zoomIn", "zoomOut", "zoomFit", "details", "back", "raise", "lower", "toFront", "toBack", "levels"]) if (Keymap[n]) l.push(...Keymap[n]); return l }
    parent: C.Overlay.overlay
    x: Math.round((parent.width - width) / 2); y: Math.round((parent.height - height) / 3)
    width: Theme.px(420)
    padding: Theme.s4
    onClosed: waiting = ""
    contentItem: Column {
        spacing: Theme.s2
        Section { width: parent.width; icon: "gear-six"; text: "Preferences" }
        Label { name: "Units" }
        Seg { width: parent.width; fill: true; raw: true; implicitHeight: Theme.px(28); model: c.app.units.map(u => ({ text: u })); currentIndex: c.app.units.indexOf(c.app.unit); onActivated: (i) => c.app.unit = c.app.units[i] }
        Item {
            width: parent.width; height: Theme.control
            Label { anchors.verticalCenter: parent.verticalCenter; topPadding: 0; name: "Keyboard Shortcuts" }
            Field { id: words; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(200); implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Search shortcuts"; Accessible.name: "Search shortcuts"; onEscaped: { if (text.length) text = ""; else c.close() } }
        }
        ListView {
            id: list
            width: parent.width; height: Theme.px(300)
            clip: true
            interactive: false
            boundsBehavior: Flickable.StopAtBounds
            SmoothScroll { flickable: list }
            C.ScrollBar.vertical: Scroll {}
            model: c.rows.length
            delegate: Item {
                id: r
                required property int index
                readonly property var m: c.rows[index] || ["", "", ""]
                readonly property string k: c.app.key(m[0], m[1])
                readonly property bool asks: c.waiting === m[0]
                width: list.width - Theme.px(10); height: Theme.px(32)
                Txt { anchors.left: parent.left; anchors.right: does.left; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: Theme.cap(r.m[2]); font.pixelSize: Theme.fsSmall }
                Row {
                    id: does
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(4)
                    SmallButton { anchors.verticalCenter: parent.verticalCenter; visible: r.k !== r.m[1]; icon: "arrow-counter-clockwise"; tip: r.m[1].length ? "Reset to " + r.m[1] : "Clear"; onClicked: c.give(r.m[0], r.m[1]) }
                    Rectangle {
                        id: cap
                        width: Theme.px(116); height: Theme.px(26)
                        radius: Theme.rControl
                        color: r.asks ? Theme.selBg : hot.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: r.asks || activeFocus ? Theme.selOutline : 1; border.color: r.asks || activeFocus ? Theme.primary : Theme.hair
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: r.m[2] + ", " + (r.k.length ? r.k : "None")
                        Txt { anchors.centerIn: parent; text: r.asks ? "Press a shortcut" : r.k.length ? r.k : "None"; color: r.k.length || r.asks ? Theme.textPrimary : Theme.textFaint; font.pixelSize: Theme.fsSmall }
                        MouseArea { id: hot; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { c.waiting = r.m[0]; cap.forceActiveFocus() } }
                        Tip { target: hot; text: r.asks ? "Delete to clear, Esc to cancel" : "" }
                        onActiveFocusChanged: if (!activeFocus && r.asks) c.waiting = ""
                        // (else the window's own shortcut would take what is pressed)
                        Keys.onShortcutOverride: (e) => e.accepted = r.asks
                        Keys.onPressed: (e) => {
                            if (!r.asks) { if (e.key === Qt.Key_Return || e.key === Qt.Key_Space) { c.waiting = r.m[0]; e.accepted = true } return }
                            e.accepted = true;
                            if (e.key === Qt.Key_Escape) { c.waiting = ""; return }
                            if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { c.give(r.m[0], ""); return }
                            const k = native_.keyName(e.key, e.modifiers);
                            if (!k.length) return;
                            if (c.taken.indexOf(k) >= 0) { c.app.say(k + " is shared by all Shade apps and can't be changed", "warn"); return }
                            c.give(r.m[0], k);
                        }
                    }
                }
            }
        }
        Button { compact: true; icon: "arrow-counter-clockwise"; text: "Reset All Shortcuts"; enabled: Object.keys(c.app.ownKeys).length > 0; onClicked: c.app.ownKeys = ({}) }
    }
    readonly property var native_: app.pen
}
