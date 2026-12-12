import QtQuick
import Shade
import ShadeVideo

// Audio: the tracks (language, channels, codec), and the delay against the picture.
Popup {
    id: menu
    required property var player
    required property var app
    width: Theme.px(320)
    readonly property var auds: player.tracks.filter(t => t.type === "audio")
    property real delay: 0
    onOpened: delay = Number(player.get("audio-delay") || 0)

    contentItem: Column {
        spacing: Theme.s2
        Head { icon: "waveform"; text: "audio"; onClose: menu.close() }
        Column {
            width: parent.width
            spacing: Theme.px(2)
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
        }
        Divider { width: parent.width }
        Row {
            spacing: Theme.s2
            Icon { name: "clock"; size: Theme.px(13); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Text { width: Theme.px(64); text: "DELAY"; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; icon: "minus"; onClicked: { menu.delay = Math.round((menu.delay - 0.05) * 100) / 100; menu.player.set("audio-delay", menu.delay) } }
            Text {
                width: Theme.px(64); horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                text: (menu.delay > 0 ? "+" : "") + Math.round(menu.delay * 1000) + " ms"
                color: Math.abs(menu.delay) > 0.001 ? Theme.primary : Theme.textPrimary
                font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
            }
            IconButton { compact: true; icon: "plus"; onClicked: { menu.delay = Math.round((menu.delay + 0.05) * 100) / 100; menu.player.set("audio-delay", menu.delay) } }
        }
    }
}
