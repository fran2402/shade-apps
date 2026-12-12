import QtQuick
import Shade
import ShadeVideo

// Subtitles: off or one of the tracks (embedded, or files next to the video that mpv found),
// load another file, look one up online; the size, a box behind the text and the timing.
Popup {
    id: menu
    required property var player
    required property var app
    width: Theme.px(340)
    readonly property var subs: player.tracks.filter(t => t.type === "sub")

    component Label: Row {
        property string icon
        property string text
        spacing: Theme.px(6)
        width: Theme.px(84)
        Icon { name: parent.icon; size: Theme.px(13); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Text { text: parent.text; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 0.5; anchors.verticalCenter: parent.verticalCenter }
    }

    contentItem: Column {
        spacing: Theme.s2
        Head { icon: "subtitles"; text: "subtitles"; onClose: menu.close() }
        Column {
            width: parent.width
            spacing: Theme.px(2)
            Pick { label: "Off"; on: menu.player.sid === false; onPicked: menu.player.set("sid", "no") }
            Repeater {
                model: menu.subs
                delegate: Pick {
                    required property var modelData
                    label: menu.app.trackName(modelData)
                    detail: modelData.external ? menu.app.fileName(modelData["external-filename"] || "")
                          : [modelData["hearing-impaired"] ? "SDH" : "", modelData.forced ? "forced" : "", "embedded"].filter(x => x.length).join(" · ")
                    on: modelData.selected === true
                    onPicked: menu.player.set("sid", modelData.id)
                }
            }
            Pick { icon: "file-text"; label: "load file…"; detail: ".srt .ass .vtt"; onPicked: { menu.close(); menu.app.addSubtitle() } }
            // a quieter action, centred: look it up on OpenSubtitles
            Rectangle {
                width: parent.width
                height: Theme.px(30)
                radius: Theme.rControl
                color: so.containsMouse ? Theme.hoverBg : "transparent"
                Row {
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    Rectangle { width: Theme.px(8); height: width; radius: width / 2; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: "search online…"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea {
                    id: so
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const q = (menu.player.title || menu.app.fileName(menu.player.path)).replace(/\.[a-z0-9]{2,4}$/i, "").replace(/[._]/g, " ");
                        Os.openUrl("https://www.opensubtitles.org/en/search2/sublanguageid-all/moviename-" + encodeURIComponent(q));
                        menu.close();
                    }
                }
                Tip { target: so; text: "on OpenSubtitles" }
            }
        }
        Divider { width: parent.width }
        Row {
            spacing: Theme.s2
            Label { icon: "text-aa"; text: "SIZE"; anchors.verticalCenter: parent.verticalCenter }
            Seg {
                model: [{ text: "S" }, { text: "M" }, { text: "L" }]
                currentIndex: [0.8, 1, 1.3].findIndex(s => Math.abs(s - menu.app.subScale) < 0.01)
                onActivated: (i) => menu.app.subScale = [0.8, 1, 1.3][i]
            }
        }
        Row {
            spacing: Theme.s2
            Label { icon: "square"; text: "BOX"; anchors.verticalCenter: parent.verticalCenter }
            Toggle { on: menu.app.subBox; onToggled: (v) => menu.app.subBox = v; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "dark box behind text"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            spacing: Theme.s2
            Label { icon: "clock"; text: "DELAY"; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; icon: "minus"; tip: "earlier (Z)"; onClicked: menu.player.command(["add", "sub-delay", -0.1]) }
            Text {
                width: Theme.px(60); horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
                text: (menu.player.subDelay > 0 ? "+" : "") + menu.player.subDelay.toFixed(1) + " s"
                color: Math.abs(menu.player.subDelay) > 0.01 ? Theme.primary : Theme.textPrimary
                font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
                // double click: back in time with the picture
                MouseArea { anchors.fill: parent; onDoubleClicked: menu.player.set("sub-delay", 0) }
            }
            IconButton { compact: true; icon: "plus"; tip: "later (X)"; onClicked: menu.player.command(["add", "sub-delay", 0.1]) }
        }
    }
}
