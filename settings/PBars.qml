import QtQuick
import Shade
import ShadeSettings

// The bar and what pops out of it: the layout editor (settings.json bar.layout, which the shell's
// Bar.qml reads live), the clock, how a few modules show; then notifications: do not disturb (the
// shell, over its IPC), how popups show, and which apps may show them. The shell records every app
// that sends a notification in ~/.cache/shade/notify-apps.json.
Page {
    id: page
    icon: "rows"
    title: "Bar & notifications"
    resetKeys: ["bar.", "notify."]
    readonly property string image: Sys.expand((Sys.readJson(Cfg.wallConf) || {}).image || "")
    property bool dnd: Cfg.get("notify.dnd", false)
    readonly property var muted: Cfg.get("notify.muted", [])
    readonly property var seen: {
        const s = Sys.readJson(Sys.home + "/.cache/shade/notify-apps.json");
        return Array.isArray(s) ? s : [];
    }
    function setDnd(on) {
        dnd = on;
        Cfg.set("notify.dnd", on);
        Sys.run(["qs", "-c", "shade", "ipc", "call", "shade", "setDnd", on ? "true" : "false"], function () {});
    }
    Component.onCompleted: Sys.run(["qs", "-c", "shade", "ipc", "call", "shade", "dndState"], function (code, out) {
        if (code === 0 && out.trim().length) page.dnd = out.trim() === "true";
    })

    readonly property string pos: Cfg.get("notify.position", "top-right")
    readonly property string sched: Cfg.get("notify.dndSchedule", "off")

    Masonry {
        Sec {
            wide: true
            icon: "rows"; title: "Layout"; note: "drag a module to where it should go, then apply"
            BarLayout { width: parent.width; wallpaper: page.image }
        }
        Sec {
            icon: "clock"; title: "Clock"
            Choice { icon: "clock"; title: "Time"; current: Cfg.get("bar.clock24", true) ? "24-hour" : "12-hour"; options: ["24-hour", "12-hour"]; onPicked: (v) => Cfg.set("bar.clock24", v === "24-hour") }
            Tog { icon: "timer"; title: "Show seconds"; checked: Cfg.get("bar.seconds", false); onToggled: (v) => Cfg.set("bar.seconds", v) }
            Choice { icon: "calendar-blank"; title: "Date"; stacked: true; current: Cfg.get("bar.dateFormat", "ddd, MMM dd")
                options: [{ n: Qt.formatDate(new Date(), "ddd, MMM dd"), v: "ddd, MMM dd" }, { n: Qt.formatDate(new Date(), "MM/dd"), v: "MM/dd" }, { n: Qt.formatDate(new Date(), "yyyy-MM-dd"), v: "yyyy-MM-dd" }, { n: "none", v: "" }]
                onPicked: (v) => Cfg.set("bar.dateFormat", v) }
        }
        Sec {
            icon: "squares-four"; title: "Modules"
            Choice { icon: "squares-four"; title: "Workspaces"; current: Cfg.get("bar.workspaces", "numbers"); options: ["numbers", "dots"]; onPicked: (v) => Cfg.set("bar.workspaces", v) }
            Tog { icon: "battery-high"; title: "Battery percentage"; checked: Cfg.get("bar.batteryPercent", true); onToggled: (v) => Cfg.set("bar.batteryPercent", v) }
            Tog { icon: "wifi-high"; title: "Network name"; sub: "off: the icon only"; checked: Cfg.get("bar.network", "name") === "name"; onToggled: (v) => Cfg.set("bar.network", v ? "name" : "icon") }
            Tog { icon: "thermometer-simple"; title: "Highlight high readings"; sub: "processor, memory and temperature turn red when high"; checked: Cfg.get("bar.meterColors", true); onToggled: (v) => Cfg.set("bar.meterColors", v) }
        }
        Sec {
            icon: "moon"; title: "Quiet hours"; note: "do not disturb itself is on the bar"
            Choice { icon: "calendar-blank"; title: "Turn on by itself"; stacked: true
                current: page.sched === "off" ? "off" : /^\d/.test(page.sched) ? "span" : page.sched
                options: [{ n: "never", v: "off" }, { n: Ui.spanText.apply(null, Ui.span(page.sched, 1320, 420)).replace("-", "–"), v: "span" }, { n: "full screen", v: "fullscreen" }]
                onPicked: (v) => Cfg.set("notify.dndSchedule", v === "span" ? Ui.spanText.apply(null, Ui.span(page.sched, 1320, 420)) : v) }
            Box {
                id: qspan
                visible: /^\d/.test(page.sched)
                icon: "clock"; title: "From – to"
                readonly property var span: Ui.span(page.sched, 22 * 60, 7 * 60)
                ClockPicker { minutes: qspan.span[0]; tip: "quiet from"; onPicked: (m) => Cfg.set("notify.dndSchedule", Ui.spanText(m, Ui.span(page.sched, 1320, 420)[1])) }
                Txt { text: "–"; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                ClockPicker { minutes: qspan.span[1]; tip: "until"; onPicked: (m) => Cfg.set("notify.dndSchedule", Ui.spanText(Ui.span(page.sched, 1320, 420)[0], m)) }
            }
            Tog { icon: "warning-circle"; title: "Let urgent ones through"; checked: Cfg.get("notify.urgentThrough", true); onToggled: (v) => Cfg.set("notify.urgentThrough", v) }
        }
        Sec {
            icon: "bell"; title: "Popups"
            Box {
                icon: ""; title: "Position"; sub: "click a spot on the screen"
                Rectangle {
                    width: Theme.px(150); height: Theme.px(94); radius: Theme.px(5); color: "transparent"; border.width: 2; border.color: Theme.border
                    Grid {
                        x: Theme.px(6); y: Theme.px(6); columns: 3; rows: 3; spacing: Theme.px(4)
                        Repeater {
                            model: ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"]
                            Rectangle { required property string modelData; width: (Theme.px(138) - Theme.px(8)) / 3; height: (Theme.px(82) - Theme.px(8)) / 3; radius: Theme.px(2)
                                color: page.pos === modelData ? Theme.primary : pm.containsMouse ? Theme.soft(Theme.textPrimary, 0.14) : Theme.soft(Theme.textPrimary, 0.06)
                                MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Cfg.set("notify.position", modelData) } }
                        }
                    }
                }
            }
            Sld { icon: "timer"; title: "Popups stay for"; from: 2; to: 15; value: Cfg.get("notify.seconds", 6); format: (v) => Math.round(v) + " s"; onDone: (v) => Cfg.set("notify.seconds", Math.round(v)) }
            PickRow { text: "At most on screen"; values: [1, 2, 3, 4, 5, 6]; value: Cfg.get("notify.max", 4); stageH: Theme.px(60)
                glyph: Component { Column { id: stk; spacing: Theme.px(2); readonly property int n: parent.v; readonly property bool on: parent.here
                    Repeater { model: stk.n; Rectangle { width: Theme.px(26); height: Theme.px(6); radius: Theme.px(2)
                        color: stk.on ? Theme.tertiary : Qt.rgba(1, 1, 1, 0.22) } } } }
                onPicked: (v) => Cfg.set("notify.max", v) }
            Choice { icon: "arrows-left-right"; title: "Width"; current: Cfg.get("notify.width", "normal"); options: ["narrow", "normal", "wide"]; onPicked: (v) => Cfg.set("notify.width", v) }
            Tog { icon: "app-window"; title: "App icons"; checked: Cfg.get("notify.icons", true); onToggled: (v) => Cfg.set("notify.icons", v) }
            Tog { icon: "hand-pointing"; title: "Action buttons"; sub: "reply, open, dismiss"; checked: Cfg.get("notify.actions", true); onToggled: (v) => Cfg.set("notify.actions", v) }
            Tog { icon: "chart-bar"; title: "Progress bars"; sub: "downloads, timers"; checked: Cfg.get("notify.progress", true); onToggled: (v) => Cfg.set("notify.progress", v) }
            Box {
                icon: "speaker-high"; title: "Sound"; sub: Cfg.get("notify.sound", "").length ? Cfg.get("notify.sound", "").split("/").pop() : "silent"
                Button { compact: true; icon: "play"; tip: "play it"; visible: Cfg.get("notify.sound", "").length > 0; onClicked: Sys.detach(["pw-play", Cfg.get("notify.sound", "")]) }
                Drop {
                    width: Theme.px(150)
                    readonly property string dir: "/usr/share/sounds/freedesktop/stereo"
                    options: ["Silent"].concat(Sys.list(dir, ["*.oga", "*.ogg", "*.wav"]).map(f => ({ text: f.replace(/\.(oga|ogg|wav)$/, ""), value: dir + "/" + f })))
                    current: Cfg.get("notify.sound", "").length ? Cfg.get("notify.sound", "").split("/").pop().replace(/\.(oga|ogg|wav)$/, "") : "Silent"
                    onPicked: (i, v) => { Cfg.set("notify.sound", i === 0 ? "" : v); if (i > 0) Sys.detach(["pw-play", v]) }
                }
            }
            Tog { icon: "stack"; title: "Group by app in the panel"; checked: Cfg.get("notify.group", true); onToggled: (v) => Cfg.set("notify.group", v) }
            Clr { icon: "warning-circle"; title: "Urgent color"; sub: "the edge and name of urgent popups"; spec: Cfg.get("notify.urgentColor", "error"); fallback: "#e06c75"; reset: "error"
                uses: "the edge of urgent notifications"; onPicked: (s) => Cfg.set("notify.urgentColor", s) }
        }
        Sec {
            icon: "squares-four"; title: "Apps"; note: "off: kept in the panel, no popup"
            Rows {
                model: page.seen.map(a => { const p = page.prio[a] || "normal"; return { letter: a.slice(0, 2).toUpperCase(), n: a, tag: p, tagColor: p === "high" ? Theme.primary : undefined, tog: page.muted.indexOf(a) < 0 } })
                onToggled: (i, on) => { const a = page.seen[i]; const m = page.muted.filter(x => x !== a); if (!on) m.push(a); Cfg.set("notify.muted", m) }
            }
            Txt { visible: !page.seen.length; width: parent.width; wrapMode: Text.WordWrap; text: "Apps join this list the first time they send a notification."; font.pixelSize: Theme.fs(10); color: Theme.textFaint }
        }
    }
    HyprNote {}
}
