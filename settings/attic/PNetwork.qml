import QtQuick
import Shade
import ShadeSettings

// Wi-Fi (nmcli): networks around, connect with a password, forget, the current link's details.
// Bluetooth (bluetoothctl): power, paired devices, scan and pair. VPNs and airplane mode (nmcli).
Page {
    id: page
    icon: "wifi-high"
    title: "Network & Bluetooth"
    sub: cur ? "connected to " + cur.ssid : wifiOn ? "Wi-Fi on, not connected" : "Wi-Fi off"

    property bool wifiOn: true
    property var nets: []           // [{ ssid, signal, secure, inUse, saved }]
    property var saved: []          // connection names of type wifi
    property var vpns: []           // [{ name, type, active }]
    property var details: ({})      // ip, gateway, dns, device
    property bool scanning: false
    property string asking: ""      // ssid waiting for a password
    readonly property var cur: nets.find(n => n.inUse) || null

    property bool btOn: false
    property bool btScanning: false
    property var bt: []             // [{ mac, name, paired, connected, battery, icon }]

    function loadWifi(rescan) {
        Sys.run(["nmcli", "-t", "radio", "wifi"], (c, o) => page.wifiOn = o.trim() === "enabled");
        Sys.run(["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"], function (c, o) {
            const all = Cfg.lines(o).map(Cfg.nm);
            page.saved = all.filter(x => /wireless/.test(x[1])).map(x => x[0]);
            page.vpns = all.filter(x => /vpn|wireguard/.test(x[1])).map(x => ({ name: x[0], type: x[1], active: x[2] === "yes" }));
        });
        scanning = true;
        Sys.run(["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", rescan ? "yes" : "auto"], function (c, o) {
            const seen = {};
            const list = [];
            for (const l of Cfg.lines(o)) {
                const f = Cfg.nm(l);
                if (!f[1].length) continue;
                const n = { ssid: f[1], signal: parseInt(f[2]) || 0, secure: f[3].length > 0 && f[3] !== "--", inUse: f[0] === "*" };
                if (seen[n.ssid]) { if (n.inUse) seen[n.ssid].inUse = true; continue; }
                seen[n.ssid] = n;
                list.push(n);
            }
            list.sort((a, b) => (b.inUse - a.inUse) || (b.signal - a.signal));
            page.nets = list;
            page.scanning = false;
        }, "", 30000);
        Sys.run(["nmcli", "-t", "-f", "GENERAL.DEVICE,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,GENERAL.HWADDR", "device", "show"], function (c, o) {
            // the first block with an address on a wireless device
            for (const block of o.split("\n\n")) {
                const d = {};
                for (const l of Cfg.lines(block)) { const i = l.indexOf(":"); const k = l.slice(0, i).replace(/\[\d+\]/, ""); if (!d[k]) d[k] = l.slice(i + 1); }
                if (/^wl/.test(d["GENERAL.DEVICE"] || "") && d["IP4.ADDRESS"]) { page.details = d; return; }
            }
            page.details = {};
        });
    }
    function connect(n, password) {
        Ui.toast("connecting to " + n.ssid + "…");
        const cmd = page.saved.indexOf(n.ssid) >= 0 && !password ? ["nmcli", "connection", "up", "id", n.ssid]
                  : ["nmcli", "device", "wifi", "connect", n.ssid].concat(password ? ["password", password] : []);
        Sys.run(cmd, function (code, out, err) {
            if (code === 0) { Ui.toast("connected to " + n.ssid); page.asking = ""; }
            else if (/secrets|password|802-11-wireless-security/i.test(err + out)) { page.asking = n.ssid; Ui.toast("the password didn't work", true); }
            else Ui.toast((err || out).trim().split("\n").pop(), true);
            page.loadWifi(false);
        }, "", 45000);
    }

    function loadBt() {
        Sys.run(["bluetoothctl", "show"], (c, o) => page.btOn = /Powered: yes/.test(o));
        Sys.run(["bluetoothctl", "devices"], function (c, o) {
            const list = [];
            for (const l of Cfg.lines(o)) {
                const m = l.match(/^Device (\S+) (.*)$/);
                if (m) list.push({ mac: m[1], name: m[2], paired: false, connected: false, battery: -1, icon: "" });
            }
            page.bt = list;
            for (const d of list) info(d.mac);
        });
    }
    function info(mac) {
        Sys.run(["bluetoothctl", "info", mac], function (c, o) {
            const g = re => (o.match(re) || [])[1];
            page.bt = page.bt.map(d => d.mac !== mac ? d : Object.assign({}, d, {
                paired: g(/Paired: (\w+)/) === "yes", connected: g(/Connected: (\w+)/) === "yes",
                battery: parseInt(g(/Battery Percentage: \S+ \((\d+)\)/) || "-1"), icon: g(/Icon: (\S+)/) || ""
            }));
        });
    }
    function btIcon(i) {
        return /audio-headset|audio-headphones/.test(i) ? "headphones" : /audio/.test(i) ? "speaker-high" : /phone/.test(i) ? "device-mobile"
             : /mouse/.test(i) ? "mouse-simple" : /keyboard/.test(i) ? "keyboard" : /gaming|joystick/.test(i) ? "game-controller" : "bluetooth";
    }
    function scan() {
        btScanning = true;
        Sys.run(["bluetoothctl", "--timeout", "12", "scan", "on"], function () { page.btScanning = false; page.loadBt(); }, "", 20000);
    }

    Component.onCompleted: { loadWifi(false); loadBt(); }
    Timer { interval: 15000; running: true; repeat: true; onTriggered: { page.loadWifi(false); page.loadBt() } }

    Sampler { id: smp }
    Band {
        Card { span: 4; title: "Download"; sub: smp.iface; note: smp.rxHist.length ? "now " + smp.rate(smp.rxHist[smp.rxHist.length - 1]) : ""; height: Theme.px(190)
            Spark { values: smp.rxHist; color: Theme.tertiary; labels: ["60 s", "30 s", "now"]; min: 0 } }
        Card { span: 4; title: "Upload"; sub: smp.iface; note: smp.txHist.length ? "now " + smp.rate(smp.txHist[smp.txHist.length - 1]) : ""; noteColor: Theme.secondary; height: Theme.px(190)
            Spark { values: smp.txHist; color: Theme.secondary; labels: ["60 s", "30 s", "now"]; min: 0 } }
        Card { span: 2; title: "Signal"; height: Theme.px(190)
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: page.cur ? page.cur.signal / 100 : 0; color: Theme.primary
                center: page.cur ? page.cur.signal + "%" : "–"; centerSub: page.cur ? page.cur.ssid : "not on Wi-Fi" } }
        StatCard { span: 2; height: Theme.px(190); title: "Around"; icon: "wifi-high"; value: String(page.nets.length); unit: "networks"; line: page.bt.length + " bluetooth devices" }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Column {
            width: page.half
            spacing: Theme.px(18)
            Well {
                Row {
                    spacing: Theme.s3
                    Tile { icon: page.cur ? "wifi-high" : "wifi-slash"; tint: page.cur ? Theme.primary : Theme.inner; size: Theme.px(44) }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(3)
                        Txt { text: page.cur ? page.cur.ssid : page.wifiOn ? "not connected" : "Wi-Fi is off"; color: Theme.textPrimary; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
                        Txt { text: page.cur ? "signal " + page.cur.signal + " %" + (page.cur.secure ? " · secured" : " · open") : ""; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                    }
                }
                Grid {
                    visible: page.cur !== null && page.details["IP4.ADDRESS"] !== undefined
                    width: parent.width
                    columns: 2
                    spacing: Theme.s2
                    Kv { width: (parent.width - Theme.s2) / 2; key: "address"; value: (page.details["IP4.ADDRESS"] || "").split("/")[0] }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "gateway"; value: page.details["IP4.GATEWAY"] || "–" }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "dns"; value: page.details["IP4.DNS"] || "–" }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "device"; value: (page.details["GENERAL.DEVICE"] || "") + " · " + (page.details["GENERAL.HWADDR"] || "") }
                }
            }
            Group {
                width: parent.width
                icon: "wifi-high"; text: "wi-fi"; context: page.scanning ? "scanning…" : page.nets.length + " networks"
                SRow {
                    icon: "power"; text: "Wi-Fi"
                    Button { compact: true; icon: "arrows-clockwise"; tip: "scan again"; enabled: page.wifiOn; onClicked: page.loadWifi(true) }
                    Toggle { on: page.wifiOn; onToggled: (v) => { page.wifiOn = v; Ui.run(["nmcli", "radio", "wifi", v ? "on" : "off"], () => page.loadWifi(false)) } }
                }
                Repeater {
                    model: page.wifiOn ? page.nets.slice(0, 14) : []
                    delegate: Column {
                        required property var modelData
                        width: parent.width
                        spacing: Theme.s2
                        SRow {
                            width: parent.width
                            clickable: !modelData.inUse
                            selected: modelData.inUse
                            icon: modelData.signal > 66 ? "wifi-high" : modelData.signal > 40 ? "wifi-medium" : "wifi-low"
                            iconColor: modelData.inUse ? Theme.primary : Theme.textMuted
                            text: modelData.ssid
                            sub: modelData.inUse ? "connected" : page.saved.indexOf(modelData.ssid) >= 0 ? "saved" : ""
                            onClicked: {
                                if (modelData.secure && page.saved.indexOf(modelData.ssid) < 0) page.asking = modelData.ssid;
                                else page.connect(modelData);
                            }
                            Icon { visible: modelData.secure; name: "lock-simple"; size: Theme.px(13); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                            Button { visible: modelData.inUse; compact: true; text: "disconnect"
                                onClicked: Ui.run(["nmcli", "connection", "down", "id", modelData.ssid], () => page.loadWifi(false)) }
                            Button { visible: page.saved.indexOf(modelData.ssid) >= 0; compact: true; icon: "trash"; tip: "forget"
                                onClicked: Ui.run(["nmcli", "connection", "delete", "id", modelData.ssid], () => { Ui.toast("forgot " + modelData.ssid); page.loadWifi(false) }) }
                        }
                        Row {
                            visible: page.asking === modelData.ssid
                            width: parent.width
                            spacing: Theme.s2
                            Field {
                                id: pw
                                width: parent.width - go.width - Theme.s2
                                icon: "key"; placeholder: "password for " + modelData.ssid
                                input.echoMode: TextInput.Password
                                onAccepted: go.clicked()
                                onEscaped: page.asking = ""
                                onVisibleChanged: if (visible) input.forceActiveFocus()
                            }
                            Button { id: go; kind: "primary"; text: "join"; onClicked: { page.connect(modelData, pw.text); pw.text = "" } }
                        }
                    }
                }
                SRow {
                    icon: "eye-slash"; text: "Hidden network…"; clickable: true
                    onClicked: Sys.openTerminal(["nmtui", "connect"], "hidden network")
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "bluetooth"; text: "bluetooth"; context: page.btScanning ? "looking for devices…" : page.bt.filter(d => d.connected).length + " connected"
                SRow {
                    icon: "power"; text: "Bluetooth"
                    Button { compact: true; icon: "magnifying-glass"; text: page.btScanning ? "scanning" : "scan"; enabled: page.btOn && !page.btScanning; onClicked: page.scan() }
                    Toggle { on: page.btOn; onToggled: (v) => { page.btOn = v; Ui.run(["bluetoothctl", "power", v ? "on" : "off"], () => page.loadBt()) } }
                }
                Repeater {
                    model: page.btOn ? page.bt.slice().sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired)) : []
                    delegate: SRow {
                        required property var modelData
                        tile: true
                        tint: modelData.connected ? Theme.primary : modelData.paired ? Theme.secondary : Theme.inner
                        icon: page.btIcon(modelData.icon)
                        text: modelData.name
                        sub: modelData.connected ? "connected" + (modelData.battery >= 0 ? " · battery " + modelData.battery + " %" : "")
                           : modelData.paired ? "paired" : "nearby"
                        Button {
                            compact: true
                            kind: modelData.connected ? "plain" : "outline"
                            text: modelData.connected ? "disconnect" : modelData.paired ? "connect" : "pair"
                            onClicked: {
                                const m = modelData.mac;
                                if (modelData.connected) Ui.run(["bluetoothctl", "disconnect", m], () => page.info(m));
                                else if (modelData.paired) Ui.run(["bluetoothctl", "connect", m], () => page.info(m), "couldn't connect");
                                else Ui.run(["bluetoothctl", "pair", m], () => Ui.run(["bluetoothctl", "trust", m], () => Ui.run(["bluetoothctl", "connect", m], () => page.info(m))), "couldn't pair");
                            }
                        }
                        Button {
                            visible: modelData.paired; compact: true; icon: "trash"; tip: "forget"
                            onClicked: Ui.run(["bluetoothctl", "remove", modelData.mac], () => page.loadBt())
                        }
                    }
                }
                Note { visible: !page.btOn; text: "Bluetooth is off." }
            }
            Group {
                width: parent.width
                icon: "shield-check"; text: "vpn"; context: page.vpns.length ? page.vpns.filter(v => v.active).length + " active" : "none set up"
                Repeater {
                    model: page.vpns
                    delegate: SRow {
                        required property var modelData
                        icon: "shield-check"; iconColor: modelData.active ? Theme.primary : Theme.textMuted
                        text: modelData.name; sub: modelData.type.replace(/^vpn$/, "VPN")
                        Toggle { on: modelData.active
                            onToggled: (v) => Ui.run(["nmcli", "connection", v ? "up" : "down", "id", modelData.name], () => page.loadWifi(false), "VPN") }
                    }
                }
                SRow {
                    icon: "plus-circle"; text: "Import a WireGuard or OpenVPN file…"; clickable: true
                    onClicked: Sys.run(["shade-files", "--choose", "open", "--title", "import a VPN", "--filters", JSON.stringify([{ name: "VPN", globs: ["*.conf", "*.ovpn"] }])], function (code, out) {
                        let p = "";
                        try { p = JSON.parse(out).paths[0]; } catch (e) { return; }
                        Ui.run(["nmcli", "connection", "import", "type", /\.ovpn$/.test(p) ? "openvpn" : "wireguard", "file", p], () => { Ui.toast("imported"); page.loadWifi(false) }, "import");
                    }, "", 600000)
                }
            }
            Group {
                width: parent.width
                icon: "airplane"; text: "airplane mode"
                SRow {
                    icon: "airplane"; text: "Airplane mode"; sub: "every radio off: Wi-Fi, Bluetooth, mobile"
                    Toggle {
                        on: !page.wifiOn && !page.btOn
                        onToggled: (v) => {
                            Ui.run(["nmcli", "radio", "all", v ? "off" : "on"], () => page.loadWifi(false));
                            Ui.run(["rfkill", v ? "block" : "unblock", "bluetooth"], () => page.loadBt());
                        }
                    }
                }
            }
        }
    }
}
