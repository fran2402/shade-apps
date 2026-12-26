import QtQuick
import Shade
import ShadeVideo

// The floating bar over the picture: the time line (the shared slider, Seek), then back / play /
// forward / next, the volume (the shared slider too: its speaker mutes), and the subtitle, audio,
// speed, A–B loop and full-screen buttons. Frosted: the picture under it blurred. Subtitles, audio and speed
// open a menu lined up with their button, which stays lit while it's open.
Rectangle {
    id: bar
    required property var player
    required property var app
    property Item menuFor: null     // the button whose menu is open
    readonly property bool hovered: hover.hovered || vol.typing || seek.typing
    // as the window narrows, optional controls drop out one at a time, least needed first, so the
    // two rows never meet. The rest (back, play, forward, mute, subtitles, full screen) always stay.
    readonly property var optional: [abBtn, audBtn, speedBtn, nextBtn]
    readonly property int drop: {
        const gap = Theme.px(4)
        let need = Theme.s3                       // the least room between the two rows
        for (const row of [left, right])
            for (let i = 0; i < row.children.length; i++) need += row.children[i].width + gap
        const room = width - Theme.s3 * 2
        let k = 0
        while (k < optional.length && need > room) { need -= optional[k].width + gap; k++ }
        return k
    }
    function keeps(item) { return optional.indexOf(item) >= drop }
    signal subtitles(Item at)   // at: the button, for its menu to line up with
    signal audio(Item at)
    signal speed(Item at)

    height: col.implicitHeight + Theme.s3 * 2
    radius: Theme.rounding
    color: Qt.rgba(0.04, 0.05, 0.04, 0.42)
    border.width: 1
    border.color: Theme.hair
    Backdrop { z: -1; source: bar.player; radius: bar.radius }
    HoverHandler { id: hover }

    // a press on the bar shouldn't reach the picture (which would pause)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    // every control a small outlined box; on (checked): the accent outline; its menu open: lit
    component Ctl: Button {
        id: ctl
        compact: true
        kind: "outline"
        color: checked || bar.menuFor === ctl ? Theme.selBg : hovered ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.25)
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Theme.s3
        anchors.rightMargin: Theme.s3
        spacing: Theme.s2

        Seek { id: seek; width: parent.width; player: bar.player; app: bar.app }

        Item {
            width: parent.width
            height: Theme.controlSm
            Row {
                id: left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Ctl { icon: "arrow-counter-clockwise"; text: "10"; tip: "back 10 s (J)"; onClicked: bar.player.seek(-10, true) }
                Button {
                    compact: true; kind: "primary"
                    width: Theme.controlSm + Theme.px(8)
                    icon: bar.player.paused ? "play" : "pause"
                    tip: bar.player.paused ? "play (Space)" : "pause (Space)"
                    onClicked: bar.player.paused = !bar.player.paused
                }
                Ctl { icon: "arrow-clockwise"; text: "10"; tip: "forward 10 s (L)"; onClicked: bar.player.seek(10, true) }
                Ctl { id: nextBtn; visible: bar.keeps(nextBtn); icon: "skip-forward"; enabled: bar.app.current + 1 < bar.app.queue.length; tip: "next in the queue (N)"; onClicked: bar.app.next() }
                Item { width: Theme.s2; height: 1 }
                // the volume: the speaker mutes; scrolling goes past 100 % (orange) as the keys do
                Slide {
                    id: vol
                    text: "volume"          // (not shown: for a screen reader)
                    bare: true
                    implicitWidth: bar.width < Theme.px(560) ? Theme.px(150) : Theme.px(210)
                    trackH: Theme.controlSm
                    anchors.verticalCenter: parent.verticalCenter
                    icon: bar.player.muted || bar.player.volume === 0 ? "speaker-x" : bar.player.volume < 50 ? "speaker-low" : "speaker-high"
                    iconClickable: true
                    iconAlert: bar.player.muted
                    onIconClicked: bar.player.muted = !bar.player.muted
                    from: 0; to: 100; step: 1; discrete: false; wheel: false
                    activeFocusOnTab: false
                    Binding on value { value: Math.min(100, bar.player.volume); when: !vol.pressed }
                    fill: bar.player.muted ? Theme.textFaint : bar.player.volume > 100 ? Theme.orange : Theme.tertiary
                    format: (v) => Math.round(bar.player.volume) + " %"
                    onMoved: (v) => { bar.player.muted = false; bar.player.volume = v }
                    WheelHandler { onWheel: (w) => bar.player.volume = bar.player.volume + (w.angleDelta.y > 0 ? 5 : -5) }
                }
            }

            Row {
                id: right
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                readonly property var sub: bar.player.tracks.find(t => t.type === "sub" && t.selected)
                readonly property var aud: bar.player.tracks.find(t => t.type === "audio" && t.selected)
                Ctl {
                    id: subBtn
                    icon: "subtitles"
                    text: parent.sub ? (parent.sub.lang || "on") : "off"
                    checked: !!parent.sub
                    tip: "subtitles (C to cycle)"
                    onClicked: bar.subtitles(subBtn)
                }
                Ctl {
                    id: audBtn
                    visible: bar.keeps(audBtn)
                    icon: "waveform"
                    text: parent.aud ? (parent.aud.lang ? parent.aud.lang + " " : "") + bar.app.channels(parent.aud) : "—"
                    tip: "audio track (A to cycle)"
                    onClicked: bar.audio(audBtn)
                }
                Ctl {
                    id: speedBtn
                    visible: bar.keeps(speedBtn)
                    icon: "gauge"
                    text: bar.app.speedText(bar.player.speed)
                    checked: Math.abs(bar.player.speed - 1) > 0.01
                    tip: "speed ([ and ] to nudge)"
                    onClicked: bar.speed(speedBtn)
                }
                Ctl {
                    id: abBtn
                    visible: bar.keeps(abBtn)
                    icon: "repeat"
                    text: bar.player.abA < 0 ? "A–B" : bar.player.abB < 0 ? "A–…" : "A–B"
                    checked: bar.player.abA >= 0
                    tip: bar.player.abA < 0 ? "loop from here… (B)" : bar.player.abB < 0 ? "…to here (B)" : "stop looping (B)"
                    onClicked: bar.player.command(["ab-loop"])
                }
                Ctl { icon: bar.app.full ? "corners-in" : "corners-out"; tip: "full screen (F)"; onClicked: bar.app.toggleFull() }
            }
        }
    }
}
