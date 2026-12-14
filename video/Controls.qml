import QtQuick
import Shade
import ShadeVideo

// The floating bar over the picture: the time line, then back / play / forward / next, the
// volume, and the subtitle, audio, speed, A–B loop, frame, picture-in-picture and full-screen
// buttons.
Rectangle {
    id: bar
    required property var player
    required property var app
    readonly property bool hovered: hover.hovered
    // as the window narrows, optional controls drop out one at a time, least needed first, so the
    // two rows never meet. The rest (back, play, forward, mute, subtitles, full screen) always stay.
    readonly property var optional: [volPct, abBtn, frameBtn, volSlider, audBtn, speedBtn, nextBtn, pipBtn]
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
    signal subtitles(Item at)   // at: the button, for the menu to open over
    signal audio(Item at)

    height: col.implicitHeight + Theme.s3 * 2
    radius: Theme.rounding
    color: Qt.rgba(0.04, 0.05, 0.04, 0.66)
    border.width: 1
    border.color: Theme.hair
    HoverHandler { id: hover }

    // a press on the bar shouldn't reach the picture (which would pause)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    // every control a small outlined box; on (checked): the accent outline
    component Ctl: Button {
        compact: true
        kind: "outline"
        color: checked ? Theme.selBg : hovered ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.25)
    }
    component Time: Text {
        color: Theme.textPrimary
        font.family: Theme.font
        font.pixelSize: Theme.fsSmall
        font.weight: Theme.wStrong
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Theme.s3
        anchors.rightMargin: Theme.s3
        spacing: Theme.s2

        Row {
            width: parent.width
            spacing: Theme.s3
            Time { id: cur; text: bar.app.fmt(bar.player.position); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(52) }
            Seek {
                width: parent.width - cur.width - total.width - Theme.s3 * 2
                player: bar.player
                anchors.verticalCenter: parent.verticalCenter
            }
            Time {
                id: total
                width: Theme.px(52)
                horizontalAlignment: Text.AlignRight
                anchors.verticalCenter: parent.verticalCenter
                // click: the time left instead
                property bool remaining: false
                text: remaining ? "-" + bar.app.fmt(bar.player.duration - bar.player.position) : bar.app.fmt(bar.player.duration)
                MouseArea { anchors.fill: parent; onClicked: parent.remaining = !parent.remaining }
            }
        }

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
                Ctl {
                    icon: bar.player.muted || bar.player.volume === 0 ? "speaker-x" : bar.player.volume < 50 ? "speaker-low" : "speaker-high"
                    tip: "mute (M)"
                    onClicked: bar.player.muted = !bar.player.muted
                }
                // the volume, drag or scroll
                Item {
                    id: volSlider
                    visible: bar.keeps(volSlider)
                    width: Theme.px(120); height: Theme.px(28)
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: Theme.px(5); radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.18)
                        Rectangle {
                            width: parent.width * Math.min(1, bar.player.volume / 100)
                            height: parent.height; radius: parent.radius
                            color: bar.player.muted ? Theme.textFaint : bar.player.volume > 100 ? Theme.orange : Theme.tertiary
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function set(x) { bar.player.muted = false; bar.player.volume = Math.round(Math.max(0, Math.min(1, x / width)) * 100) }
                        onPressed: (m) => set(m.x)
                        onPositionChanged: (m) => { if (pressed) set(m.x) }
                        onWheel: (w) => bar.player.volume = bar.player.volume + (w.angleDelta.y > 0 ? 5 : -5)
                    }
                }
                Time { id: volPct; visible: bar.keeps(volPct); text: Math.round(bar.player.volume) + " %"; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(40) }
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
                    text: (Math.round(bar.player.speed * 100) / 100) + "×"
                    checked: Math.abs(bar.player.speed - 1) > 0.01
                    tip: "speed: click to cycle, [ and ] to nudge"
                    onClicked: bar.app.cycleSpeed()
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
                Ctl { id: frameBtn; visible: bar.keeps(frameBtn); icon: "camera"; tip: "save this frame (S)"; onClicked: bar.app.screenshot() }
                Ctl { id: pipBtn; visible: bar.keeps(pipBtn); icon: "picture-in-picture"; checked: bar.app.pip; tip: "picture in picture (I)"; onClicked: bar.app.togglePip() }
                Ctl { icon: bar.app.full ? "corners-in" : "corners-out"; tip: "full screen (F)"; onClicked: bar.app.toggleFull() }
            }
        }
    }
}
