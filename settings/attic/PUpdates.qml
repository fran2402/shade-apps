import QtQuick
import Shade
import ShadeSettings

// What's waiting (checkupdates + the AUR helper), updating in a terminal (pacman wants a
// password and sometimes a question answered), what changed lately (pacman.log), and when the
// shell should look.
Page {
    id: page
    icon: "arrows-clockwise"
    title: "Updates"
    sub: Updates.checking ? "checking…" : Updates.error.length ? Updates.error : Updates.count ? Updates.count + " updates waiting" : "everything is up to date"

    property var history: []        // [{ day, items: [{ name, from, to, what }] }]
    property string lastUpgrade: ""
    property bool showAll: false
    readonly property var important: ["linux", "linux-lts", "linux-zen", "linux-firmware", "systemd", "mesa", "nvidia", "hyprland", "qt6-base", "glibc", "pipewire", "quickshell"]
    readonly property var all: Updates.repo.map(p => Object.assign({ from_: "repo" }, p)).concat(Updates.aur.map(p => Object.assign({ from_: "aur" }, p)))

    function loadHistory() {
        const text = Sys.read("/var/log/pacman.log", 2 << 20);
        const lines = text.split("\n");
        const days = [];
        let lastFull = "";
        for (let i = lines.length - 1; i >= 0 && days.length < 6; i--) {
            const l = lines[i];
            const m = l.match(/^\[(\d{4}-\d\d-\d\d)T(\d\d:\d\d)[^\]]*\] \[ALPM\] (upgraded|installed|removed) (\S+) \((.*)\)$/);
            if (!lastFull.length && /starting full system upgrade/.test(l)) lastFull = (l.match(/^\[(\d{4}-\d\d-\d\d)T(\d\d:\d\d)/) || []).slice(1).join(" ");
            if (!m) continue;
            let day = days.find(d => d.day === m[1]);
            if (!day) { if (days.length >= 5) break; day = { day: m[1], items: [] }; days.push(day); }
            const v = m[5].split(" -> ");
            day.items.push({ name: m[4], what: m[3], from: v.length > 1 ? v[0] : "", to: v.length > 1 ? v[1] : v[0], time: m[2] });
        }
        history = days;
        lastUpgrade = lastFull;
    }
    function upgrade() {
        const cmd = Updates.helper.length ? [Updates.helper, "-Syu"] : ["sudo", "pacman", "-Syu"];
        Sys.openTerminal(cmd, "updates");
        Ui.toast("updating in a terminal; check again when it's done");
    }
    function dayName(d) {
        const t = new Date(), y = new Date(t.getTime() - 86400000);
        if (d === Qt.formatDate(t, "yyyy-MM-dd")) return "today";
        if (d === Qt.formatDate(y, "yyyy-MM-dd")) return "yesterday";
        return Qt.formatDate(new Date(d + "T12:00:00"), "ddd d MMM").toLowerCase();
    }
    Component.onCompleted: loadHistory()

    // upgrades per week, from pacman's log (the last ten weeks)
    readonly property var weekly: {
        const text = Sys.read("/var/log/pacman.log", 4 << 20), now = Date.now(), weeks = new Array(10).fill(0);
        for (const l of text.split("\n")) {
            const m = /^\[(\d{4}-\d\d-\d\d)T[^\]]*\] \[ALPM\] upgraded /.exec(l);
            if (!m) continue;
            const w = Math.floor((now - new Date(m[1]).getTime()) / (7 * 86400000));
            if (w >= 0 && w < 10) weeks[9 - w]++;
        }
        return weeks;
    }
    Band {
        Card { span: 6; title: "Upgraded per week"; sub: "packages, last 10 weeks"; note: page.weekly.reduce((a, b) => a + b, 0) + " in all"; height: Theme.px(190)
            BarChart { readonly property real mx: Math.max.apply(null, page.weekly)
                items: page.weekly.map((n, i) => ({ label: i === 9 ? "now" : "−" + (9 - i) + "w", value: n, hi: n > 0 && n === parent.mx, text: String(n) })); color: Theme.tertiary } }
        StatCard { span: 2; height: Theme.px(190); title: "Waiting"; icon: "arrows-clockwise"; value: String(Updates.count); unit: "updates"; line: Updates.count ? "ready to install" : "all up to date" }
        StatCard { span: 4; height: Theme.px(190); title: "Last full upgrade"; icon: "clock"; value: page.lastUpgrade.length ? page.lastUpgrade.split(" ")[0] : "–"; line: page.lastUpgrade.length ? "at " + page.lastUpgrade.split(" ")[1] : "not in the log" }
    }

    Well {
        Row {
            width: parent.width
            spacing: Theme.s3
            Tile { icon: Updates.count ? "arrow-circle-up" : "check-circle"; size: Theme.px(52); tint: Updates.count ? Theme.primary : Theme.green }
            Column {
                width: parent.width - Theme.px(52) - Theme.s3 * 2 - acts.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Txt { text: Updates.checking ? "checking…" : Updates.count ? Updates.count + (Updates.count === 1 ? " update" : " updates") : "up to date"
                    color: Theme.textPrimary; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
                Txt { width: parent.width; elide: Text.ElideRight
                    text: Updates.error.length ? Updates.error
                        : Updates.repo.length + " from Arch · " + Updates.aur.length + (Updates.helper.length ? " from the AUR (" + Updates.helper + ")" : " AUR (no helper)")
                          + (Updates.checkedAt.length ? " · checked " + Updates.checkedAt : "") + (page.lastUpgrade.length ? " · last upgrade " + page.lastUpgrade : "")
                    color: Updates.error.length ? Theme.yellow : Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
            }
            Row {
                id: acts
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Button { kind: "outline"; icon: "arrows-clockwise"; text: "check"; enabled: !Updates.checking; onClicked: { Updates.check(); page.loadHistory() } }
                Button { kind: "primary"; icon: "download-simple"; text: "update all"; enabled: Updates.count > 0; onClicked: page.upgrade() }
            }
        }
        Flow {
            visible: page.all.some(p => page.important.indexOf(p.name) >= 0)
            width: parent.width
            spacing: Theme.s2
            Note { icon: "warning"; tint: Theme.yellow; text: "Includes " + page.all.filter(p => page.important.indexOf(p.name) >= 0).map(p => p.name).join(", ") + ": restart after updating." }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "package"; text: "waiting"; context: page.all.length + " packages"
            Repeater {
                model: page.showAll ? page.all : page.all.slice(0, 12)
                delegate: SRow {
                    required property var modelData
                    icon: modelData.from_ === "aur" ? "git-branch" : page.important.indexOf(modelData.name) >= 0 ? "star" : "package"
                    iconColor: page.important.indexOf(modelData.name) >= 0 ? Theme.yellow : Theme.textMuted
                    text: modelData.name
                    sub: modelData.from + "  →  " + modelData.to
                    Txt { anchors.verticalCenter: parent.verticalCenter; text: modelData.from_ === "aur" ? "AUR" : ""; color: Theme.textFaint; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
                }
            }
            Button { visible: page.all.length > 12; kind: "plain"; icon: page.showAll ? "caret-up" : "caret-down"
                text: page.showAll ? "fewer" : "all " + page.all.length; onClicked: page.showAll = !page.showAll }
            Note { visible: !page.all.length && !Updates.checking; text: "Nothing waiting." }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "clock-counter-clockwise"; text: "recently"; context: "pacman.log"
                Repeater {
                    model: page.history
                    delegate: Column {
                        required property var modelData
                        width: parent.width
                        spacing: Theme.px(6)
                        Txt { text: page.dayName(modelData.day) + " · " + modelData.items.length + " changes"; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption; font.letterSpacing: 0.5 }
                        Flow {
                            width: parent.width
                            spacing: Theme.px(6)
                            Repeater {
                                model: modelData.items.slice(0, 18)
                                delegate: Chip {
                                    required property var modelData
                                    interactive: false
                                    on: modelData.what !== "removed"
                                    icon: modelData.what === "installed" ? "plus" : modelData.what === "removed" ? "minus" : "arrow-up"
                                    text: modelData.name
                                }
                            }
                            Txt { visible: modelData.items.length > 18; text: "+" + (modelData.items.length - 18); color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                        }
                    }
                }
            }
            Group {
                width: parent.width
                icon: "gear-six"; text: "options"
                SRow {
                    icon: "timer"; text: "Look for updates"; sub: "the bar shows the count"
                    Seg {
                        model: [{ text: "hourly" }, { text: "daily" }, { text: "never" }]
                        currentIndex: [3600, 86400, 0].indexOf(Cfg.get("updates.every", 86400))
                        onActivated: (i) => Cfg.set("updates.every", [3600, 86400, 0][i])
                    }
                }
                SRow { icon: "bell"; text: "Notify when there are updates"
                    Toggle { on: Cfg.get("updates.notify", true); onToggled: (v) => Cfg.set("updates.notify", v) } }
                SRow { icon: "git-branch"; text: "Include the AUR"; sub: Updates.helper.length ? Updates.helper : "needs paru or yay"
                    Toggle { enabled: Updates.helper.length > 0; on: Cfg.get("updates.aur", true); onToggled: (v) => Cfg.set("updates.aur", v) } }
                SRow { icon: "newspaper"; text: "Arch news"; sub: "read before big updates"; clickable: true
                    onClicked: Sys.openUrl("https://archlinux.org/news/") }
            }
        }
    }
}
