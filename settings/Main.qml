import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeSettings

// shade settings: sections on the left, the chosen page on the right.
// Hyprland options go live through hyprctl and into ~/.config/hypr/shade-settings.conf;
// the shell's own options go to ~/.config/shade/settings.json (Cfg), which the shell watches.
Window {
    id: win
    width: Store.number("settings/width", 1360)
    height: Store.number("settings/height", 880)
    minimumWidth: 900
    minimumHeight: 560
    visible: true
    color: Theme.windowTint
    title: (current ? current.title.replace("&amp;", "&") : "settings") + " — shade settings"

    readonly property var sections: [
        { group: "personal", items: [
            { id: "appearance", title: "Appearance", icon: "palette", keys: "wallpaper color palette accent glass blur outline border corner radius rounding reveal font text size animation motion curve bar modules clock seconds tiling layout dwindle master gaps dim inactive workspaces swipe focus follows mouse window rules" },
            { id: "lock", title: "Lock & idle", icon: "lock-simple", keys: "lock screen idle clock glance media notifications fingerprint password lid phone proximity awake" },
            { id: "notify", title: "Notifications", icon: "bell", keys: "do not disturb dnd schedule popups position duration sound group apps mute" },
            { id: "accounts", title: "Accounts", icon: "user-circle", keys: "online accounts github nextcloud mail calendar contacts rclone sign in" } ] },
        { group: "desktop", items: [
            { id: "display", title: "Display", icon: "monitor", keys: "monitor screen resolution refresh rate hz scale orientation rotate vrr arrange brightness night light temperature" },
            { id: "keyboard", title: "Keyboard & shortcuts", icon: "keyboard", keys: "layout language croatian repeat delay rate caps lock compose shortcuts binds keys" },
            { id: "mouse", title: "Mouse & touchpad", icon: "mouse-simple", keys: "pointer speed sensitivity acceleration natural scrolling left handed cursor theme size tap click touchpad gestures" } ] },
        { group: "connections", items: [
            { id: "network", title: "Network & Bluetooth", icon: "wifi-high", keys: "wifi wi-fi wireless network ethernet ip dns bluetooth devices pair vpn wireguard airplane" },
            { id: "sound", title: "Sound", icon: "speaker-high", keys: "audio volume output speakers headphones input microphone apps mute" },
            { id: "phone", title: "Phone", icon: "device-mobile", keys: "kde connect pixel android ring send file clipboard notifications sms" } ] },
        { group: "system", items: [
            { id: "power", title: "Power & battery", icon: "battery-high", keys: "battery power profile saver performance balanced idle dim suspend lid charge limit conservation" },
            { id: "apps", title: "Apps & defaults", icon: "app-window", keys: "default applications browser mail pdf images video music text files autostart startup packages" },
            { id: "storage", title: "Storage", icon: "hard-drives", keys: "disk space free folders cache trash thumbnails clean drives usb eject" },
            { id: "updates", title: "Updates", icon: "arrows-clockwise", keys: "updates pacman aur upgrade packages history" },
            { id: "about", title: "About", icon: "info", keys: "about system hostname name kernel hardware cpu gpu memory version" } ] }
    ]
    readonly property var all: {
        const out = [];
        for (const g of sections) for (const it of g.items) out.push(it);
        return out;
    }
    property string page: {
        const want = startPage || Store.value("settings/page", "appearance");
        return all.some(i => i.id === want) ? want : "appearance";
    }
    readonly property var current: all.find(i => i.id === page) || null
    function go(id) { page = id; Store.setValue("settings/page", id); }

    onClosing: { Store.setValue("settings/width", width); Store.setValue("settings/height", height) }
    Shortcut { sequence: "Ctrl+Q"; onActivated: win.close() }
    Shortcut { sequence: "Ctrl+PgDown"; onActivated: { const i = win.all.findIndex(x => x.id === win.page); win.go(win.all[(i + 1) % win.all.length].id) } }
    Shortcut { sequence: "Ctrl+PgUp"; onActivated: { const i = win.all.findIndex(x => x.id === win.page); win.go(win.all[(i + win.all.length - 1) % win.all.length].id) } }
    ScaleKeys { anchors.fill: parent }

    // ── sections
    Item {
        id: side
        width: Theme.px(270)
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left

        Flickable {
            id: navFlick
            anchors.top: parent.top
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.padY
            x: Theme.padX
            width: parent.width - Theme.padX - Theme.s3
            contentHeight: nav.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            Column {
                id: nav
                width: navFlick.width
                spacing: Theme.px(2)
                Repeater {
                    model: win.sections
                    delegate: Column {
                        required property var modelData
                        required property int index
                        width: nav.width
                        spacing: Theme.px(2)
                        Txt {
                            text: modelData.group.toUpperCase()
                            color: Theme.textFaint
                            font.weight: Theme.wBody
                            font.pixelSize: Theme.fsCaption
                            font.letterSpacing: Theme.fsCaption * 0.1
                            leftPadding: Theme.s2
                            topPadding: index === 0 ? 0 : Theme.px(10)
                            bottomPadding: Theme.px(4)
                        }
                        Repeater {
                            model: modelData.items
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool here: win.page === modelData.id
                                width: nav.width
                                height: Theme.px(34)
                                radius: Theme.rControl
                                color: here ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
                                Icon {
                                    id: ni
                                    name: modelData.icon
                                    size: Theme.px(16)
                                    color: here ? Theme.primary : Theme.textMuted
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.px(10)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Txt {
                                    text: modelData.title
                                    color: here ? Theme.textPrimary : Theme.textBody
                                    elide: Text.ElideRight
                                    font.pixelSize: Theme.fsBody
                                    font.weight: here ? Theme.wStrong : Theme.wBody
                                    anchors.left: ni.right
                                    anchors.leftMargin: Theme.px(10)
                                    anchors.right: badge.left
                                    anchors.rightMargin: Theme.s2
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Rectangle {
                                    id: badge
                                    readonly property int n: modelData.id === "updates" ? Updates.count : 0
                                    visible: n > 0
                                    width: visible ? bt.implicitWidth + Theme.px(10) : 0
                                    height: Theme.px(16)
                                    radius: Theme.px(2)
                                    color: Theme.primary
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s2
                                    anchors.verticalCenter: parent.verticalCenter
                                    Txt { id: bt; anchors.centerIn: parent; text: badge.n; color: Theme.primaryInk; font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy }
                                }
                                MouseArea { id: hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.go(modelData.id) }
                            }
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        width: 1
        anchors.left: side.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: Theme.divider
    }

    // ── the page
    Loader {
        id: loader
        anchors.left: side.right
        anchors.leftMargin: 1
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
    Rectangle {
        id: toastBox
        property bool warn: false
        z: 50
        opacity: 0
        visible: opacity > 0
        anchors.horizontalCenter: loader.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(28)
        width: Math.min(loader.width - Theme.px(64), toastRow.implicitWidth + Theme.s3 * 2)
        height: Theme.control + Theme.px(4)
        radius: Theme.rounding
        color: Theme.panelSolid
        border.width: Theme.borderWidth
        border.color: Theme.border
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Icon { name: toastBox.warn ? "warning-circle" : "check-circle"; size: Theme.px(15); color: toastBox.warn ? Theme.orange : Theme.green; anchors.verticalCenter: parent.verticalCenter }
            Txt { id: toastText; color: Theme.textPrimary; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; width: Math.min(implicitWidth, loader.width - Theme.px(120)) }
        }
        MouseArea { anchors.fill: parent; onClicked: toastHide.stop() }
    }
    Timer { id: toastHide; interval: 3500; onTriggered: toastBox.opacity = 0 }
    Component.onCompleted: Ui.win = win
    Connections { target: Hypr; function onFailed(message) { win.toast("Hyprland: " + message, true) } }
}
