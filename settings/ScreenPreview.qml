import QtQuick
import Shade
import ShadeSettings

// The lock screen or the idle screen, drawn small and laid out as the shell lays them out
// (Lock.qml, Idle.qml): the picture (blurred and darkened as set), the clock in its style, and
// every part that can be switched off, as a Part: click it to hide it, click its outline to bring
// it back (flip(key, on)). `parts`: key → shown.
//   lock: date · glance (weather, event, mail) · media · notifs · avatar · layout
//   idle: clock · status · weather · event · mail · word · media · notifs
Rectangle {
    id: sp
    property bool lock: true
    property string image
    property real blur: 0.45           // 0..1
    property real dim: 0.3             // 0..1
    property string clock: "big"       // big · line · minimal · none
    property string align: "center"    // left · center · right
    property bool seconds: false
    property var parts: ({})
    property bool editable: true
    property string layout: "us"
    signal flip(string key, bool on)
    function shown(k) { return sp.parts[k] !== false }

    property date now: new Date()
    Timer { interval: 1000; running: sp.visible; repeat: true; onTriggered: sp.now = new Date() }
    radius: Theme.rControl
    color: Theme.base
    clip: true
    readonly property color ink: "#f2f2ee"
    readonly property color inkSoft: Qt.rgba(0.95, 0.95, 0.93, 0.8)
    readonly property real fs: Math.max(0.6, Math.min(1.15, width / Theme.px(420)))   // the drawing's scale

    Image {
        anchors.fill: parent
        source: sp.image.length ? "file://" + sp.image : ""
        fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true
        sourceSize.width: Math.max(24, Math.round(900 / (1 + sp.blur * 30)))
    }
    Rectangle { anchors.fill: parent; color: "black"; opacity: sp.dim }

    // a small glass chip, as both screens draw them
    component Chip: Rectangle {
        property string icon
        property string text
        width: cr.implicitWidth + Theme.px(12) * sp.fs; height: Theme.px(19) * sp.fs; radius: Theme.px(3)
        color: Qt.rgba(0, 0, 0, 0.35); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16)
        Row { id: cr; anchors.centerIn: parent; spacing: Theme.px(4) * sp.fs
            Icon { visible: parent.parent.icon.length > 0; name: parent.parent.icon; size: Theme.px(10) * sp.fs; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: parent.parent.text; font.pixelSize: Theme.fs(9) * sp.fs; color: "#e6e6e2"; anchors.verticalCenter: parent.verticalCenter } }
    }
    // a card on the idle screen's right
    component Card: Rectangle {
        property string icon
        property string head
        property string big
        property string small
        radius: Theme.px(5)
        clip: true
        color: Qt.rgba(33 / 255, 37 / 255, 43 / 255, 0.45); border.width: 1; border.color: Qt.rgba(149 / 255, 155 / 255, 164 / 255, 0.4)
        Column { id: cc; x: Theme.px(8) * sp.fs; y: Theme.px(6) * sp.fs; width: parent.width - 2 * x; spacing: Theme.px(2) * sp.fs
            Row { spacing: Theme.px(4); Icon { name: parent.parent.parent.icon; size: Theme.px(10) * sp.fs; color: Theme.primary } Txt { text: parent.parent.parent.head; font.pixelSize: Theme.fs(8) * sp.fs; color: Theme.textBody } }
            Txt { visible: text.length > 0; width: parent.width; elide: Text.ElideRight; text: parent.parent.big; font.pixelSize: Theme.fs(13) * sp.fs; font.weight: Theme.wHeavy; color: sp.ink }
            Txt { visible: text.length > 0; width: parent.width; elide: Text.ElideRight; text: parent.parent.small; font.pixelSize: Theme.fs(8) * sp.fs; color: Theme.textMuted } }
    }

    // ── the lock screen
    Loader {
        anchors.fill: parent
        active: sp.lock
        sourceComponent: Item {
            readonly property int ha: sp.align === "left" ? Text.AlignLeft : sp.align === "right" ? Text.AlignRight : Text.AlignHCenter
            Column {
                id: mid
                width: parent.width - Theme.px(48) * sp.fs
                x: Theme.px(24) * sp.fs
                anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -Theme.px(16) * sp.fs
                spacing: Theme.px(6) * sp.fs
                function ax(w) { return sp.align === "left" ? 0 : sp.align === "right" ? mid.width - w : (mid.width - w) / 2 }
                Txt {
                    width: parent.width; horizontalAlignment: parent.parent.ha
                    visible: sp.clock !== "none"
                    text: sp.clock === "big" ? Qt.formatTime(sp.now, "HH") + "\n" + Qt.formatTime(sp.now, "mm")
                        : Qt.formatTime(sp.now, sp.seconds ? "HH:mm:ss" : "HH:mm")
                    font.pixelSize: (sp.clock === "big" ? Theme.px(54) : sp.clock === "line" ? Theme.px(42) : Theme.px(22)) * sp.fs
                    font.weight: Theme.wHeavy; lineHeight: 0.9; color: sp.ink
                }
                Part { x: mid.ax(width); label: "date"; on: sp.shown("date"); editable: sp.editable; onFlip: (o) => sp.flip("date", o)
                    Txt { text: Qt.formatDate(sp.now, "dddd, MMMM d"); font.pixelSize: Theme.fs(10) * sp.fs; color: sp.inkSoft } }
                Part { x: mid.ax(width); label: "weather, event, mail"; on: sp.shown("glance"); editable: sp.editable; onFlip: (o) => sp.flip("glance", o)
                    Row { spacing: Theme.px(5) * sp.fs
                        Chip { icon: "cloud-sun"; text: "12°" } Chip { icon: "calendar-blank"; text: "14:00 stand-up" } Chip { icon: "envelope-simple"; text: "3" } } }
                Item { width: 1; height: Theme.px(2) }
                Part { x: mid.ax(width); label: "now playing"; on: sp.shown("media"); editable: sp.editable; onFlip: (o) => sp.flip("media", o)
                    Chip { icon: "music-notes"; text: "artist — title" } }
                Part { x: mid.ax(width); label: "notifications"; on: sp.shown("notifs"); editable: sp.editable; onFlip: (o) => sp.flip("notifs", o)
                    Chip { icon: "bell"; text: "3 notifications" } }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(12) * sp.fs
                spacing: Theme.px(8) * sp.fs
                Part { label: "your picture"; on: sp.shown("avatar"); editable: sp.editable; onFlip: (o) => sp.flip("avatar", o); anchors.verticalCenter: parent.verticalCenter
                    Rectangle { width: Theme.px(22) * sp.fs; height: width; radius: width / 2; color: Theme.primary
                        Txt { anchors.centerIn: parent; text: Sys.home.split("/").pop().charAt(0).toUpperCase(); font.pixelSize: Theme.fs(10) * sp.fs; font.weight: Theme.wHeavy; color: Theme.primaryInk } } }
                Rectangle { width: Theme.px(130) * sp.fs; height: Theme.px(22) * sp.fs; radius: Theme.px(3); color: Qt.rgba(0, 0, 0, 0.35); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.4); anchors.verticalCenter: parent.verticalCenter
                    Txt { x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: "••••••"; font.pixelSize: Theme.fs(9) * sp.fs; font.letterSpacing: Theme.px(2); color: "#e6e6e2" } }
                Part { label: "keyboard layout"; on: sp.shown("layout"); editable: sp.editable; onFlip: (o) => sp.flip("layout", o); anchors.verticalCenter: parent.verticalCenter
                    Chip { text: sp.layout } }
            }
        }
    }

    // ── the idle screen
    Loader {
        anchors.fill: parent
        active: !sp.lock
        sourceComponent: Item {
            readonly property real m: Theme.px(16) * sp.fs
            Part { label: "battery and Wi-Fi"; on: sp.shown("status"); editable: sp.editable; onFlip: (o) => sp.flip("status", o)
                x: parent.width - width - parent.m; y: parent.m * 0.7
                Row { spacing: Theme.px(6) * sp.fs
                    Icon { name: "wifi-high"; size: Theme.px(12) * sp.fs; color: sp.ink }
                    Icon { name: "battery-high"; size: Theme.px(12) * sp.fs; color: sp.ink }
                    Txt { text: "84%"; font.pixelSize: Theme.fs(9) * sp.fs; color: sp.inkSoft } } }
            Part { label: "clock"; on: sp.shown("clock"); editable: sp.editable; onFlip: (o) => sp.flip("clock", o)
                x: parent.m; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: -Theme.px(8) * sp.fs
                Column { spacing: Theme.px(3) * sp.fs
                    Txt { text: Qt.formatTime(sp.now, "HH:mm"); font.pixelSize: Theme.px(50) * sp.fs; font.weight: Theme.wHeavy; color: sp.ink; lineHeight: 0.9 }
                    Txt { text: Qt.formatDate(sp.now, "dddd, MMMM d"); font.pixelSize: Theme.fs(10) * sp.fs; color: sp.inkSoft } } }
            Row {
                x: parent.m; anchors.bottom: parent.bottom; anchors.bottomMargin: parent.m * 0.8
                spacing: Theme.px(6) * sp.fs
                Part { label: "weather"; on: sp.shown("weather"); editable: sp.editable; onFlip: (o) => sp.flip("weather", o); Chip { icon: "cloud-sun"; text: "12°" } }
                Part { label: "next event"; on: sp.shown("event"); editable: sp.editable; onFlip: (o) => sp.flip("event", o); Chip { icon: "calendar-blank"; text: "14:00" } }
                Part { label: "unread mail"; on: sp.shown("mail"); editable: sp.editable; onFlip: (o) => sp.flip("mail", o); Chip { icon: "envelope-simple"; text: "3 unread" } }
            }
            Column {
                id: idleRight
                width: Math.min(Theme.px(130) * sp.fs, parent.width * 0.3)
                anchors.right: parent.right; anchors.rightMargin: parent.m
                y: parent.m * 0.7 + Theme.px(22) * sp.fs
                spacing: Theme.px(5) * sp.fs
                // four cards share what's left under the status line
                readonly property real cardH: Math.min(Theme.px(52) * sp.fs, (parent.height - y - parent.m * 0.8 - 3 * spacing) / 4)
                Part { label: "weather"; on: sp.shown("weather"); editable: sp.editable; onFlip: (o) => sp.flip("weather", o)
                    Card { width: idleRight.width; height: idleRight.cardH; icon: "cloud-sun"; head: "weather"; big: "12° · cloudy"; small: "rain at 17:00" } }
                Part { label: "word of the day"; on: sp.shown("word"); editable: sp.editable; onFlip: (o) => sp.flip("word", o)
                    Card { width: idleRight.width; height: idleRight.cardH; icon: "book-open"; head: "word of the day"; big: "serendipity"; small: "" } }
                Part { label: "now playing"; on: sp.shown("media"); editable: sp.editable; onFlip: (o) => sp.flip("media", o)
                    Card { width: idleRight.width; height: idleRight.cardH; icon: "music-notes"; head: "playing"; big: "title"; small: "artist" } }
                Part { label: "notifications"; on: sp.shown("notifs"); editable: sp.editable; onFlip: (o) => sp.flip("notifs", o)
                    Card { width: idleRight.width; height: idleRight.cardH; icon: "bell"; head: "notifications"; big: "3"; small: "" } }
            }
        }
    }
}
