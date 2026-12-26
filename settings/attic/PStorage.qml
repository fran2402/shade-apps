import QtQuick
import Shade
import ShadeSettings

// Disks (mounted volumes, eject what's removable), what fills the home folder (du in the
// background, a bar of the biggest folders), and things safe to clear.
Page {
    id: page
    icon: "hard-drives"
    title: "Storage"
    sub: root ? Cfg.bytes(root.free) + " free of " + Cfg.bytes(root.total) : ""

    property var drives: Sys.drives()
    readonly property var root: drives.find(d => d.root === "/") || drives[0] || null
    readonly property var home: drives.find(d => d.root === "/home") || root
    property var folders: []        // [{ name, path, size }] biggest first
    property bool measuring: false
    property var sizes: ({})        // cleanable: key → bytes (-1 unknown)
    property var orphans: []

    readonly property var tints: [Theme.primary, Theme.secondary, Theme.tertiary, Theme.orange, Theme.green, Theme.yellow]

    // what fills a folder: its subfolders (du, one level), and the files lying in it directly
    property string folder: Sys.home      // the one being looked into
    property real rootSize: 0
    function measure(path) {
        if (path) folder = path;
        measuring = true;
        folders = [];
        const at = folder;
        Sys.run(["du", "-bx", "--max-depth=1", at], function (code, out) {
            if (at !== page.folder) return;       // went elsewhere meanwhile
            const list = [];
            let total = 0;
            for (const l of Cfg.lines(out)) {
                const t = l.indexOf("\t");
                if (t < 0) continue;
                const size = parseFloat(l.slice(0, t)), path = l.slice(t + 1);
                if (path === at) { total = size; continue; }
                list.push({ name: path.slice(at.length + 1), path: path, size: size, dir: true });
            }
            const loose = total - list.reduce((a, f) => a + f.size, 0);
            if (loose > 4096) list.push({ name: "files here", path: at, size: loose, dir: false });
            list.sort((a, b) => b.size - a.size);
            page.rootSize = total;
            page.folders = list;
            page.measuring = false;
        }, "", 300000);
    }
    function sizeOf(key, path) {
        Sys.run(["du", "-sb", path], function (code, out) {
            const s = Object.assign({}, page.sizes);
            s[key] = out.length ? parseFloat(out.split("\t")[0]) : 0;
            page.sizes = s;
        }, "", 120000);
    }
    function loadClean() {
        sizeOf("pacman", "/var/cache/pacman/pkg");
        sizeOf("trash", Sys.home + "/.local/share/Trash");
        sizeOf("thumbs", Sys.home + "/.cache/thumbnails");
        sizeOf("cache", Sys.home + "/.cache");
        Sys.run(["pacman", "-Qdtq"], (c, o) => page.orphans = Cfg.lines(o));
        for (const h of ["paru", "yay"]) if (Sys.exists(Sys.home + "/.cache/" + h)) sizeOf("aur", Sys.home + "/.cache/" + h);
    }
    function refresh() { drives = Sys.drives(); loadClean(); }
    Component.onCompleted: { measure(); loadClean(); }

    // ── the home folder, as one bar
    Band {
        Card { span: 3; title: "This disk"; sub: page.root ? page.root.device || "/" : ""; height: Theme.px(190)
            readonly property var st: Sys.storage("/")
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: parent.parent.st.total ? 1 - parent.parent.st.free / parent.parent.st.total : 0
                color: parent.parent.st.total && parent.parent.st.free / parent.parent.st.total < 0.1 ? Theme.red : Theme.primary
                center: Cfg.bytes(parent.parent.st.free); centerSub: "free of " + Cfg.bytes(parent.parent.st.total) } }
        Card { span: 6; title: "What fills " + (page.folder === Sys.home ? "your home" : page.folder.split("/").pop()); sub: page.measuring ? "measuring…" : "the biggest folders"; height: Theme.px(190)
            BarChart { items: page.folders.slice(0, 9).map((f, i) => ({ label: f.name, value: f.size, hi: i < 2, text: Cfg.bytes(f.size) })); color: Theme.tertiary } }
        StatCard { span: 3; height: Theme.px(190); title: "Home"; icon: "folder-simple"
            readonly property var st: Sys.storage(Sys.home)
            value: Cfg.bytes(st.total - st.free); unit: "used"; line: (page.folders.length ? page.folders.length + " folders · biggest " + page.folders[0].name : "on " + (st.device || "")) }
    }

    Well {
        Row {
            width: parent.width
            Txt { text: page.home ? Cfg.bytes(page.home.total - page.home.free) : ""; color: Theme.textPrimary; font.pixelSize: Theme.fsDisplay; font.weight: Theme.wHeavy }
            Txt { anchors.baseline: parent.children[0].baseline; leftPadding: Theme.s2
                text: page.home ? "used of " + Cfg.bytes(page.home.total) + (page.home.root === "/" ? " on the system disk" : " in /home") : ""; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody }
        }
        Rectangle {
            id: bar
            width: parent.width
            height: Theme.px(18)
            radius: Theme.px(3)
            color: Qt.rgba(0, 0, 0, 0.25)
            clip: true
            readonly property real used: page.home ? page.home.total - page.home.free : 1
            // the home folder against the disk; a folder inside it against itself
            readonly property real whole: page.folder === Sys.home && page.home ? page.home.total : page.rootSize
            Row {
                anchors.fill: parent
                Repeater {
                    model: page.folders.slice(0, 6)
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: bar.width * modelData.size / Math.max(1, bar.whole)
                        height: bar.height
                        color: page.tints[index]
                    }
                }
                Rectangle {   // the rest of what's used
                    width: Math.max(0, bar.width * ((page.folder === Sys.home ? bar.used : page.rootSize) - page.folders.slice(0, 6).reduce((a, f) => a + f.size, 0)) / Math.max(1, bar.whole))
                    height: bar.height
                    color: Theme.textFaint
                    opacity: 0.5
                }
            }
        }
        Flow {
            width: parent.width
            spacing: Theme.s3
            Repeater {
                model: page.folders.slice(0, 6)
                delegate: Row {
                    required property var modelData
                    required property int index
                    spacing: Theme.px(6)
                    Rectangle { width: Theme.px(9); height: width; radius: Theme.px(2); color: page.tints[index]; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: modelData.name + "  " + Cfg.bytes(modelData.size); color: Theme.textMuted; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                }
            }
            Txt { visible: page.measuring; text: "measuring your folders…"; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "folder-simple"; text: "what fills it"; context: page.folder.replace(Sys.home, "~") + (page.rootSize ? " · " + Cfg.bytes(page.rootSize) : "")
            head: Row {
                spacing: Theme.s1
                Button { compact: true; icon: "arrow-up"; tip: "the folder above"; visible: page.folder !== Sys.home; onClicked: page.measure(page.folder.slice(0, page.folder.lastIndexOf("/"))) }
                Button { compact: true; icon: "folder-open"; tip: "open in Files"; onClicked: Sys.detach(["shade-files", page.folder]) }
                Button { compact: true; icon: "arrows-clockwise"; tip: "measure again"; enabled: !page.measuring; onClicked: page.measure() }
            }
            Txt { visible: page.measuring; text: "measuring " + page.folder.replace(Sys.home, "~") + "…"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Repeater {
                model: page.folders.slice(0, 12)
                delegate: SRow {
                    required property var modelData
                    required property int index
                    icon: !modelData.dir ? "file" : /^\./.test(modelData.name) ? "folder-dashed" : "folder-simple"
                    iconColor: index < 6 ? page.tints[index] : Theme.textMuted
                    text: modelData.name
                    sub: page.rootSize ? Math.round(modelData.size / page.rootSize * 100) + " %" + (modelData.dir ? " · click to look inside" : "") : ""
                    clickable: modelData.dir
                    onClicked: page.measure(modelData.path)
                    Meter { width: Theme.px(110); anchors.verticalCenter: parent.verticalCenter; frac: page.folders.length ? modelData.size / page.folders[0].size : 0; fill: index < 6 ? page.tints[index] : Theme.textFaint }
                    Txt { width: Theme.px(70); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                        text: Cfg.bytes(modelData.size); font.weight: Theme.wStrong }
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "broom"; text: "clean up"
                SRow {
                    icon: "trash"; text: "Trash"; sub: page.sizes.trash !== undefined ? Cfg.bytes(page.sizes.trash) : "…"
                    Button { compact: true; kind: "outline"; text: "empty"; enabled: page.sizes.trash > 4096
                        onClicked: {
                            if (Sys.has("gio")) Ui.run(["gio", "trash", "--empty"], () => { Ui.toast("trash emptied"); page.loadClean() });
                            else { Sys.removeTree(Sys.home + "/.local/share/Trash/files"); Sys.removeTree(Sys.home + "/.local/share/Trash/info"); page.loadClean(); }
                        } }
                }
                SRow {
                    icon: "image"; text: "Thumbnails"; sub: (page.sizes.thumbs !== undefined ? Cfg.bytes(page.sizes.thumbs) : "…") + " · made again when needed"
                    Button { compact: true; kind: "outline"; text: "clear"; enabled: page.sizes.thumbs > 4096
                        onClicked: { Sys.removeTree(Sys.home + "/.cache/thumbnails"); Ui.toast("thumbnails cleared"); page.loadClean() } }
                }
                SRow {
                    icon: "package"; text: "Package cache"; sub: (page.sizes.pacman !== undefined ? Cfg.bytes(page.sizes.pacman) : "…") + (Sys.has("paccache") ? " · keeps the newest version" : " · keeps installed versions")
                    Button { compact: true; kind: "outline"; text: "clear"; enabled: page.sizes.pacman > 4096
                        onClicked: { Ui.toast("asking for permission…");
                            Ui.run(Sys.has("paccache") ? ["pkexec", "paccache", "-rk1"] : ["pkexec", "pacman", "-Sc", "--noconfirm"], () => { Ui.toast("package cache cleared"); page.loadClean() }, "package cache") } }
                }
                SRow {
                    visible: page.sizes.aur !== undefined
                    icon: "git-branch"; text: "AUR build files"; sub: Cfg.bytes(page.sizes.aur || 0) + " in ~/.cache/" + (Sys.exists(Sys.home + "/.cache/paru") ? "paru" : "yay")
                    Button { compact: true; kind: "outline"; text: "clear"
                        onClicked: { Sys.removeTree(Sys.home + "/.cache/" + (Sys.exists(Sys.home + "/.cache/paru") ? "paru" : "yay") + "/clone"); page.loadClean() } }
                }
                SRow {
                    icon: "link-break"; text: "Unused packages"; sub: page.orphans.length ? page.orphans.length + ": " + page.orphans.slice(0, 4).join(", ") + (page.orphans.length > 4 ? "…" : "") : "none"
                    Button { compact: true; kind: "outline"; text: "remove"; enabled: page.orphans.length > 0
                        onClicked: Sys.openTerminal(["sudo", "pacman", "-Rns"].concat(page.orphans), "unused packages") }
                }
                Note { text: "~/.cache holds " + (page.sizes.cache !== undefined ? Cfg.bytes(page.sizes.cache) : "…") + " in all; apps rebuild what they need." }
            }
            Group {
                width: parent.width
                icon: "hard-drives"; text: "drives"; context: page.drives.length + " mounted"
                head: Button { compact: true; icon: "arrows-clockwise"; tip: "look again"; onClicked: page.refresh() }
                Repeater {
                    model: page.drives
                    delegate: SRow {
                        required property var modelData
                        tile: true
                        icon: modelData.removable ? "usb" : /^fuse/.test(modelData.fs) ? "cloud" : "hard-drive"
                        tint: modelData.removable ? Theme.secondary : Theme.primary
                        text: modelData.root === "/" ? "System" : modelData.name || modelData.root
                        sub: modelData.root + " · " + modelData.fs + " · " + Cfg.bytes(modelData.free) + " free of " + Cfg.bytes(modelData.total)
                        clickable: true
                        onClicked: Sys.detach(["shade-files", modelData.root])
                        Meter { width: Theme.px(90); anchors.verticalCenter: parent.verticalCenter
                            frac: modelData.total ? 1 - modelData.free / modelData.total : 0
                            fill: modelData.free / modelData.total < 0.1 ? Theme.red : Theme.tertiary }
                        Button { visible: modelData.removable; compact: true; icon: "eject"; tip: "eject"
                            onClicked: Ui.run(["udisksctl", "unmount", "-b", modelData.device], () => {
                                Sys.run(["udisksctl", "power-off", "-b", modelData.device.replace(/p?\d+$/, "")]);
                                Ui.toast("safe to unplug"); page.refresh();
                            }, "eject") }
                    }
                }
            }
        }
    }
}
