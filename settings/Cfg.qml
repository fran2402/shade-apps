pragma Singleton
import QtQuick
import ShadeSettings

// Settings the shell (and the shade apps) read: ~/.config/shade/settings.json, flat keys
// ("idle.timeout", "bar.modules", …). Writes are batched; the shell watches the file.
QtObject {
    id: cfg
    readonly property string path: Sys.home + "/.config/shade/settings.json"
    property var data: {
        const d = Sys.readJson(path);
        return d && typeof d === "object" ? d : {};
    }
    function get(key, fallback) {
        const v = data[key];
        return v === undefined || v === null ? fallback : v;
    }
    // noHistory: undo itself writes through here without recording a new step
    function set(key, value, noHistory) {
        if (!noHistory) Ui.remember({ kind: "cfg", key: key, old: data[key] });
        const d = Object.assign({}, data);
        if (value === undefined) delete d[key]; else d[key] = value;
        data = d;
        saver.restart();
    }
    // the shell watches the file: make sure there is one to watch
    Component.onCompleted: if (!Sys.exists(path)) Sys.writeJson(path, {})
    property Timer saver: Timer { interval: 250; onTriggered: Sys.writeJson(cfg.path, cfg.data) }

    // The wall's config (~/.config/quickshell/wall/config.json): the picture. (Its writes also
    // rebuild the boot splash, as root, so settings stay out of it: glass.* and colors.* live here,
    // in settings.json, where the shell, the frame and the bars read them.)
    readonly property string wallConf: Sys.home + "/.config/quickshell/wall/config.json"
    function setWall(changes, noHistory) {
        const before = Sys.readJson(wallConf) || {};
        if (!noHistory) Ui.remember({ kind: "wall", key: "wallpaper", old: before });
        const w = noHistory ? Object.assign({}, changes) : Object.assign({}, before, changes);
        if (!Sys.writeJson(wallConf, w)) Ui.toast("Could not write " + wallConf, true);
        return w;
    }

    // ── small helpers shared by the pages
    function bytes(b) {
        if (b === undefined || b === null || isNaN(b)) return "–";
        const u = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (b >= 1000 && i < u.length - 1) { b /= 1000; i++; }
        return (i === 0 ? Math.round(b) : b >= 100 ? Math.round(b) : b.toFixed(1)) + " " + u[i];
    }
    function duration(s) {
        s = Math.round(s);
        const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
        return d > 0 ? d + " d " + h + " h" : h > 0 ? h + " h " + m + " min" : m + " min";
    }
    function lines(text) { return (text || "").split("\n").filter(l => l.length > 0); }
    // nmcli -t splits on ':' and escapes it as '\:'
    function nm(line) {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length) { cur += line[++i]; continue; }
            if (c === ":") { out.push(cur); cur = ""; continue; }
            cur += c;
        }
        out.push(cur);
        return out;
    }
}
