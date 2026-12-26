import QtQuick

// A small picture the engine draws when it has time and again when it would look different: "mask:<id>",
// white where that mask works, or "photo", as it is now with nothing laid over it.
Image {
    id: g
    required property var develop
    required property string what
    property bool wanted: visible
    property string asked: ""
    property int stamp: 0
    function want() {
        const now = wanted ? what : "";
        if (now === asked) return;
        if (asked.length) develop.wantTrack(asked, false);
        asked = now;
        if (now.length) develop.wantTrack(now, true);
    }
    onWantedChanged: if (develop) want()
    onWhatChanged: if (develop) { stamp = develop.glimpseOf("track:" + what); want() }
    Component.onCompleted: { stamp = develop.glimpseOf("track:" + what); want() }
    Component.onDestruction: if (asked.length) develop.wantTrack(asked, false)
    Connections { target: g.develop; function onGlimpsed(id, stamp) { if (id === "track:" + g.what) g.stamp = stamp } }
    source: stamp > 0 ? "image://developpreset/" + encodeURIComponent("track:" + what) + "?" + stamp : ""
    cache: false
    retainWhileLoading: true
}
