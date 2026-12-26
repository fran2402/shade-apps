pragma Singleton
import QtQuick
import ShadeSettings

// Pending updates, checked once at start (the nav shows the count) and again on the Updates page.
QtObject {
    id: u
    property int count: repo.length + aur.length
    property var repo: []          // [{ name, from, to }]
    property var aur: []
    property bool checking: false
    property string checkedAt: ""
    property string error: ""
    readonly property string helper: Sys.has("paru") ? "paru" : Sys.has("yay") ? "yay" : ""
    function parse(out) {
        return out.split("\n").map(l => l.trim().split(/\s+/)).filter(p => p.length >= 4 && p[2] === "->")
                  .map(p => ({ name: p[0], from: p[1], to: p[3] }));
    }
    function check() {
        if (checking) return;
        checking = true;
        error = "";
        // checkupdates (pacman-contrib) syncs a private copy of the databases: no root needed
        Sys.run(["checkupdates", "--nocolor"], function (code, out, err) {
            // 2 = nothing to update
            if (code === 0 || code === 2) u.repo = u.parse(out);
            else u.error = code === -1 ? "checkupdates is not installed (pacman-contrib)" : (err || "check failed").trim();
            if (u.helper.length && Cfg.get("updates.aur", true)) {
                Sys.run([u.helper, "-Qua"], function (c2, o2) {
                    u.aur = u.parse(o2);
                    u.done();
                }, "", 60000);
            } else {
                u.done();
            }
        }, "", 120000);
    }
    function done() { checking = false; checkedAt = Qt.formatTime(new Date(), "HH:mm"); }
    Component.onCompleted: check()
}
