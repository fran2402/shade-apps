import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Every track as a strip, the master at the right.
Item {
    id: page
    required property var app
    readonly property var master: app.tracks.find(t => t.kind === "master") || null
    readonly property var strips: app.tracks.filter(t => t.kind !== "master" && t.kind !== "folder" && t.kind !== "video")
    Item {
        id: head
        x: Theme.s3; width: parent.width - 2 * x; height: Theme.px(32)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: "Mixer"; font.weight: Theme.wHeavy }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            SmallButton { visible: page.app.tracks.some(t => t.solo); icon: "headphones"; tip: "clear all solos"; on: true; onClicked: page.app.run("mix.solo", { tracks: page.app.tracks.filter(t => t.solo).map(t => t.id), value: false }) }
            SmallButton { icon: "=audiobus"; tip: "add bus track"; onClicked: page.app.addBus() }
            SmallButton { visible: !page.master; icon: "=audiomixer"; tip: "add master track"; onClicked: page.app.newTrack("master", "stereo") }
        }
    }
    Flickable {
        id: fl
        anchors.top: head.bottom; anchors.bottom: parent.bottom
        x: Theme.px(6); width: parent.width - x - (main.active ? main.width + Theme.px(4) : 0)
        contentWidth: row.width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.horizontal: C.ScrollBar { id: sb; height: Theme.px(6); contentItem: Rectangle { radius: height / 2; color: sb.pressed ? Theme.textMuted : Theme.line } }
        Row { id: row; height: fl.height - Theme.px(8); Repeater { model: page.strips.length; delegate: Fader { required property int index; app: page.app; height: row.height; t: page.strips[index] || ({ id: 0, name: "", kind: "audio", volume: 0, pan: [], channels: 1, inserts: [] }) } } }
    }
    Loader { id: main; active: page.master !== null; anchors.right: parent.right; anchors.top: head.bottom; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(8); width: Theme.px(68); sourceComponent: Fader { app: page.app; t: page.master || ({ id: 0, name: "", kind: "master", volume: 0, pan: [], channels: 2, inserts: [] }) } }
    Hollow { visible: !page.app.tracks.length; anchors.centerIn: parent; width: parent.width - Theme.s4; icon: "=audiomixer"; text: "No tracks"; Button { icon: "plus"; text: "add track"; onClicked: page.app.newTrack() } }
}
