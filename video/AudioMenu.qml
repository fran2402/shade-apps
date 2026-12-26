import QtQuick
import Shade
import ShadeVideo

// Audio: the tracks (language, channels, codec), no sound, and the timing against the picture.
Menu {
    id: menu
    required property var player
    required property var app
    readonly property var auds: player.tracks.filter(t => t.type === "audio")
    property real delay: 0
    onOpened: delay = Number(player.get("audio-delay") || 0)
    function setDelay(d) { delay = Math.round(d * 100) / 100; player.set("audio-delay", delay) }
    icon: "waveform"
    title: "audio"
    context: auds.length === 1 ? "1 track" : auds.length + " tracks"

    Repeater {
        model: menu.auds
        delegate: Pick {
            required property var modelData
            label: menu.app.trackName(modelData)
            detail: [menu.app.channels(modelData), modelData.codec || "", modelData.external ? "file" : ""].filter(x => x.length).join(" · ")
            on: modelData.selected === true
            onPicked: menu.player.set("aid", modelData.id)
        }
    }
    Pick { label: "No sound"; on: menu.player.aid === false; onPicked: menu.player.set("aid", "no") }
    Item { width: 1; height: Theme.s1 }
    Divider { width: parent.width }
    Item { width: 1; height: Theme.s1 }
    Setting {
        text: "Timing"
        Stepper {
            text: (menu.delay > 0 ? "+" : "") + Math.round(menu.delay * 1000) + " ms"
            changed: Math.abs(menu.delay) > 0.001
            lessTip: "earlier"; moreTip: "later"
            onLess: menu.setDelay(menu.delay - 0.05)
            onMore: menu.setDelay(menu.delay + 0.05)
            onReset: menu.setDelay(0)
        }
    }
}
