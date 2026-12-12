import QtQuick
import Shade
import ShadeSettings

// Do not disturb (the shell, over its IPC), how popups show, and which apps may show them.
// The shell records every app that sends a notification in ~/.cache/shade/notify-apps.json.
Page {
    id: page
    icon: "bell"
    title: "Notifications"
    sub: dnd ? "do not disturb is on" : "do not disturb is off"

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

    Flow {
        width: parent.width
        spacing: page.gap
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "moon"; text: "do not disturb"
                SRow { icon: "bell-slash"; text: "Do not disturb"; sub: "no popups; notifications still collect in the panel"
                    Toggle { on: page.dnd; onToggled: (v) => page.setDnd(v) } }
                SRow {
                    id: dndRow
                    icon: "calendar-blank"; text: "Schedule"; sub: "on by itself at night"
                    readonly property string sch: Cfg.get("notify.dndSchedule", "off")
                    readonly property bool on: sch !== "off"
                    Toggle { on: dndRow.on; onToggled: (v) => Cfg.set("notify.dndSchedule", v ? "22:00-07:00" : "off") }
                }
                SRow {
                    id: dndSpan
                    visible: dndRow.on
                    icon: "clock"; text: "From – to"; sub: "quiet from the first time until the second"
                    readonly property var span: Ui.span(dndRow.sch, 22 * 60, 7 * 60)
                    ClockPicker { minutes: dndSpan.span[0]; tip: "quiet from"; onPicked: (m) => Cfg.set("notify.dndSchedule", Ui.spanText(m, dndSpan.span[1])) }
                    Txt { text: "–"; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    ClockPicker { minutes: dndSpan.span[1]; tip: "until"; onPicked: (m) => Cfg.set("notify.dndSchedule", Ui.spanText(dndSpan.span[0], m)) }
                }
                SRow { icon: "warning-circle"; text: "Let urgent ones through"; sub: "critical notifications show even then"
                    Toggle { on: Cfg.get("notify.urgentThrough", true); onToggled: (v) => Cfg.set("notify.urgentThrough", v) } }
            }
            Group {
                width: parent.width
                icon: "chat-circle"; text: "popups"
                SRow {
                    icon: "arrows-out-cardinal"; text: "Position"
                    Seg {
                        model: [{ text: "top right" }, { text: "top" }, { text: "bottom right" }]
                        currentIndex: ["top-right", "top", "bottom-right"].indexOf(Cfg.get("notify.position", "top-right"))
                        onActivated: (i) => Cfg.set("notify.position", ["top-right", "top", "bottom-right"][i])
                    }
                }
                Slide { icon: "timer"; text: "Show popups for"; from: 2; to: 15; value: Cfg.get("notify.seconds", 6)
                    format: (v) => Math.round(v) + " s"; onDone: (v) => Cfg.set("notify.seconds", Math.round(v)) }
                SRow {
                    icon: "speaker-high"; text: "Sound"; sub: Cfg.get("notify.sound", "").length ? Cfg.get("notify.sound", "").split("/").pop() : "silent"
                    Button { compact: true; icon: "play"; tip: "play it"; visible: Cfg.get("notify.sound", "").length > 0
                        onClicked: Sys.detach(["pw-play", Cfg.get("notify.sound", "")]) }
                    Drop {
                        width: Theme.px(170)
                        readonly property string dir: "/usr/share/sounds/freedesktop/stereo"
                        options: ["silent"].concat(Sys.list(dir, ["*.oga", "*.ogg", "*.wav"]).map(f => ({ text: f.replace(/\.(oga|ogg|wav)$/, ""), value: dir + "/" + f })))
                        current: Cfg.get("notify.sound", "").length ? Cfg.get("notify.sound", "").split("/").pop().replace(/\.(oga|ogg|wav)$/, "") : "silent"
                        onPicked: (i, v) => { Cfg.set("notify.sound", i === 0 ? "" : v); if (i > 0) Sys.detach(["pw-play", v]) }
                    }
                }
                SRow { icon: "stack"; text: "Group by app"
                    Toggle { on: Cfg.get("notify.group", true); onToggled: (v) => Cfg.set("notify.group", v) } }
            }
        }
        Group {
            width: page.half
            icon: "squares-four"; text: "apps"; context: page.seen.length + " have sent notifications"
            Repeater {
                model: page.seen
                delegate: SRow {
                    required property string modelData
                    required property int index
                    tile: true
                    icon: ""
                    letters: modelData.slice(0, 2).toUpperCase()
                    tint: Theme.accents[index % Theme.accents.length]
                    text: modelData
                    sub: page.muted.indexOf(modelData) >= 0 ? "muted: kept in the panel, no popup" : "popups and sound"
                    Toggle {
                        on: page.muted.indexOf(modelData) < 0
                        onToggled: (v) => {
                            const m = page.muted.filter(x => x !== modelData);
                            if (!v) m.push(modelData);
                            Cfg.set("notify.muted", m);
                        }
                    }
                }
            }
            Note { text: "Apps join this list the first time they send a notification." }
        }
    }
}
