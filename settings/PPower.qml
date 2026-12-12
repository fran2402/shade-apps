import QtQuick
import Shade
import ShadeSettings

// Battery (the shell's battery.py: state, 12 h history, conservation), the power profile
// (powerprofilesctl), what happens when idle, on the lid and on the power button (logind
// drop-in, through pkexec), and what's using the processor right now.
Page {
    id: page
    icon: "battery-high"
    title: "Power & battery"
    sub: !d.present ? "no battery: on mains" : d.capacity + " %" + (d.charging ? ", charging" : d.ac ? ", plugged in" : "") + (d.eta_min ? " · " + Cfg.duration(d.eta_min * 60) + (d.charging ? " to full" : " left") : "")

    property var d: ({ present: false })
    property var busiest: []
    readonly property var cons: d.conservation || ({ available: false, on: false })
    readonly property string logindConf: "/etc/systemd/logind.conf.d/50-shade.conf"
    property var logind: ({})
    readonly property var acts: [["suspend", "suspend"], ["lock", "lock"], ["hibernate", "hibernate"], ["ignore", "nothing"], ["poweroff", "power off"]]

    function load() {
        Sys.run(["python3", Sys.shadeDir + "/scripts/battery.py"], function (code, out) {
            try { page.d = JSON.parse(out); } catch (e) {}
        });
        Sys.run(["ps", "-eo", "comm,%cpu,rss", "--sort=-%cpu", "--no-headers"], function (code, out) {
            page.busiest = Cfg.lines(out).map(l => { const f = l.trim().split(/\s+/); return { name: f[0], cpu: parseFloat(f[1]), rss: parseInt(f[2]) * 1024 } }).filter(p => p.rss > 0 && p.name !== "shade-settings" && p.name !== "ps").slice(0, 5);
        });
        const conf = {};
        for (const f of ["/etc/systemd/logind.conf"].concat(Sys.list("/etc/systemd/logind.conf.d", ["*.conf"]).map(x => "/etc/systemd/logind.conf.d/" + x))) {
            for (const l of Cfg.lines(Sys.read(f))) { const m = l.match(/^\s*(Handle\w+|IdleAction\w*)\s*=\s*(\S+)/); if (m) conf[m[1]] = m[2]; }
        }
        logind = conf;
    }
    function setLogind(key, value) {
        const c = Object.assign({}, logind);
        c[key] = value;
        let text = "# written by shade-settings\n[Login]\n";
        for (const k of ["HandleLidSwitch", "HandleLidSwitchExternalPower", "HandleLidSwitchDocked", "HandlePowerKey"]) if (c[k]) text += k + "=" + c[k] + "\n";
        Ui.toast("asking for permission…");
        Sys.run(["pkexec", "sh", "-c", 'mkdir -p /etc/systemd/logind.conf.d && cat > "$1" && systemctl kill -s HUP systemd-logind', "_", logindConf], function (code, out, err) {
            if (code === 0) { page.logind = c; Ui.toast("saved"); }
            else Ui.toast(code === 126 ? "not allowed" : (err || "failed").trim(), true);
        }, text, 120000);
    }
    function setCons(on) {
        if (!cons.available) return;
        const v = cons.kind === "ideapad" ? (on ? "1" : "0") : (on ? String(cons.cap) : "100");
        Ui.toast("asking for permission…");
        Sys.run(["pkexec", "sh", "-c", 'printf %s "$1" > "$2"', "_", v, cons.path], function (code) {
            if (code === 0) Ui.toast(on ? "charging stops at " + cons.cap + " %" : "charging to 100 %");
            page.load();
        }, "", 120000);
    }
    Component.onCompleted: load()
    Timer { interval: 10000; running: true; repeat: true; onTriggered: page.load() }

    Flow {
        width: parent.width
        spacing: page.gap
        Column {
            width: page.half
            spacing: Theme.px(18)
        Well {
            visible: page.d.present
            width: parent.width
            Row {
                spacing: Theme.s3
                Txt { text: page.d.capacity + "%"; color: Theme.textPrimary; font.pixelSize: Theme.fsDisplay; font.weight: Theme.wHeavy }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(3)
                    Txt { text: page.d.charging ? "charging" + (page.d.watts ? " at " + page.d.watts + " W" : "") : page.d.ac ? "plugged in" : "on battery" + (page.d.watts ? ", using " + page.d.watts + " W" : "")
                        color: Theme.textPrimary; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                    Txt { text: page.d.eta_min ? Cfg.duration(page.d.eta_min * 60) + (page.d.charging ? " to " + page.d.target + " %" : " left") : ""
                        color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                }
            }
            // 12 h of charge, a bar per half hour
            Item {
                width: parent.width
                height: Theme.px(92)
                Row {
                    id: bars
                    anchors.fill: parent
                    anchors.bottomMargin: Theme.px(16)
                    spacing: Theme.px(3)
                    Repeater {
                        model: page.d.history || []
                        delegate: Item {
                            required property var modelData
                            width: (bars.width - bars.spacing * 23) / 24
                            height: bars.height
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: modelData ? Math.max(2, parent.height * modelData.cap / 100) : 2
                                radius: Theme.px(1)
                                color: !modelData ? Theme.hair : modelData.chg ? Theme.primary : modelData.cap < 20 ? Theme.red : Theme.tertiary
                                opacity: modelData ? 1 : 0.5
                            }
                        }
                    }
                }
                Txt { anchors.left: parent.left; anchors.bottom: parent.bottom; text: page.d.history_start || ""; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsMicro }
                Txt { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; text: page.d.history_mid || ""; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsMicro }
                Txt { anchors.right: parent.right; anchors.bottom: parent.bottom; text: "now"; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsMicro }
            }
            Grid {
                width: parent.width
                columns: 4
                spacing: Theme.s2
                Kv { width: (parent.width - Theme.s2 * 3) / 4; key: "health"; value: page.d.health ? page.d.health + " %" : "–"; valueColor: page.d.health && page.d.health < 70 ? Theme.yellow : Theme.textPrimary }
                Kv { width: (parent.width - Theme.s2 * 3) / 4; key: "cycles"; value: page.d.cycles !== null && page.d.cycles !== undefined ? String(page.d.cycles) : "–" }
                Kv { width: (parent.width - Theme.s2 * 3) / 4; key: "capacity"; value: page.d.full_wh ? page.d.full_wh.toFixed(1) + " Wh" : "–" }
                Kv { width: (parent.width - Theme.s2 * 3) / 4; key: "design"; value: page.d.design_wh ? page.d.design_wh.toFixed(1) + " Wh" : "–" }
            }
        }
            Group {
                width: parent.width
                icon: "timer"; text: "when idle"
                Slide { icon: "sun-dim"; text: "Dim the screen after"; from: 1; to: 30; value: Cfg.get("idle.dim", 120) / 60
                    format: (v) => Math.round(v) + " min"; onDone: (v) => Cfg.set("idle.dim", Math.round(v) * 60) }
                Slide { icon: "lock-simple"; text: "Idle screen after"; from: 1; to: 60; value: Cfg.get("idle.timeout", 600) / 60
                    format: (v) => Math.round(v) + " min"; onDone: (v) => Cfg.set("idle.timeout", Math.round(v) * 60) }
                SRow {
                    icon: "moon"; text: "Suspend after"; sub: "on battery"
                    Seg {
                        model: [{ text: "15 min" }, { text: "30 min" }, { text: "1 h" }, { text: "never" }]
                        currentIndex: [900, 1800, 3600, 0].indexOf(Cfg.get("idle.suspend", 1800))
                        onActivated: (i) => Cfg.set("idle.suspend", [900, 1800, 3600, 0][i])
                    }
                }
                SRow { icon: "play"; text: "Stay awake while media plays"
                    Toggle { on: Cfg.get("idle.awakeMedia", true); onToggled: (v) => Cfg.set("idle.awakeMedia", v) } }
            }
            Group {
                width: parent.width
                icon: "laptop"; text: "lid & power button"; context: "logind"
                SRow {
                    icon: "laptop"; text: "Closing the lid"
                    Drop { width: Theme.px(150); options: page.acts.slice(0, 4).map(a => ({ text: a[1], value: a[0] }))
                        current: ((page.acts.find(a => a[0] === (page.logind.HandleLidSwitch || "suspend"))) || ["", "suspend"])[1]
                        onPicked: (i, v) => page.setLogind("HandleLidSwitch", v) }
                }
                SRow {
                    icon: "plug"; text: "Closing it while plugged in"
                    Drop { width: Theme.px(150); options: page.acts.slice(0, 4).map(a => ({ text: a[1], value: a[0] }))
                        current: ((page.acts.find(a => a[0] === (page.logind.HandleLidSwitchExternalPower || page.logind.HandleLidSwitch || "suspend"))) || ["", "suspend"])[1]
                        onPicked: (i, v) => page.setLogind("HandleLidSwitchExternalPower", v) }
                }
                SRow {
                    icon: "monitor"; text: "Closing it with a display attached"
                    Drop { width: Theme.px(150); options: page.acts.slice(0, 4).map(a => ({ text: a[1], value: a[0] }))
                        current: ((page.acts.find(a => a[0] === (page.logind.HandleLidSwitchDocked || "ignore"))) || ["", "nothing"])[1]
                        onPicked: (i, v) => page.setLogind("HandleLidSwitchDocked", v) }
                }
                SRow {
                    icon: "power"; text: "Power button"
                    Drop { width: Theme.px(150); options: page.acts.map(a => ({ text: a[1], value: a[0] }))
                        current: ((page.acts.find(a => a[0] === (page.logind.HandlePowerKey || "poweroff"))) || ["", "power off"])[1]
                        onPicked: (i, v) => page.setLogind("HandlePowerKey", v) }
                }
                Note { text: "These are system settings: saving asks for your password once." }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "lightning"; text: "power mode"; context: Sys.has("powerprofilesctl") ? "power-profiles-daemon" : "needs power-profiles-daemon"
                Seg {
                    enabled: Sys.has("powerprofilesctl")
                    model: [{ text: "saver", icon: "leaf" }, { text: "balanced", icon: "scales" }, { text: "performance", icon: "rocket-launch" }]
                    currentIndex: Math.max(0, ["power-saver", "balanced", "performance"].indexOf(page.d.profile || "balanced"))
                    onActivated: (i) => Ui.run(["powerprofilesctl", "set", ["power-saver", "balanced", "performance"][i]], page.load, "power mode")
                }
                SRow {
                    icon: "battery-charging"; text: "Battery care"
                    sub: !page.cons.available ? "this laptop doesn't offer it" : "stop charging at " + page.cons.cap + " %; keeps the battery healthy when it's mostly plugged in"
                    Toggle { enabled: page.cons.available; on: page.cons.on; onToggled: (v) => page.setCons(v) }
                }
                SRow { icon: "leaf"; text: "Saver on low battery"; sub: "switch to saver below 20 %"
                    Toggle { on: Cfg.get("power.autoSaver", true); onToggled: (v) => Cfg.set("power.autoSaver", v) } }
            }
            Group {
                width: parent.width
                icon: "cpu"; text: "using power now"
                Repeater {
                    model: page.busiest
                    delegate: SRow {
                        required property var modelData
                        icon: "cpu"; text: modelData.name; sub: Cfg.bytes(modelData.rss) + " memory"
                        Txt { anchors.verticalCenter: parent.verticalCenter; text: modelData.cpu.toFixed(1) + " %"; color: modelData.cpu > 50 ? Theme.yellow : Theme.textMuted; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                    }
                }
            }
        }
    }
}
