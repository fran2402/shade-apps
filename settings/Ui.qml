pragma Singleton
import QtQuick
import ShadeSettings

// Reaches the window from any page: toast(), and runs a command reporting its failure.
QtObject {
    property var win: null
    function toast(msg, warn) { if (win) win.toast(msg, warn) }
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
            const why = code === -1 ? (cmd[0] + " isn't installed") : (err || out || "failed").trim().split("\n").pop();
            toast((failMsg ? failMsg + ": " : "") + why, true);
        });
    }
}
