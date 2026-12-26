import QtQuick
import Shade
import ShadeSettings

// Default apps (xdg-mime, per kind of file), what starts with the session (XDG autostart),
// and what's installed (pacman, AUR, Flatpak).
Page {
    id: page
    icon: "app-window"
    title: "Apps & defaults"
    sub: (counts.all > 0 ? counts.all + " packages · " : "") + autostart.filter(a => a.on).length + " start with the session"

    // [label, icon, the mime types it sets, the one to read]
    readonly property var kinds: [
        ["Web browser", "globe", ["x-scheme-handler/http", "x-scheme-handler/https", "text/html"]],
        ["Mail", "envelope-simple", ["x-scheme-handler/mailto", "message/rfc822"]],
        ["Calendar", "calendar-blank", ["text/calendar", "x-scheme-handler/webcal"]],
        ["Files", "folder-simple", ["inode/directory"]],
        ["Text", "file-text", ["text/plain", "text/markdown"]],
        ["PDF", "file-pdf", ["application/pdf"]],
        ["Pictures", "image", ["image/png", "image/jpeg", "image/webp", "image/gif", "image/avif"]],
        ["Video", "film-strip", ["video/mp4", "video/x-matroska", "video/webm"]],
        ["Music", "music-notes", ["audio/mpeg", "audio/flac", "audio/ogg"]]
    ]
    property var defaults: ({})     // label → desktop id
    property var candidates: ({})   // label → [{ id, name }]
    property var autostart: []
    property var counts: ({})

    function loadDefaults() {
        for (const k of kinds) {
            const label = k[0], mime = k[2][0];
            Sys.run(["xdg-mime", "query", "default", mime], function (code, out) {
                const d = Object.assign({}, page.defaults);
                d[label] = out.trim();
                page.defaults = d;
            });
            const c = Object.assign({}, candidates);
            c[label] = Sys.apps(mime).filter(a => !a.noDisplay || a.id.indexOf("shade") === 0).map(a => ({ id: a.id, name: a.name }));
            candidates = c;
        }
    }
    function nameOf(label, id) {
        const a = (candidates[label] || []).find(x => x.id === id);
        return a ? a.name : id.replace(/\.desktop$/, "");
    }
    function setDefault(kind, id) {
        let left = kind[2].length;
        for (const m of kind[2]) Sys.run(["xdg-mime", "default", id, m], () => { if (--left === 0) loadDefaults() });
        Ui.toast(nameOf(kind[0], id) + " opens " + kind[0].toLowerCase());
    }
    function letters(name) { return (name || "?").replace(/[^A-Za-z0-9 ]/g, "").split(" ").filter(w => w.length).slice(0, 2).map(w => w[0].toUpperCase()).join("") }
    function tintFor(name) {
        const t = [Theme.primary, Theme.secondary, Theme.tertiary, Theme.orange, Theme.green, Theme.yellow];
        let h = 0;
        for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) >>> 0;
        return t[h % t.length];
    }
    function count(key, cmd) {
        Sys.run(cmd, function (code, out) {
            const c = Object.assign({}, page.counts);
            c[key] = code === 0 ? Cfg.lines(out).length : (code === 1 ? 0 : -1);
            page.counts = c;
        });
    }
    Component.onCompleted: {
        loadDefaults();
        autostart = Sys.autostart();
        count("all", ["pacman", "-Qq"]);
        count("explicit", ["pacman", "-Qqe"]);
        count("aur", ["pacman", "-Qqm"]);
        count("flatpak", ["flatpak", "list", "--app", "--columns=application"]);
    }

    Band {
        StatCard { span: 3; height: Theme.px(170); title: "Installed"; icon: "app-window"; value: String(Sys.apps().length); unit: "apps"; line: "with a launcher entry" }
        StatCard { span: 3; height: Theme.px(170); title: "At login"; icon: "rocket-launch"; value: String(page.autostart.filter(a => a.on !== false && a.enabled !== false).length); unit: "start"; line: page.autostart.length + " know how to" }
        Card { span: 6; title: "What opens what"; sub: "your default apps"; height: Theme.px(170)
            Flow { anchors.fill: parent; spacing: Theme.s2
                Repeater { model: page.kinds
                    Rectangle { required property var modelData
                        width: (parent.width - Theme.s2 * 2) / 3; height: Theme.px(36); radius: Theme.rControl; color: Theme.inner
                        Row { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2
                            Icon { name: modelData[1]; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                            Column { anchors.verticalCenter: parent.verticalCenter
                                Txt { text: modelData[0]; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
                                Txt { width: Theme.px(110); elide: Text.ElideRight; text: page.defaults[modelData[0]] ? page.nameOf(modelData[0], page.defaults[modelData[0]]) : "not set"; font.pixelSize: Theme.fsCaption; color: Theme.textPrimary } } } } } } }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "check-square"; text: "default apps"; context: "what opens each kind of file"
            Repeater {
                model: page.kinds
                delegate: SRow {
                    required property var modelData
                    icon: modelData[1]; text: modelData[0]
                    sub: modelData[2][0]
                    Drop {
                        width: Theme.px(210)
                        options: (page.candidates[modelData[0]] || []).map(a => ({ text: a.name, value: a.id }))
                        current: page.defaults[modelData[0]] ? page.nameOf(modelData[0], page.defaults[modelData[0]]) : ""
                        placeholder: "none"
                        onPicked: (i, v) => page.setDefault(modelData, v)
                    }
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "rocket-launch"; text: "start with the session"; context: page.autostart.length + " entries"
                Repeater {
                    model: page.autostart
                    delegate: SRow {
                        required property var modelData
                        required property int index
                        tile: true; letters: page.letters(modelData.name); tint: page.tintFor(modelData.name || modelData.id)
                        text: modelData.name || modelData.id
                        sub: (modelData.comment || "") + (modelData.user ? "" : (modelData.comment ? " · " : "") + "system")
                        Toggle {
                            on: modelData.on
                            onToggled: (v) => {
                                if (!Sys.setAutostart(modelData.id, v)) { Ui.toast("couldn't change " + modelData.id, true); return; }
                                page.autostart = Sys.autostart();
                            }
                        }
                    }
                }
                Note { text: "Hyprland's own exec-once lines start too; they live in hyprland.conf." }
            }
            Group {
                width: parent.width
                icon: "package"; text: "installed"
                Grid {
                    width: parent.width
                    columns: 2
                    spacing: Theme.s2
                    Kv { width: (parent.width - Theme.s2) / 2; key: "packages"; value: page.counts.all >= 0 ? String(page.counts.all || "…") : "–" }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "you installed"; value: page.counts.explicit >= 0 ? String(page.counts.explicit || "…") : "–" }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "from the AUR"; value: page.counts.aur >= 0 ? String(page.counts.aur === undefined ? "…" : page.counts.aur) : "–" }
                    Kv { width: (parent.width - Theme.s2) / 2; key: "flatpak"; value: page.counts.flatpak >= 0 ? String(page.counts.flatpak === undefined ? "…" : page.counts.flatpak) : "not installed" }
                }
                SRow { icon: "arrows-clockwise"; text: "Updates"; sub: Updates.count ? Updates.count + " waiting" : "up to date"; clickable: true
                    onClicked: Ui.win.go("updates") }
            }
        }
    }
}
