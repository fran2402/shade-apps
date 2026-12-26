import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeSettings

// shade settings: the sections on the left as a rail of icons (names on hover, reset at the bottom),
// the chosen page on the right. Hyprland options go live through hyprctl and into
// ~/.config/hypr/shade-settings.conf; the shell's own options go to ~/.config/shade/settings.json
// (Cfg), which the shell watches. Every change can be undone (Ctrl+Z).
Window {
    id: win
    width: Store.number("settings/width", 1280)
    height: Store.number("settings/height", 860)
    minimumWidth: Theme.px(520)
    minimumHeight: Theme.px(420)
    visible: true
    color: Theme.windowTint
    title: (current ? current.title.replace("&amp;", "&") : "Settings") + " — Settings"

    // the pages: how it looks, the desktop, input, and what happens when you step away
    readonly property var all: [
        { id: "wall", title: "Color", icon: "palette" },
        { id: "glass", title: "Glass", icon: "drop-half" },
        { id: "text", title: "Text & motion", icon: "text-aa" },
        { id: "bars", title: "Bar & notifications", icon: "rows" },
        { id: "display", title: "Displays", icon: "monitor" },
        { id: "keyboard", title: "Shortcuts", icon: "keyboard" },
        { id: "mouse", title: "Mouse & touchpad", icon: "mouse-simple" },
        { id: "power", title: "Lock & idle", icon: "lock" },
        { id: "ai", title: "Local AI", icon: "sparkle" }
    ]
    // the ids pages had before (command line, saved last page, the shell's buttons)
    readonly property var aliases: ({ appearance: "wall", color: "wall", lock: "power", idle: "power", workspaces: "bars", windows: "glass", type: "text", fonts: "text", motion: "text", animation: "text", notify: "bars", notifications: "bars", shortcuts: "keyboard", localai: "ai", models: "ai" })
    function resolve(id) { id = aliases[id] || id; return all.some(i => i.id === id) ? id : "wall" }
    property string page: resolve(startPage || Store.value("settings/page", "wall"))
    readonly property var current: all.find(i => i.id === page) || null
    function go(id) { page = resolve(id); Store.setValue("settings/page", page) }
    // toggles `active`: assigning `source` would replace its binding to `page`, and the sections stop switching
    function reloadPage() { loader.active = false; loader.active = true }
    readonly property alias pageItem: loader.item

    // the sections: a rail of icons, their names on hover; the page's reset at the bottom
    readonly property real railW: Theme.px(56)

    onClosing: { Store.setValue("settings/width", width); Store.setValue("settings/height", height) }
    Shortcut { enabled: win.navKeys; sequences: Keymap.undo; onActivated: Ui.undo() }
    // sections: Ctrl+1… one of them, Ctrl+Tab / Ctrl+PgDn the next, Ctrl+Shift+Tab / Ctrl+PgUp the previous
    function stepPage(d) { const i = win.all.findIndex(x => x.id === win.page); win.go(win.all[(i + d + win.all.length) % win.all.length].id) }
    // off while the Shortcuts page records a key combination, which must get every key
    readonly property bool navKeys: !(pageItem && pageItem.recording !== undefined && pageItem.recording >= 0)
    Shortcut { enabled: win.navKeys; sequences: Keymap.nextView; onActivated: win.stepPage(1) }
    Shortcut { enabled: win.navKeys; sequences: Keymap.previousView; onActivated: win.stepPage(-1) }
    Instantiator {   // not a Repeater: a Shortcut inside a delegate Item never finds the window
        model: win.all.length
        delegate: Shortcut { required property int index; enabled: win.navKeys; sequences: Keymap.view(index + 1); onActivated: win.go(win.all[index].id) }
    }
    AppKeys { anchors.fill: parent }

    // ── sections
    Item {
        id: side
        z: 2
        width: win.railW
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        readonly property real pad: Theme.px(8)
        Flickable {
            id: navFlick
            anchors.top: parent.top
            anchors.topMargin: Theme.px(20)
            anchors.bottom: resetBtn.top
            anchors.bottomMargin: Theme.s2
            x: side.pad
            width: parent.width - side.pad * 2
            contentHeight: nav.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: nav
                width: navFlick.width
                spacing: Theme.px(2)
                Repeater {
                    model: win.all
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool here: win.page === modelData.id
                        width: nav.width
                        height: Theme.px(36)
                        radius: Theme.rControl
                        color: here ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
                        Rectangle { visible: parent.here; x: 0; width: Theme.px(3); height: Theme.px(16); radius: width / 2; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Icon {
                            name: modelData.icon
                            size: Theme.px(16)
                            color: here ? Theme.primary : Theme.textMuted
                            anchors.centerIn: parent
                        }
                        MouseArea { id: hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.go(modelData.id) }
                        // beside the icon: above it, the chip covers the icon over it and eats the click
                        Tip { target: hov; text: modelData.title
                            x: hov.width + Theme.px(8); y: (hov.height - height) / 2 }
                    }
                }
            }
        }
        IconButton {
            id: resetBtn
            visible: !!win.pageItem && win.pageItem.resettable === true
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(14)
            anchors.horizontalCenter: parent.horizontalCenter
            icon: "arrow-counter-clockwise"
            tip: "reset " + (win.current ? win.current.title.toLowerCase() : "this page") + " to defaults"
            onClicked: win.pageItem.defaults()
        }
    }
    Rectangle {
        width: 1
        x: win.railW
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: Theme.divider
    }

    // ── the page
    Loader {
        id: loader
        anchors.left: parent.left
        anchors.leftMargin: win.railW + 1
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        source: {
            const name = win.page.charAt(0).toUpperCase() + win.page.slice(1);
            return Qt.resolvedUrl("P" + name + ".qml");
        }
        asynchronous: false
        opacity: status === Loader.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }


    // a short message at the bottom (errors from commands, "saved")
    function toast(msg, warn) { toastText.text = msg; toastBox.warn = !!warn; toastBox.opacity = 1; toastHide.restart() }
    Frost {
        source: loader
        id: toastBox
        property bool warn: false
        z: 90
        opacity: 0
        visible: opacity > 0
        anchors.horizontalCenter: loader.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(28)
        width: Math.min(loader.width - Theme.px(64), toastRow.implicitWidth + Theme.s3 * 2)
        height: Theme.control + Theme.px(4)
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Icon { name: toastBox.warn ? "warning-circle" : "check-circle"; size: Theme.px(15); color: toastBox.warn ? Theme.orange : Theme.green; anchors.verticalCenter: parent.verticalCenter }
            Txt { id: toastText; color: Theme.textPrimary; font.pixelSize: Theme.fsBody; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; width: Math.min(implicitWidth, loader.width - Theme.px(120)) }
        }
        MouseArea { anchors.fill: parent; onClicked: toastHide.stop() }
    }
    Timer { id: toastHide; interval: 3500; onTriggered: toastBox.opacity = 0 }
    Component.onCompleted: Ui.win = win
    Connections { target: Hypr; function onFailed(message) { win.toast("Hyprland: " + message, true) } }
}
