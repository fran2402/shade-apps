import QtQuick
import Shade
import ShadeSettings

// Lock & idle: what happens when you step away (one timeline: dim, the idle screen, lock, sleep,
// each with its own switch), what the idle screen and the lock screen show, and when it locks.
// The shell reads all of it live from settings.json (Automation.qml, Idle.qml, Lock.qml).
Page {
    id: page
    icon: "lock"
    title: "Lock & idle"
    resetKeys: ["lock.", "idle."]
    readonly property string image: Sys.expand((Sys.readJson(Cfg.wallConf) || {}).image || "")
    readonly property string clockStyle: Cfg.get("lock.clock", "large")
    readonly property var layouts: String(Hypr.saved("input:kb_layout", "us")).split(",")
    function c(k, d) { return Cfg.get(k, d) }
    // what the idle screen can show (Idle.qml), all on unless switched off
    readonly property var idleParts: [["clock", "clock", "clock"], ["weather", "cloud-sun", "weather"], ["event", "calendar-blank", "next event"], ["mail", "envelope-simple", "unread mail"],
                                     ["media", "music-notes", "now playing"], ["notifs", "bell", "notifications"], ["word", "book-open", "word of the day"], ["status", "battery-high", "battery and Wi-Fi"]]

    // the two screens, drawn as they show; every part on them switches on and off where it is
    Two {
        min: Theme.px(300)
        Hero {
            width: parent.cell; height: Math.round(Math.min(width * 0.62, Theme.px(300)))
            title: "Lock screen"; sub: "click a part to hide or show it"
            note: page.c("lock.fingerprint", true) ? "fingerprint or password" : "password"
            ScreenPreview {
                anchors.fill: parent; lock: true
                image: page.image
                blur: page.c("lock.blur", 100) / 100; dim: page.c("lock.dim", 40) / 100
                clock: ({ stacked: "big", large: "line", minimal: "minimal", none: "none" })[page.clockStyle] || "line"; align: page.c("lock.align", "left"); seconds: page.c("lock.seconds", false)
                layout: page.layouts[0]
                parts: ({ date: page.c("lock.date", true), glance: page.c("lock.glance", true), media: page.c("lock.media", true),
                          notifs: page.c("lock.notifications", "count") !== "none", avatar: page.c("lock.avatar", true), layout: page.c("lock.layoutHint", true) })
                onFlip: (k, on) => {
                    if (k === "notifs") Cfg.set("lock.notifications", on ? "count" : "none");
                    else Cfg.set(({ date: "lock.date", glance: "lock.glance", media: "lock.media", avatar: "lock.avatar", layout: "lock.layoutHint" })[k], on);
                }
            }
        }
        Hero {
            width: parent.cell; height: Math.round(Math.min(width * 0.62, Theme.px(300)))
            title: "Idle screen"; sub: "click a part to hide or show it"
            ScreenPreview {
                anchors.fill: parent; lock: false; image: page.image; blur: 0.2; dim: 0.6
                parts: { const o = {}; for (const x of page.idleParts) o[x[0]] = page.c("idle.shows." + x[0], true); return o }
                onFlip: (k, on) => Cfg.set("idle.shows." + k, on)
            }
        }
    }

    Masonry {
        Sec {
            wide: true
            icon: "timer"; title: "When you step away"; note: "switch a step off, or drag its marker"
            IdleTimeline { width: parent.width }
            Two {
                min: Theme.px(260)
                WallTrack { enabled: Cfg.get("idle.dimOn", true); text: "Dim to"; image: page.image; look: (v) => ({ shade: 1 - v / 100 }); from: 5; to: 80; value: page.c("idle.dimLevel", 30); format: (v) => Math.round(v) + " %"; onDone: (v) => Cfg.set("idle.dimLevel", Math.round(v)) }
                Tog { icon: "music-notes"; title: "Stay awake while media plays"; sub: "and while an app asks to (video, calls)"; checked: page.c("idle.awakeMedia", true); onToggled: (v) => Cfg.set("idle.awakeMedia", v) }
            }
        }
        Sec {
            icon: "clock"; title: "Lock screen"
            Cards {
                cols: width < Theme.px(360) ? 2 : 4
                model: [["large", "One line", "HH:MM"], ["stacked", "Stacked", "hours over minutes"], ["minimal", "Small", "out of the way"], ["none", "None", "just the picture"]]
                    .map(x => ({ n: x[1], sub: x[2], on: page.clockStyle === x[0] }))
                onPicked: (i) => Cfg.set("lock.clock", ["large", "stacked", "minimal", "none"][i])
            }
            Choice { icon: "arrows-left-right"; title: "Position"; current: page.c("lock.align", "left"); options: ["left", "center", "right"]; onPicked: (v) => Cfg.set("lock.align", v) }
            Tog { icon: "timer"; title: "Show seconds"; checked: page.c("lock.seconds", false); onToggled: (v) => Cfg.set("lock.seconds", v) }
            Choice { icon: "bell"; title: "Notifications"; current: page.c("lock.notifications", "count"); options: [{ n: "hide", v: "none" }, { n: "count", v: "count" }, { n: "latest", v: "all" }]; onPicked: (v) => Cfg.set("lock.notifications", v) }
        }
        Sec {
            icon: "image"; title: "Lock screen background"
            WallTrack { text: "Blur"; look: (v) => ({ blur: v / 100 }); image: page.image; value: page.c("lock.blur", 100); resetTo: 100
                format: (v) => v >= 100 ? "frosted" : Math.round(v) + " %"; onDone: (v) => Cfg.set("lock.blur", Math.round(v)) }
            WallTrack { text: "Darken"; image: page.image; to: 80; value: page.c("lock.dim", 40); resetTo: 40
                onDone: (v) => Cfg.set("lock.dim", Math.round(v)) }
        }
        Sec {
            icon: "lock-simple"; title: "Locking and unlocking"
            Tog { icon: "laptop"; title: "Lock when the lid closes"; checked: page.c("lock.lid", true); onToggled: (v) => Cfg.set("lock.lid", v) }
            Tog { icon: "device-mobile"; title: "Lock when your phone leaves"; sub: "KDE Connect stops reaching it"; checked: page.c("lock.phone", false); onToggled: (v) => Cfg.set("lock.phone", v) }
            Tog { icon: "fingerprint"; title: "Fingerprint"; sub: Sys.exists("/usr/lib/security/pam_fprintd.so") ? "beside the password" : "needs fprintd"; checked: page.c("lock.fingerprint", true); onToggled: (v) => Cfg.set("lock.fingerprint", v) }
            Sld { icon: "hourglass"; title: "No password within"; from: 0; to: 30; value: page.c("lock.grace", 5); format: (v) => Math.round(v) ? Math.round(v) + " s" : "off"; onDone: (v) => Cfg.set("lock.grace", Math.round(v)) }
            Txt { width: parent.width; wrapMode: Text.WordWrap; text: "Moving the mouse or typing this soon after it locked by itself unlocks it again."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        }
    }
}
