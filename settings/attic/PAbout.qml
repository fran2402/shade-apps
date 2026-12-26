import QtQuick
import Shade
import ShadeSettings

// The machine: its name (hostnamectl), the system (os-release, kernel, Hyprland, the shade
// shell's git revision) and hardware (DMI, /proc, lspci). "copy" puts it all on the clipboard.
Page {
    id: page
    icon: "info"
    title: "About"
    sub: model.length ? model : Sys.hostName()

    property string host: Sys.hostName()
    property bool renaming: false
    readonly property var os: {
        const o = {};
        for (const l of Cfg.lines(Sys.read("/etc/os-release"))) { const m = l.match(/^(\w+)=\"?([^\"]*)\"?$/); if (m) o[m[1]] = m[2]; }
        return o;
    }
    readonly property string vendor: Sys.read("/sys/class/dmi/id/sys_vendor").trim()
    // Lenovo keeps the marketing name in product_version, the type number in product_name
    readonly property string model: {
        const n = Sys.read("/sys/class/dmi/id/product_name").trim(), v = Sys.read("/sys/class/dmi/id/product_version").trim();
        const name = /lenovo/i.test(vendor) && v.length && !/^none$/i.test(v) ? v : n;
        return (/lenovo/i.test(name) ? "" : vendor.split(" ")[0] + " ") + name;
    }
    readonly property string cpu: {
        const t = Sys.read("/proc/cpuinfo");
        const name = ((t.match(/model name\s*:\s*(.*)/) || [])[1] || "").replace(/\(R\)|\(TM\)|CPU|with Radeon.*$|\d+-Core Processor/g, "").replace(/\s+/g, " ").trim();
        const threads = (t.match(/^processor\s*:/gm) || []).length;
        const cores = parseInt((t.match(/cpu cores\s*:\s*(\d+)/) || [])[1] || "0");
        return name + (cores ? " · " + cores + " cores, " + threads + " threads" : "");
    }
    readonly property real memory: parseInt((Sys.read("/proc/meminfo").match(/MemTotal:\s*(\d+)/) || [0, 0])[1]) * 1024
    property string gpu: ""
    property string hypr: ""
    property string shadeRev: ""
    readonly property var disk: Sys.storage("/")
    property real up: Sys.uptime()

    function info() {
        return [
            "host: " + host, "model: " + model, "system: " + (os.PRETTY_NAME || "Linux"), "kernel: " + Sys.kernel(),
            "hyprland: " + hypr, "shell: shade " + shadeRev, "cpu: " + cpu, "gpu: " + gpu,
            "memory: " + Cfg.bytes(memory), "disk: " + Cfg.bytes(disk.total) + " (" + disk.fs + ")"
        ].join("\n");
    }
    Component.onCompleted: {
        Sys.run(["lspci", "-mm"], function (code, out) {
            const g = Cfg.lines(out).filter(l => /VGA|3D|Display/.test(l)).map(l => {
                const f = l.match(/"([^"]*)"/g).map(s => s.slice(1, -1));
                return (f[1].replace(/Advanced Micro Devices, Inc\. \[AMD\/ATI\]/, "AMD").replace(/Corporation/, "").trim() + " " + (f[2].match(/\[(.*)\]/) || [0, f[2]])[1]).trim();
            });
            page.gpu = g.join(" + ");
        });
        Hypr.json("version", v => { if (v) page.hypr = (v.tag || v.version || "").replace(/^v/, "") + (v.commit ? " (" + v.commit.slice(0, 7) + ")" : "") });
        Sys.run(["git", "-C", Sys.shadeDir, "log", "-1", "--format=%h · %cs"], (c, o) => page.shadeRev = c === 0 ? o.trim() : "not a git checkout");
    }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: page.up = Sys.uptime() }

    Sampler { id: smp }
    Band {
        Card { span: 2; title: "Processor"; height: Theme.px(190)
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: smp.cpu; color: Theme.tertiary; center: Math.round(smp.cpu * 100) + "%"; centerSub: smp.threads.length + " threads" } }
        Card { span: 2; title: "Memory"; height: Theme.px(190)
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: smp.mem; color: Theme.primary; center: Math.round(smp.mem * 100) + "%"; centerSub: Cfg.bytes(smp.memUsed) } }
        Card { span: 4; title: "Temperature"; sub: "the last minute"; note: isNaN(smp.temp) ? "" : Math.round(smp.temp) + "° now"; noteColor: Theme.yellow; height: Theme.px(190)
            Spark { values: smp.tempHist; color: Theme.yellow; labels: ["60 s", "30 s", "now"]; empty: "no thermal sensor found" } }
        Card { span: 4; title: "Each thread"; sub: "load right now"; height: Theme.px(190)
            BarChart { items: smp.threads.map((t, i) => ({ label: String(i), value: t * 100, hi: t > 0.5, text: Math.round(t * 100) + "%" })); color: Theme.tertiary; peak: 100 } }
    }

    Well {
        Row {
            width: parent.width
            spacing: Theme.px(18)
            Tile { icon: "laptop"; size: Theme.px(64); tint: Theme.primary }
            Column {
                width: parent.width - Theme.px(64) - Theme.px(18) * 2 - acts.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Row {
                    spacing: Theme.s2
                    visible: !page.renaming
                    Txt { text: page.host; color: Theme.textPrimary; font.pixelSize: Theme.fsDisplay; font.weight: Theme.wHeavy }
                    Button { anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "pencil-simple"; tip: "rename this computer"; onClicked: { page.renaming = true; nameField.text = page.host; nameField.input.forceActiveFocus() } }
                }
                Row {
                    visible: page.renaming
                    spacing: Theme.s2
                    Field {
                        id: nameField
                        width: Theme.px(260); icon: "pencil-simple"; placeholder: "a name: letters, digits, dashes"
                        onEscaped: page.renaming = false
                        onAccepted: save.clicked()
                    }
                    Button {
                        id: save; kind: "primary"; text: "rename"
                        onClicked: {
                            const n = nameField.text.trim().toLowerCase().replace(/[^a-z0-9-]/g, "-");
                            if (!n.length) return;
                            Ui.run(["hostnamectl", "hostname", n], () => { page.host = n; page.renaming = false; Ui.toast("this computer is " + n + " now") }, "rename");
                        }
                    }
                }
                Txt { text: (page.model.trim().length ? page.model.trim() + " · " : "") + "up " + Cfg.duration(page.up); color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody }
            }
            Row {
                id: acts
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Button { kind: "outline"; icon: "copy"; text: "copy"; onClicked: { Sys.copy(page.info()); Ui.toast("system info copied") } }
            }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "desktop"; text: "system"
            Grid {
                width: parent.width
                columns: 2
                spacing: Theme.s2
                Kv { width: (parent.width - Theme.s2) / 2; key: "system"; value: page.os.PRETTY_NAME || "Linux" }
                Kv { width: (parent.width - Theme.s2) / 2; key: "kernel"; value: Sys.kernel() }
                Kv { width: (parent.width - Theme.s2) / 2; key: "compositor"; value: page.hypr.length ? "Hyprland " + page.hypr : "Hyprland" }
                Kv { width: (parent.width - Theme.s2) / 2; key: "shell"; value: "shade · " + page.shadeRev }
                Kv { width: (parent.width - Theme.s2) / 2; key: "toolkit"; value: "Qt " + Sys.qtVersion }
                Kv { width: (parent.width - Theme.s2) / 2; key: "session"; value: "Wayland" }
            }
            SRow { icon: "folder-simple"; text: "The shell's files"; sub: Sys.shadeDir.replace(Sys.home, "~"); clickable: true; onClicked: Sys.detach(["shade-files", Sys.shadeDir]) }
            SRow { icon: "file-text"; text: "Hyprland config"; sub: "~/.config/hypr/hyprland.conf"; clickable: true; onClicked: Sys.detach(["shade-edit", Sys.home + "/.config/hypr/hyprland.conf"]) }
            SRow { icon: "file-text"; text: "What this app wrote"; sub: "~/.config/hypr/shade-settings.conf, ~/.config/shade/settings.json"; clickable: true
                onClicked: Sys.detach(["shade-files", Sys.home + "/.config/shade"]) }
        }
        Group {
            width: page.half
            icon: "cpu"; text: "hardware"
            Grid {
                width: parent.width
                columns: 1
                spacing: Theme.s2
                Kv { width: parent.width; key: "processor"; value: page.cpu }
                Kv { width: parent.width; key: "graphics"; value: page.gpu || "…" }
            }
            Grid {
                width: parent.width
                columns: 2
                spacing: Theme.s2
                Kv { width: (parent.width - Theme.s2) / 2; key: "memory"; value: Cfg.bytes(page.memory) }
                Kv { width: (parent.width - Theme.s2) / 2; key: "disk"; value: Cfg.bytes(page.disk.total) + " · " + page.disk.fs }
                Kv { width: (parent.width - Theme.s2) / 2; key: "firmware"; value: Sys.read("/sys/class/dmi/id/bios_version").trim() || "–" }
                Kv { width: (parent.width - Theme.s2) / 2; key: "boot"; value: Sys.exists("/sys/firmware/efi") ? "UEFI" : "BIOS" }
            }
        }
    }
}
