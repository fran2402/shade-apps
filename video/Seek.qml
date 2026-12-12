import QtQuick
import Shade
import ShadeVideo

// The time line, cut into its chapters: played, buffered, the rest. Hover: a frame from that
// moment with the time and the chapter's name; click or drag to go there.
Item {
    id: seek
    required property var player
    readonly property real dur: Math.max(0.001, player.duration)
    readonly property var cuts: {          // [{at, end, title}]
        const c = player.chapters || [];
        if (!c.length) return [{ at: 0, end: dur, title: "" }];
        return c.map((ch, i) => ({ at: ch.time, end: i + 1 < c.length ? c[i + 1].time : dur, title: ch.title || "" }));
    }
    property real hoverAt: -1
    property bool dragging: false
    implicitHeight: Theme.px(22)

    function timeAt(x) { return Math.max(0, Math.min(dur, x / width * dur)) }
    function chapterAt(t) {
        let k = -1;
        for (let i = 0; i < cuts.length; i++) if (t >= cuts[i].at) k = i;
        return k;
    }

    Row {
        id: bars
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: ma.containsMouse || seek.dragging ? Theme.px(7) : Theme.px(5)
        Behavior on height { NumberAnimation { duration: 120 } }
        spacing: seek.cuts.length > 1 ? Theme.px(3) : 0
        Repeater {
            model: seek.cuts
            delegate: Rectangle {
                required property var modelData
                readonly property real len: Math.max(0, modelData.end - modelData.at)
                width: Math.max(Theme.px(2), (bars.width - bars.spacing * (seek.cuts.length - 1)) * len / seek.dur)
                height: bars.height
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.18)
                clip: true
                Rectangle {   // buffered
                    height: parent.height
                    width: parent.width * Math.max(0, Math.min(1, (seek.player.position + seek.player.cached - modelData.at) / Math.max(0.001, parent.len)))
                    color: Qt.rgba(1, 1, 1, 0.22)
                }
                Rectangle {   // played
                    height: parent.height
                    radius: parent.radius
                    width: parent.width * Math.max(0, Math.min(1, (seek.player.position - modelData.at) / Math.max(0.001, parent.len)))
                    color: Theme.primary
                }
            }
        }
    }
    // A–B loop marks
    Repeater {
        model: [seek.player.abA, seek.player.abB].filter(t => t >= 0)
        delegate: Rectangle {
            required property real modelData
            x: modelData / seek.dur * seek.width - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(3); height: Theme.px(14); radius: 1
            color: Theme.tertiary
        }
    }
    // the knob
    Rectangle {
        x: Math.min(seek.player.position / seek.dur, 1) * seek.width - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: ma.containsMouse || seek.dragging ? Theme.px(14) : Theme.px(12); height: width; radius: width / 2
        color: Theme.textPrimary
        border.width: Theme.px(2); border.color: Qt.rgba(0, 0, 0, 0.35)
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.topMargin: -Theme.px(6)
        anchors.bottomMargin: -Theme.px(6)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: (m) => {
            seek.hoverAt = seek.timeAt(m.x);
            if (pressed) seek.player.seek(seek.hoverAt);
        }
        onExited: seek.hoverAt = -1
        onPressed: (m) => { seek.dragging = true; seek.player.seek(seek.timeAt(m.x)) }
        onReleased: seek.dragging = false
    }

    // the preview above the pointer
    Rectangle {
        id: tip
        visible: seek.hoverAt >= 0
        readonly property string key: seek.hoverAt >= 0 ? Frames.key(seek.player.path, seek.hoverAt, 240, 2) : ""
        property string image: ""
        onKeyChanged: image = key.length ? Frames.frame(seek.player.path, seek.hoverAt, 240, 2) : ""
        Connections {
            target: Frames
            function onReady(k, path) { if (k === tip.key) tip.image = path }
        }
        width: Math.max(img.visible ? Theme.px(180) : 0, label.implicitWidth + Theme.s3 * 2)
        height: (img.visible ? img.height + Theme.s1 : 0) + label.implicitHeight + Theme.s2 * 2
        x: Math.max(0, Math.min(seek.width - width, seek.hoverAt / seek.dur * seek.width - width / 2))
        y: -height - Theme.s3
        radius: Theme.rControl
        color: Qt.rgba(0.04, 0.05, 0.04, 0.85)
        border.width: 1; border.color: Theme.hair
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
        Text {
            id: label
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s2
            readonly property int ch: seek.chapterAt(seek.hoverAt)
            text: seek.player.parent ? fmtTime(seek.hoverAt) + (seek.cuts.length > 1 && ch >= 0 && seek.cuts[ch].title.length ? " · " + seek.cuts[ch].title : "") : ""
            function fmtTime(t) {
                t = Math.max(0, Math.floor(t));
                const h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
                return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0");
            }
            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
        }
    }
}
