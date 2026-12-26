import QtQuick
import Shade
import ShadeSettings
import QtQuick.Effects
import QtQuick.Shapes

// The shell's lock and idle screens (settings.json: lock.*, idle.*) and the fingerprint reader.
Page {
    id: page
    icon: "lock-simple"
    title: "Lock & idle"
    sub: "one lock screen on desktop, tablet and phone"

    readonly property string image: Sys.expand((Sys.readJson(Sys.home + "/.config/quickshell/wall/config.json") || {}).image || "")
    property string fingers: ""
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: page.now = new Date() }
    // a card of the preview's idle screen
    component Card: Rectangle {
        width: parent.width
        radius: Theme.px(3)
        color: Qt.rgba(0.05, 0.06, 0.04, 0.45)
        border.width: Math.max(2, Theme.px(2)); border.color: Theme.border
    }

    Component.onCompleted: {
        Sys.run(["fprintd-list", Sys.home.split("/").pop()], function (code, out) {
            if (code !== 0) { page.fingers = Sys.has("fprintd-list") ? "none enrolled" : "no reader (fprintd isn't installed)"; return; }
            const n = (out.match(/#\d+:/g) || []).length;
            page.fingers = n ? n + (n === 1 ? " finger" : " fingers") + " enrolled" : "none enrolled";
        });
    }

    Flow {
        width: parent.width
        spacing: page.gap
        // preview: the idle / lock screen as it is set up (the shell's Idle.qml, small)
        Item {
            width: page.previewWidth
            height: width * 288 / 460
            Item {
                id: prev
                width: Theme.px(460)
                height: Theme.px(288)
                scale: parent.width / width
                transformOrigin: Item.TopLeft
                clip: true
                Rectangle { anchors.fill: parent; radius: Theme.rounding; color: Theme.base }
                // the idle screen draws the frosted wallpaper (make-bg's, ~/.cache/bootsplash/bg.png)
                // when there is one, else the picture blurred
                readonly property string frost: Sys.exists(Sys.home + "/.cache/bootsplash/bg.png") ? Sys.home + "/.cache/bootsplash/bg.png" : ""
                Image { id: wallImg; anchors.fill: parent; visible: prev.frost.length > 0; source: prev.frost.length ? "file://" + prev.frost : page.image.length ? "file://" + page.image : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false; sourceSize.width: Theme.px(480) }
                MultiEffect { anchors.fill: parent; visible: !prev.frost.length; source: wallImg; autoPaddingEnabled: false; blurEnabled: true; blur: 1.0; blurMax: 48 }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.35) }
                        GradientStop { position: 0.6; color: Qt.rgba(0, 0, 0, 0.4) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.6) }
                    }
                }
                // top right: network and battery
                Row {
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.px(14)
                    spacing: Theme.px(4)
                    Icon { name: "wifi-high"; size: Theme.px(8); color: Theme.textBody }
                    Txt { text: "wi-fi"; color: Theme.textBody; font.pixelSize: Theme.fs(7) }
                    Item { width: Theme.px(4); height: 1 }
                    Icon { name: "battery-high"; size: Theme.px(8); color: Theme.textBody }
                    Txt { text: "80 %"; color: Theme.textBody; font.pixelSize: Theme.fs(7) }
                }
                // bottom left: the clock in its style, the date, at a glance
                Column {
                    x: Theme.px(18)
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.px(16)
                    spacing: Theme.px(3)
                    readonly property string style: Cfg.get("lock.clock", "large")
                    // large: the outlined clock, as the shell draws it
                    Shape {
                        id: outlined
                        visible: parent.style === "large"
                        readonly property string text: Qt.formatTime(page.now, "HH:mm")
                        Txt { id: clockFont; visible: false; font.pixelSize: Theme.fs(64); font.weight: Theme.wHeavy }
                        TextMetrics { id: ctm; font: clockFont.font; text: outlined.text }
                        implicitWidth: ctm.tightBoundingRect.width + 4
                        implicitHeight: ctm.tightBoundingRect.height + 4
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Theme.textPrimary
                            strokeWidth: 1.2
                            fillColor: "transparent"
                            joinStyle: ShapePath.RoundJoin
                            PathText { x: 2 - ctm.tightBoundingRect.x; y: 2 - ctm.tightBoundingRect.y; font: clockFont.font; text: outlined.text }
                        }
                    }
                    Column {
                        visible: parent.style === "stacked"
                        spacing: -Theme.px(10)
                        Txt { text: Qt.formatTime(page.now, "HH"); font.pixelSize: Theme.fs(48); font.weight: Theme.wHeavy }
                        Txt { text: Qt.formatTime(page.now, "mm"); color: Theme.primary; font.pixelSize: Theme.fs(48); font.weight: Theme.wHeavy }
                    }
                    Txt { visible: parent.style === "minimal"; text: Qt.formatTime(page.now, "HH:mm"); font.pixelSize: Theme.fs(28); font.weight: Theme.wHeavy }
                    Txt { text: Qt.formatDate(page.now, "dddd · d MMMM"); font.pixelSize: Theme.fs(9); font.letterSpacing: 1.5 }
                    Row {
                        visible: Cfg.get("lock.glance", true)
                        topPadding: Theme.px(4)
                        spacing: Theme.px(9)
                        Repeater {
                            model: [["cloud-sun", "5°", "fog"], ["calendar-blank", "meeting", "in 2 h"], ["envelope-simple", "1", "unread"]]
                            delegate: Row {
                                required property var modelData
                                spacing: Theme.px(3)
                                Icon { name: modelData[0]; size: Theme.px(7); color: Theme.textBody; anchors.verticalCenter: parent.verticalCenter }
                                Txt { text: modelData[1]; font.pixelSize: Theme.fs(6); font.weight: Theme.wHeavy }
                                Txt { text: modelData[2]; color: Theme.textMuted; font.pixelSize: Theme.fs(6) }
                            }
                        }
                    }
                }
                // bottom right: weather, word of the day, what's playing, notifications
                Column {
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.rightMargin: Theme.px(14); anchors.bottomMargin: Theme.px(16)
                    width: Theme.px(118)
                    spacing: Theme.px(4)
                    Card {
                        height: Theme.px(62)
                        Column {
                            x: Theme.px(6); y: Theme.px(5); spacing: Theme.px(4)
                            Txt { text: "5°"; font.pixelSize: Theme.fs(12); font.weight: Theme.wHeavy }
                            Rectangle { width: Theme.px(100); height: Theme.px(14); radius: 2; color: Theme.soft(Theme.tertiary, 0.25) }
                            Rectangle { width: Theme.px(80); height: Theme.px(3); radius: 1; color: Theme.tertiary }
                            Rectangle { width: Theme.px(60); height: Theme.px(3); radius: 1; color: Theme.tertiary }
                        }
                    }
                    Card {
                        height: Theme.px(30)
                        Column { x: Theme.px(6); y: Theme.px(5); spacing: Theme.px(3)
                            Txt { text: "WORD OF THE DAY"; color: Theme.primary; font.pixelSize: Theme.fs(5); font.weight: Theme.wHeavy }
                            Rectangle { width: Theme.px(70); height: Theme.px(4); radius: 1; color: Theme.textBody } }
                    }
                    Card {
                        visible: Cfg.get("lock.media", true)
                        height: Theme.px(28)
                        Row { x: Theme.px(5); anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(5)
                            Rectangle { width: Theme.px(18); height: width; radius: 2; color: Theme.inner; Icon { anchors.centerIn: parent; name: "music-notes"; size: Theme.px(9); color: Theme.primary } }
                            Column { anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(3)
                                Txt { text: "now playing"; font.pixelSize: Theme.fs(6); font.weight: Theme.wStrong }
                                Rectangle { width: Theme.px(60); height: Theme.px(3); radius: 1; color: Theme.tertiary } } }
                    }
                    Card {
                        readonly property string mode: Cfg.get("lock.notifications", "count")
                        visible: mode !== "none"
                        height: nc.implicitHeight + Theme.px(10)
                        Column {
                            id: nc
                            x: Theme.px(6); y: Theme.px(5); spacing: Theme.px(3)
                            Row { spacing: Theme.px(4)
                                Icon { name: "bell"; size: Theme.px(7); color: Theme.primary }
                                Txt { text: "3 notifications"; font.pixelSize: Theme.fs(6); font.weight: Theme.wStrong } }
                            Repeater {
                                model: parent.parent.mode === "all" ? ["Mail · a new message", "Phone · missed call", "Updates · 37 updates"] : []
                                delegate: Txt { required property string modelData; text: modelData; color: Theme.textBody; font.pixelSize: Theme.fs(5) }
                            }
                        }
                    }
                }
            }
        }
        Group {
            width: page.besidePreview
            icon: "lock-simple"; text: "lock screen"; context: "the shell's lock and idle screen"
            SRow {
                icon: "clock"; text: "Clock style"
                Seg {
                    model: [{ text: "large" }, { text: "stacked" }, { text: "minimal" }]
                    currentIndex: ["large", "stacked", "minimal"].indexOf(Cfg.get("lock.clock", "large"))
                    onActivated: (i) => Cfg.set("lock.clock", ["large", "stacked", "minimal"][i])
                }
            }
            SRow { icon: "cloud-sun"; text: "At a glance"; sub: "weather, next event, unread mail"
                Toggle { on: Cfg.get("lock.glance", true); onToggled: (v) => Cfg.set("lock.glance", v) } }
            SRow { icon: "music-notes"; text: "Media controls"
                Toggle { on: Cfg.get("lock.media", true); onToggled: (v) => Cfg.set("lock.media", v) } }
            SRow {
                icon: "bell"; text: "Notifications"; sub: "on the lock screen"
                Seg {
                    model: [{ text: "all" }, { text: "count" }, { text: "none" }]
                    currentIndex: ["all", "count", "none"].indexOf(Cfg.get("lock.notifications", "count"))
                    onActivated: (i) => Cfg.set("lock.notifications", ["all", "count", "none"][i])
                }
            }
            SRow {
                icon: "fingerprint"; text: "Unlock with fingerprint"; sub: page.fingers
                Button { kind: "outline"; compact: true; icon: "plus"; text: "enroll"; visible: Sys.has("fprintd-enroll"); onClicked: Sys.openTerminal(["fprintd-enroll"], "enroll a finger") }
                Toggle { on: Cfg.get("lock.fingerprint", true); enabled: Sys.has("fprintd-verify"); onToggled: (v) => Cfg.set("lock.fingerprint", v) }
            }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "moon"; text: "idle screen"
            SRow { icon: "monitor"; text: "Show the idle screen"; sub: "clock, weather and what's playing while you're away"
                Toggle { on: Cfg.get("idle.show", true); onToggled: (v) => Cfg.set("idle.show", v) } }
            Slide {
                enabled: Cfg.get("idle.show", true)
                icon: "timer"; text: "Show it after"; from: 1; to: 30; value: Cfg.get("idle.timeout", 600) / 60
                format: (v) => Math.round(v) + " min"
                onDone: (v) => Cfg.set("idle.timeout", Math.round(v) * 60)
            }
            SRow { icon: "sun-dim"; text: "Dim instead"; sub: "skip the idle screen, only dim the display"
                Toggle { on: Cfg.get("idle.dimOnly", false); onToggled: (v) => Cfg.set("idle.dimOnly", v) } }
            SRow { icon: "coffee"; text: "Stay awake during media"; sub: "while video plays or audio is on"
                Toggle { on: Cfg.get("idle.awakeMedia", true); onToggled: (v) => Cfg.set("idle.awakeMedia", v) } }
        }
        Group {
            width: page.half
            icon: "shield-check"; text: "security"
            Slide {
                // seconds after the idle screen comes up (or after the idle time, without one); -1 never
                readonly property var steps: [0, 30, 60, 120, 300, 600, 900, 1800, -1]
                readonly property var names: ["at once", "30 s", "1 min", "2 min", "5 min", "10 min", "15 min", "30 min", "never"]
                icon: "lock-simple"; text: "Require the password"; sub: Cfg.get("idle.show", true) ? "after the idle screen comes up" : "after the idle time"
                from: 0; to: steps.length - 1; step: 1
                value: Math.max(0, steps.indexOf(Cfg.get("lock.after", 60)))
                format: (v) => names[Math.round(v)]
                onDone: (v) => Cfg.set("lock.after", steps[Math.round(v)])
            }
            SRow { icon: "laptop"; text: "Lock when the lid closes"
                Toggle { on: Cfg.get("lock.lid", true); onToggled: (v) => Cfg.set("lock.lid", v) } }
            SRow { icon: "bluetooth"; text: "Lock when the phone leaves"; sub: "your phone drops out of KDE Connect"
                Toggle { on: Cfg.get("lock.phone", false); enabled: Sys.has("kdeconnect-cli"); onToggled: (v) => Cfg.set("lock.phone", v) } }
        }
    }
    Note { text: "Kept in ~/.config/shade/settings.json; the shell's idle and lock screens follow it as you change it." }
}
