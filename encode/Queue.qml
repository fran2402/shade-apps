import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice
import "recipe.js" as R

// The videos, and under each what is made of it.
Rectangle {
    id: q
    required property var app
    radius: Theme.rounding; color: Qt.rgba(0, 0, 0, 0.2); border.width: 1; border.color: Theme.hair
    ListView {
        id: v
        anchors.fill: parent; anchors.margins: Theme.s2
        clip: true; boundsBehavior: Flickable.StopAtBounds
        spacing: Theme.s2
        model: q.app.jobs.length
        SmoothScroll { flickable: v }
        C.ScrollBar.vertical: Scroll {}
        delegate: Rectangle {
            id: j
            required property int index
            readonly property var job: q.app.jobs[index] || ({ id: 0, src: ({ name: "", path: "", audio: [], subs: [] }), outs: [] })
            readonly property var src: job.src
            width: v.width; height: col.height + 2 * Theme.s2
            radius: Theme.rControl
            color: Theme.inner
            Column {
                id: col
                x: Theme.s2; y: Theme.s2; width: parent.width - 2 * x
                spacing: Theme.px(4)
                Item {
                    width: parent.width; height: Theme.px(48)
                    Rectangle {
                        id: th
                        width: Theme.px(85); height: Theme.px(48); radius: Theme.px(3); color: "black"; clip: true
                        Image { anchors.fill: parent; anchors.margins: 1; asynchronous: true; fillMode: Image.PreserveAspectFit; source: thumb.file; sourceSize.width: 240 }
                        Still { id: thumb; app: q.app; src: j.src; at: (j.src.seconds || 0) * 0.15; size: 240 }
                    }
                    Txt { id: nm; anchors.left: th.right; anchors.leftMargin: Theme.s3; anchors.right: tools.left; y: Theme.px(5); elide: Text.ElideMiddle; text: j.src.name; textFormat: Text.PlainText; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsLarge }
                    Txt { anchors.left: nm.left; anchors.right: nm.right; anchors.top: nm.bottom; anchors.topMargin: Theme.px(3); elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Theme.fsSmall
                        text: [j.src.w + " × " + j.src.h, j.src.fps ? +j.src.fps.toFixed(3) + " fps" : "", R.clock(j.src.seconds || 0), String(j.src.codec).toUpperCase(), j.src.hdr, j.src.interlaced ? "interlaced" : "", j.src.audio.length === 1 ? "1 audio track" : j.src.audio.length + " audio tracks", j.src.subs.length ? j.src.subs.length + " subtitles" : ""].filter(x => x).join("  ·  ") }
                    Row {
                        id: tools
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        SmallButton { icon: "arrow-up"; tip: "move up"; enabled: j.index > 0; onClicked: q.app.shift(j.job.id, -1) }
                        SmallButton { icon: "arrow-down"; tip: "move down"; enabled: j.index < v.count - 1; onClicked: q.app.shift(j.job.id, 1) }
                        SmallButton { icon: "plus"; tip: "add another output"; onClicked: { q.app.chosenJob = j.job.id; q.app.chosenOut = j.job.outs[0].id; q.app.twice() } }
                        SmallButton { icon: "trash"; tip: "remove from queue"; enabled: !j.job.outs.some(o => o.state === "encoding"); onClicked: q.app.remove(j.job.outs.map(o => o.id)) }
                    }
                }
                Repeater { model: j.job.outs.length; delegate: Output { required property int index; app: q.app; job: j.job; out: j.job.outs[index] || ({ id: 0, p: null, state: "" }) } }
            }
        }
    }
    Column {
        visible: !q.app.jobs.length
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.s4, Theme.px(420))
        spacing: Theme.s3
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: q.app.hb.length ? "film-strip" : "package"; size: Theme.px(38); color: Theme.textFaint }
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy; text: q.app.hb.length ? "Drop videos here" : "HandBrake isn't installed" }
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textMuted; text: q.app.hb.length ? "Or a folder, or a DVD or Blu-ray. New files use “" + q.app.usual + "”." : "Encoder uses HandBrake to encode video. It is installed from the Arch repositories (handbrake-cli)." }
        Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: q.app.hb.length ? "plus" : "download-simple"; text: q.app.hb.length ? "add videos" : "install HandBrake"; onClicked: q.app.hb.length ? q.app.chooseFiles() : q.app.install() }
    }
}
