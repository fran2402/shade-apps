pragma Singleton
import QtQuick
import ShadeSettings

// Reaches the window from any page: toast(), commands that report their failure, and the undo
// history. Every change that goes through Cfg.set, hset or hlines can be taken back (Ctrl+Z); the page is then loaded again so it shows the old value.
QtObject {
    id: ui
    property var win: null
    property var openColor: null       // the color row whose editor is open (one at a time)
    function toast(msg, warn) { if (win) win.toast(msg, warn) }

    // ── undo: newest last; each entry knows how to put one value back
    property var hist: []
    readonly property int changes: hist.length
    function remember(entry) {
        const last = hist.length ? hist[hist.length - 1] : null;
        // dragging a slider writes many times: one step back should undo the whole drag
        if (last && last.kind === entry.kind && last.key === entry.key && Date.now() - last.at < 1500) {
            last.at = Date.now();
            return;
        }
        entry.at = Date.now();
        hist = hist.concat([entry]).slice(-200);
    }
    // a Hyprland option, live and saved (the old saved value is what undo restores)
    function hset(option, value) {
        remember({ kind: "hypr", key: option, old: Hypr.saved(option, undefined) });
        Hypr.set(option, value);
    }
    // a repeating Hyprland keyword (windowrule, animation, gesture, monitor…)
    function hlines(keyword, values) {
        remember({ kind: "lines", key: keyword, old: Hypr.lines(keyword) });
        Hypr.setLines(keyword, values);
    }
    // one animation leaf (e.g. "borderangle"), replaced or removed (line null), the rest kept
    function animLine(leaf, line) {
        const rest = Hypr.lines("animation").filter(a => !new RegExp("^\\s*" + leaf + "\\s*,").test(a));
        hlines("animation", line ? rest.concat([line]) : rest);
    }
    // a named curve, replaced or added, the others kept
    function curve(name, points) {
        const rest = Hypr.lines("bezier").filter(b => !new RegExp("^\\s*" + name + "\\s*,").test(b));
        hlines("bezier", rest.concat([name + ", " + points.join(", ")]));
    }
    function undo() {
        if (!hist.length) { toast("No changes to undo"); return; }
        const e = hist[hist.length - 1];
        hist = hist.slice(0, -1);
        if (e.kind === "cfg") Cfg.set(e.key, e.old, true);
        else if (e.kind === "hypr") { if (e.old === undefined || e.old === null) Hypr.unset(e.key); else Hypr.set(e.key, e.old); }
        else if (e.kind === "lines") Hypr.setLines(e.key, e.old);
        else if (e.kind === "wall") Cfg.setWall(e.old, true);
        toast("undone: " + e.key);
        if (win) win.reloadPage();
    }

    // a daily window as Settings writes it, "HH:MM-HH:MM" (older: "HH-HH") → [from, to] in minutes
    function span(text, from, to) {
        const m = /^(\d+)(?::(\d+))?-(\d+)(?::(\d+))?$/.exec(text || "");
        return m ? [+m[1] * 60 + +(m[2] || 0), +m[3] * 60 + +(m[4] || 0)] : [from, to];
    }
    function spanText(from, to) {
        const t = (n) => { const h = Math.floor(n / 60) % 24, mm = n % 60; return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm };
        return t(from) + "-" + t(to);
    }
    // run cmd; on failure show its error; cb(out) on success
    function run(cmd, cb, failMsg) {
        Sys.run(cmd, function (code, out, err) {
            if (code === 0) { if (cb) cb(out); return; }
            const why = code === -1 ? (cmd[0] + " is not installed") : (err || out || "failed").trim().split("\n").pop();
            toast((failMsg ? failMsg + ": " : "") + why, true);
        });
    }
    function plural(n, one, many) { return n + " " + (n === 1 ? one : (many || one + "s")) }
}
