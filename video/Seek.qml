import QtQuick
import Shade
import ShadeVideo

// The time line: the shared slider (bare, the standard height), filled up to where it plays, what's
// buffered a softer fill beyond, the chapters and the A–B loop points as ticks. The value box on
// the right says where it is and how long it runs; click the first to type a time (1:23, or seconds),
// the second for the time left. Hover: a frame
// from that moment with the time and the chapter's name above the pointer; click or drag to go there.
Slide {
    id: seek
    required property var player
    required property var app
    readonly property real dur: Math.max(0.001, player.duration)
    readonly property var cuts: {          // [{at, end, title}]
        const c = player.chapters || [];
        if (!c.length) return [{ at: 0, end: dur, title: "" }];
        return c.map((ch, i) => ({ at: ch.time, end: i + 1 < c.length ? c[i + 1].time : dur, title: ch.title || "" }));
    }
    property bool remaining: false
    function chapterAt(t) {
        let k = -1;
        for (let i = 0; i < cuts.length; i++) if (t >= cuts[i].at) k = i;
        return k;
    }

    bare: true
    from: 0; to: dur; step: 0; discrete: false; wheel: false
    activeFocusOnTab: false
    // where it plays, except while the pointer holds it
    Binding on value { value: seek.player.position; when: !seek.pressed }
    under: player.position + player.cached
    marks: cuts.slice(1).map(c => c.at)
        .concat([player.abA, player.abB].filter(t => t >= 0).map(t => ({ v: t, color: Theme.primary })))
    format: (v) => remaining ? "-" + app.fmt(dur - v) + " / " + app.fmt(dur) : app.fmt(v) + " / " + app.fmt(dur)
    text: "time"
    // 1:02:03, 2:03 or 123; with a minus, that long before the end
    parse: (n, t) => {
        const m = t.split("/")[0].trim().match(/^(-?)(?:(\d+):)?(?:(\d+):)?(\d+(?:[.,]\d+)?)$/);
        if (!m) return NaN;
        const v = (m[2] !== undefined && m[3] !== undefined ? m[2] * 3600 + m[3] * 60 : (m[2] || 0) * 60) + Number(m[4].replace(",", "."));
        return m[1] ? dur - v : v;
    }
    readoutClickable: true
    onReadoutClicked: remaining = !remaining
    onMoved: (v) => player.seek(v)

    // the preview above the pointer
    Frost {
        id: tip
        source: seek.player                 // the picture it floats over
        readonly property real at: seek.hoverValue
        visible: !isNaN(at)
        readonly property string key: visible ? Frames.key(seek.player.path, at, 240, 2) : ""
        property string image: ""
        onKeyChanged: image = key.length ? Frames.frame(seek.player.path, at, 240, 2) : ""
        Connections {
            target: Frames
            function onReady(k, path) { if (k === tip.key) tip.image = path }
        }
        width: Math.max(img.visible ? Theme.px(180) : 0, label.implicitWidth + Theme.s3 * 2)
        height: (img.visible ? img.height + Theme.s1 : 0) + label.implicitHeight + Theme.s2 * 2
        x: visible ? Math.max(0, Math.min(seek.width - width, seek.xOf(at) - width / 2)) : 0
        y: -height - Theme.s3
        radius: Theme.rControl
        Image {
            id: img
            visible: tip.image.length > 0
            x: Theme.px(4); y: Theme.px(4)
            width: parent.width - Theme.px(8)
            height: width * 9 / 16
            fillMode: Image.PreserveAspectCrop
            source: tip.image.length ? "file://" + tip.image : ""
            asynchronous: true
        }
        Txt {
            id: label
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s2
            readonly property int ch: tip.visible ? seek.chapterAt(tip.at) : -1
            text: tip.visible ? seek.app.fmt(tip.at) + (seek.cuts.length > 1 && ch >= 0 && seek.cuts[ch].title.length ? " · " + seek.cuts[ch].title : "") : ""
            font.weight: Theme.wStrong
        }
    }
}
