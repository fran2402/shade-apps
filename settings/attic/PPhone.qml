import QtQuick
import Shade
import ShadeSettings

// The phone, through KDE Connect: battery, ring, send files and the clipboard, and which
// features run (each a KDE Connect plugin, switched over D-Bus). Pairing new devices too.
Page {
    id: page
    icon: "device-mobile"
    title: "Phone"
    sub: !Sys.has("kdeconnect-cli") ? "needs KDE Connect" : dev ? dev.name + (dev.reachable ? " · connected" : " · out of reach") : "no paired phone"

    property var devices: []        // [{ id, name, paired, reachable }]
    property string devId: Cfg.get("phone.device", "")
    readonly property var dev: devices.find(d => d.id === devId) || devices.find(d => d.paired) || null
    property int charge: -1
    property bool charging: false
    property var plugins: ({})      // plugin id → enabled
    readonly property string base: dev ? "/modules/kdeconnect/devices/" + dev.id : ""
    readonly property string received: Cfg.get("phone.downloads", Sys.home + "/Downloads")
    // where KDE Connect saves what the phone sends: its share plugin's incoming_path, per device
    function chooseReceived() {
        if (!Sys.has("shade-files")) return;
        Sys.run(["shade-files", "--choose", "folder", "--title", "save received files to", "--accept", "use", page.received],
                function (code, out) {
                    let p = "";
                    try { p = (JSON.parse(out.trim().split("\n").pop()).paths || [])[0] || ""; } catch (e) {}
                    if (!p.length) return;
                    Cfg.set("phone.downloads", p);
                    if (page.devId.length) {
                        const conf = Sys.home + "/.config/kdeconnect/" + page.devId + "/kdeconnect_share/config";
                        const old = Sys.read(conf) || "";
                        const line = "incoming_path=" + p;
                        const text = /^incoming_path=.*$/m.test(old) ? old.replace(/^incoming_path=.*$/m, line)
                                   : /^\[General\]$/m.test(old) ? old.replace(/^\[General\]$/m, "[General]\n" + line)
                                   : "[General]\n" + line + "\n" + old;
                        if (!Sys.write(conf, text)) Ui.toast("couldn't write " + conf, true);
                        else Ui.toast("received files go to " + p.replace(Sys.home, "~"));
                    }
                }, "", 0);
    }

    readonly property var features: [
        ["kdeconnect_notifications", "bell", "Notifications", "the phone's notifications show here"],
        ["kdeconnect_clipboard", "clipboard-text", "Shared clipboard", "copy on one, paste on the other"],
        ["kdeconnect_mpriscontrol", "play", "Media control", "phone controls what plays here"],
        ["kdeconnect_mprisremote", "music-notes", "Phone's media here", "the bar controls the phone's player"],
        ["kdeconnect_sms", "chat-circle-text", "Messages", "read and send SMS from here"],
        ["kdeconnect_sftp", "folder-simple", "Browse the phone", "its storage, mounted in Files"],
        ["kdeconnect_share", "share-network", "Send and receive files", ""],
        ["kdeconnect_telephony", "phone", "Calls", "a notification when it rings"],
        ["kdeconnect_findmyphone", "bell-ringing", "Ring the phone", ""],
        ["kdeconnect_runcommand", "terminal-window", "Run commands", "from the phone, here"]
    ]

    function load() {
        Sys.run(["kdeconnect-cli", "-l", "--id-name-only"], function (code, out) {
            const all = Cfg.lines(out).map(l => { const i = l.indexOf(" "); return { id: l.slice(0, i), name: l.slice(i + 1), paired: false, reachable: false } });
            Sys.run(["kdeconnect-cli", "-a", "--id-only"], function (c2, reach) {
                const r = Cfg.lines(reach);
                Sys.run(["kdeconnect-cli", "--list-available", "--id-only"], function () {});
                // paired = listed by -l and pair state from D-Bus
                page.devices = all.map(d => Object.assign(d, { reachable: r.indexOf(d.id) >= 0 }));
                for (const d of page.devices) pairState(d.id);
                page.details();
            });
        });
    }
    function pairState(id) {
        Sys.dbusProp("session", "org.kde.kdeconnect", "/modules/kdeconnect/devices/" + id, "org.kde.kdeconnect.device", "isPaired", function (ok, res) {
            if (!ok) return;
            page.devices = page.devices.map(d => d.id === id ? Object.assign({}, d, { paired: !!res[0] }) : d);
        });
    }
    function details() {
        if (!dev) return;
        Sys.dbusProp("session", "org.kde.kdeconnect", base + "/battery", "org.kde.kdeconnect.device.battery", "charge", (ok, r) => page.charge = ok ? r[0] : -1);
        Sys.dbusProp("session", "org.kde.kdeconnect", base + "/battery", "org.kde.kdeconnect.device.battery", "isCharging", (ok, r) => page.charging = ok && !!r[0]);
        for (const f of features) {
            const id = f[0];
            Sys.dbus("session", "org.kde.kdeconnect", base, "org.kde.kdeconnect.device", "isPluginEnabled", [id], function (ok, r) {
                if (!ok) return;
                const p = Object.assign({}, page.plugins);
                p[id] = !!r[0];
                page.plugins = p;
            });
        }
    }
    function setPlugin(id, on) {
        Sys.dbus("session", "org.kde.kdeconnect", base, "org.kde.kdeconnect.device", "setPluginEnabled", [id, on], function (ok, r) {
            if (!ok) { Ui.toast("KDE Connect: " + r, true); return; }
            const p = Object.assign({}, page.plugins);
            p[id] = on;
            page.plugins = p;
        });
    }
    function cli(args, msg) { Ui.run(["kdeconnect-cli", "-d", dev.id].concat(args), () => { if (msg) Ui.toast(msg) }, "KDE Connect") }

    Component.onCompleted: load()
    Timer { interval: 20000; running: true; repeat: true; onTriggered: page.load() }

    Band {
        Card { span: 3; title: page.dev ? page.dev.name : "No phone"; sub: page.dev ? (page.dev.reachable ? "connected" : "out of reach") : "pair one below"; height: Theme.px(200)
            Row {
                anchors.fill: parent; spacing: Theme.s3
                Rectangle { width: Theme.px(78); height: parent.height; radius: Theme.px(12); color: Qt.rgba(0, 0, 0, 0.25); border.width: Theme.borderWidth; border.color: Theme.border
                    Column { x: Theme.px(8); y: Theme.px(10); width: parent.width - Theme.px(16); spacing: Theme.px(6)
                        Txt { text: Qt.formatTime(new Date(), "HH:mm"); font.pixelSize: Theme.fs(18); font.weight: Theme.wHeavy; color: Theme.textPrimary }
                        Rectangle { width: parent.width; height: Theme.px(4); radius: 2; color: Theme.line
                            Rectangle { width: parent.width * Math.max(0, page.charge) / 100; height: parent.height; radius: 2; color: page.charging ? Theme.primary : Theme.tertiary } }
                        Txt { text: page.charge >= 0 ? page.charge + "%" : "–"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint } } }
                Column { anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(4)
                    Txt { text: page.dev && page.dev.reachable ? "● connected" : "○ away"; color: page.dev && page.dev.reachable ? Theme.green : Theme.textFaint; font.pixelSize: Theme.fsCaption }
                    Txt { text: page.charge >= 0 ? page.charge + " %" + (page.charging ? ", charging" : "") : "no battery report"; color: Theme.textBody; font.pixelSize: Theme.fsCaption }
                    Txt { text: Ui.plural(page.devices.length, "device") + " paired"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption } }
            } }
        Card { span: 2; title: "Battery"; height: Theme.px(200)
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: Math.max(0, page.charge) / 100; color: page.charging ? Theme.primary : page.charge < 20 ? Theme.red : Theme.tertiary
                center: page.charge >= 0 ? page.charge + "%" : "–"; centerSub: page.charging ? "charging" : "" } }
        Card { span: 7; title: "What it shares"; sub: "KDE Connect plugins switched on"; note: page.features.filter(f => page.plugins[f[0]]).length + " of " + page.features.length; height: Theme.px(200)
            Flow { anchors.fill: parent; spacing: Theme.s2
                Repeater { model: page.features
                    Rectangle { required property var modelData
                        readonly property bool on: !!page.plugins[modelData[0]]
                        width: fl.implicitWidth + Theme.px(30); height: Theme.px(28); radius: Theme.rControl
                        color: on ? Theme.soft(Theme.primary, 0.14) : Theme.inner; border.width: 1; border.color: on ? Theme.primary : Theme.line
                        Row { id: fl; anchors.centerIn: parent; spacing: Theme.px(6)
                            Icon { name: modelData[1]; size: Theme.px(13); color: parent.parent.on ? Theme.primary : Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                            Txt { text: modelData[2]; font.pixelSize: Theme.fsCaption; color: parent.parent.on ? Theme.textPrimary : Theme.textFaint; anchors.verticalCenter: parent.verticalCenter } } } } } }
    }

    Note {
        visible: !Sys.has("kdeconnect-cli")
        icon: "warning"; tint: Theme.yellow
        text: "KDE Connect isn't installed: pacman -S kdeconnect, then install the app on the phone and open it on the same network."
    }

    Well {
        visible: page.dev !== null
        Row {
            width: parent.width
            spacing: Theme.s3
            Tile { icon: "device-mobile"; size: Theme.px(52); tint: page.dev && page.dev.reachable ? Theme.primary : Theme.inner }
            Column {
                width: parent.width - Theme.px(52) - Theme.s3 - acts.width - Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Txt { text: page.dev ? page.dev.name : ""; color: Theme.textPrimary; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
                Txt { text: page.dev ? (page.dev.reachable ? "connected" : "out of reach, last seen paired") + (page.charge >= 0 ? " · " + page.charge + " %" + (page.charging ? ", charging" : "") : "") : ""
                    color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                Meter { visible: page.charge >= 0; width: Theme.px(220); frac: page.charge / 100; fill: page.charge < 20 ? Theme.red : Theme.tertiary }
            }
            Row {
                id: acts
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                enabled: page.dev && page.dev.reachable
                opacity: enabled ? 1 : 0.45
                Button { kind: "outline"; icon: "bell-ringing"; text: "ring"; onClicked: page.cli(["--ring"], "ringing") }
                Button { kind: "outline"; icon: "clipboard-text"; text: "send clipboard"; onClicked: page.cli(["--send-clipboard"], "clipboard sent") }
                Button {
                    kind: "primary"; icon: "paper-plane-tilt"; text: "send files"
                    onClicked: Sys.run(["shade-files", "--choose", "open", "--multiple"], function (code, out) {
                        let paths = [];
                        try { paths = JSON.parse(out).paths || []; } catch (e) {}
                        for (const p of paths) page.cli(["--share", p]);
                        if (paths.length) Ui.toast("sending " + paths.length + (paths.length === 1 ? " file" : " files"));
                    }, "", 600000)
                }
                Button { kind: "outline"; icon: "folder-open"; text: "browse"; visible: page.plugins["kdeconnect_sftp"] === true
                    onClicked: Sys.dbus("session", "org.kde.kdeconnect", page.base + "/sftp", "org.kde.kdeconnect.device.sftp", "mountAndWait", [], function (ok) {
                        Sys.dbus("session", "org.kde.kdeconnect", page.base + "/sftp", "org.kde.kdeconnect.device.sftp", "mountPoint", [], function (ok2, r) {
                            if (ok2 && r[0]) Sys.detach(["shade-files", r[0]]); else Ui.toast("couldn't mount the phone", true);
                        });
                    }) }
            }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "toggle-right"; text: "features"; context: page.dev ? page.dev.name : ""
            enabled: page.dev !== null
            Repeater {
                model: page.features
                delegate: SRow {
                    required property var modelData
                    icon: modelData[1]; text: modelData[2]; sub: modelData[3]
                    Toggle { on: page.plugins[modelData[0]] === true; onToggled: (v) => page.setPlugin(modelData[0], v) }
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "devices"; text: "devices"; context: page.devices.length + " known"
                Repeater {
                    model: page.devices
                    delegate: SRow {
                        required property var modelData
                        tile: true; icon: "device-mobile"
                        tint: modelData.reachable ? Theme.primary : Theme.inner
                        text: modelData.name
                        sub: (modelData.paired ? "paired" : "not paired") + (modelData.reachable ? " · on this network" : "")
                        clickable: modelData.paired
                        selected: page.dev && page.dev.id === modelData.id
                        onClicked: { Cfg.set("phone.device", modelData.id); page.devId = modelData.id; page.plugins = {}; page.details() }
                        Button { visible: !modelData.paired && modelData.reachable; compact: true; kind: "outline"; text: "pair"
                            onClicked: Ui.run(["kdeconnect-cli", "-d", modelData.id, "--pair"], () => Ui.toast("accept the request on " + modelData.name)) }
                        Button { visible: modelData.paired; compact: true; icon: "link-break"; tip: "unpair"
                            onClicked: Ui.run(["kdeconnect-cli", "-d", modelData.id, "--unpair"], page.load) }
                    }
                }
                SRow {
                    icon: "arrows-clockwise"; text: "Look for devices"; sub: "same Wi-Fi, KDE Connect open on the phone"; clickable: true
                    onClicked: Ui.run(["kdeconnect-cli", "--refresh"], () => { Ui.toast("looking…"); refresher.start() })
                    Timer { id: refresher; interval: 3000; onTriggered: page.load() }
                }
            }
            Group {
                width: parent.width
                icon: "tray-arrow-down"; text: "received files"
                SRow {
                    icon: "folder-simple"; text: "Save to"; sub: page.received.replace(Sys.home, "~")
                    Row {
                        spacing: Theme.s2
                        Button { compact: true; kind: "outline"; text: "change…"; onClicked: page.chooseReceived() }
                        Button { compact: true; kind: "outline"; text: "open"; onClicked: Sys.detach(["shade-files", page.received]) }
                    }
                }
                SRow { icon: "bell"; text: "Show on the lock screen"; sub: "phone notifications while locked"
                    Toggle { on: Cfg.get("lock.phoneNotifications", true); onToggled: (v) => Cfg.set("lock.phoneNotifications", v) } }
                SRow { icon: "monitor-play"; text: "Mirror the screen"; sub: Sys.has("scrcpy") ? "scrcpy over USB or adb wifi" : "needs scrcpy"; clickable: Sys.has("scrcpy")
                    onClicked: Sys.detach(["scrcpy", "--window-title=shade-phone"]) }
            }
        }
    }
}
