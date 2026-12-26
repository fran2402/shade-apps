import QtQuick
import Shade

// One picture of a video as a file: `file`, once ffmpeg has made it. Asked for while another is made,
// only the last wish counts.
Item {
    id: f
    required property var app
    property var src: null
    property real at: 0
    property int size: 240
    property string file
    property bool working: false
    property string want
    visible: false
    readonly property string key: src && src.path && src.w > 0 && !Os.isDir(src.path) && !/\.iso$/i.test(src.path) ? Qt.md5(src.path + "|" + size + "|" + at.toFixed(2)) : ""
    onKeyChanged: later.restart()
    Component.onCompleted: go()
    Timer { id: later; interval: 60; onTriggered: f.go() }
    function go() {
        if (!key.length) { file = ""; return }
        if (working) return;
        const k = key, p = app.cache + "/frames/" + k + ".jpg";
        if (Os.exists(p)) { file = "file://" + p; return }
        Os.mkpath(app.cache + "/frames");
        working = true;
        Os.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-ss", String(at.toFixed(3)), "-i", src.path, "-frames:v", "1", "-vf", "scale=" + size + ":-2", "-q:v", "3", p], (code) => { if (!f) return; f.working = false; if (code === 0 && Os.exists(p) && f.key === k) f.file = "file://" + p; else if (f.key !== k) f.go() }, "", 20000);
    }
}
