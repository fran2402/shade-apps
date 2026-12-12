import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeVideo

// Beside the picture: the chapters (click to go there), what plays next (the rest of the folder,
// or of the files given), and how it's playing.
Item {
    id: side
    required property var player
    required property var app
    readonly property var upNext: app.queue.map((p, i) => ({ path: p, index: i })).filter(x => x.index > app.current)
    readonly property var before: app.queue.map((p, i) => ({ path: p, index: i })).filter(x => x.index < app.current)

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.bottomMargin: foot.height + Theme.s3
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}

        Column {
            id: col
            width: flick.width
            spacing: Theme.s2

            Section {
                width: parent.width
                icon: "list-numbers"
                text: "chapters"
                context: side.player.chapters.length ? String(side.player.chapters.length) : "none"
            }
            Text {
                visible: !side.player.chapters.length
                width: parent.width
                text: side.player.idle ? "nothing playing" : "this file has no chapters"
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
            Repeater {
                model: side.player.chapters
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool on: index === side.player.chapter
                    width: col.width
                    height: Theme.px(32)
                    radius: Theme.rControl
                    color: on ? Theme.selBg : cm.containsMouse ? Theme.hoverBg : "transparent"
                    Text {
                        id: at
                        x: Theme.s2
                        width: Theme.px(52)
                        anchors.verticalCenter: parent.verticalCenter
                        text: side.app.fmt(modelData.time)
                        color: parent.on ? Theme.primary : Theme.textFaint
                        font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
                    }
                    Text {
                        anchors.left: at.right; anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.title || ("chapter " + (index + 1))
                        elide: Text.ElideRight
                        color: parent.on ? Theme.textPrimary : Theme.textBody
                        font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: parent.on ? Theme.wHeavy : Theme.wStrong
                    }
                    MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: side.player.seek(modelData.time) }
                }
            }

            Item { width: 1; height: Theme.s2 }
            Section {
                width: parent.width
                icon: "queue"
                text: "up next"
                context: side.upNext.length ? side.upNext.length + " left" : "end of the queue"
                Button {
                    compact: true
                    icon: side.app.autoplay ? "play-circle" : "pause-circle"
                    text: side.app.autoplay ? "autoplay on" : "autoplay off"
                    checked: side.app.autoplay
                    tip: "play the next one when this ends"
                    onClicked: side.app.autoplay = !side.app.autoplay
                }
            }
            Repeater {
                model: side.upNext.slice(0, 30)
                delegate: QueueRow { required property var modelData; path: modelData.path; index: modelData.index }
            }
            Text {
                visible: !side.upNext.length && !side.player.idle
                width: parent.width
                wrapMode: Text.WordWrap
                text: "This is the last one" + (side.before.length ? "; " + side.before.length + " came before it." : ". Open more, or drop files here.")
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
        }
    }

    // how it plays
    Column {
        id: foot
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.px(6)
        Divider { width: parent.width }
        Row {
            spacing: Theme.s2
            Icon { name: "clock-counter-clockwise"; size: Theme.px(13); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
            Text { width: foot.width - Theme.px(24); wrapMode: Text.WordWrap; text: "resumes where you left off · remembers the subtitle and audio for each file"
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
        }
        Row {
            spacing: Theme.s2
            Icon { name: "cpu"; size: Theme.px(13); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
            Text {
                readonly property string hw: side.player.hwdec
                text: side.player.idle ? "hardware decoding when it can"
                    : hw.length && hw !== "no" ? "hardware decoding · " + ({ vaapi: "VA-API", "vaapi-copy": "VA-API", nvdec: "NVDEC", "nvdec-copy": "NVDEC", vulkan: "Vulkan", "cuda": "CUDA" }[hw] || hw)
                    : "software decoding" + (side.player.videoCodec ? " · " + side.player.videoCodec.split(" ")[0] : "")
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
            }
        }
    }

    // a file in the queue: a frame from it, its length, name and what's in it
    component QueueRow: Rectangle {
        id: qr
        required property string path
        required property int index
        property var info: Frames.probe(path)
        property string thumb: ""
        readonly property bool remote: path.indexOf("://") > 0
        function refreshThumb() {
            if (info && info.duration && !thumb.length) thumb = Frames.frame(path, Math.min(info.duration * 0.15, 120), 240, 0);
        }
        Component.onCompleted: refreshThumb()
        onInfoChanged: refreshThumb()
        Connections {
            target: Frames
            function onProbed(v, i) { if (v === qr.path) qr.info = i }
            function onReady(k, p) { if (qr.info && qr.info.duration && k === Frames.key(qr.path, Math.min(qr.info.duration * 0.15, 120), 240, 0)) qr.thumb = p }
        }
        width: col.width
        height: Theme.px(66)
        radius: Theme.rControl
        color: qm.containsMouse ? Theme.hoverBg : Theme.inner
        Rectangle {
            id: pic
            x: Theme.px(5); y: Theme.px(5)
            width: Theme.px(100); height: parent.height - Theme.px(10)
            radius: Theme.px(3)
            color: Qt.rgba(0, 0, 0, 0.4)
            clip: true
            Image { anchors.fill: parent; source: qr.thumb.length ? "file://" + qr.thumb : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
            Icon { visible: !qr.thumb.length; anchors.centerIn: parent; name: qr.remote ? "link" : "film-strip"; size: Theme.px(18); color: Theme.textFaint }
            Rectangle {
                visible: qr.info && qr.info.duration > 0
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(3)
                width: dl.implicitWidth + Theme.px(8); height: dl.implicitHeight + Theme.px(2); radius: Theme.px(2)
                color: Qt.rgba(0, 0, 0, 0.7)
                Text { id: dl; anchors.centerIn: parent; text: qr.info ? side.app.fmt(qr.info.duration) : ""; color: "white"; font.family: Theme.font; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
            }
        }
        Column {
            anchors.left: pic.right; anchors.leftMargin: Theme.s2
            anchors.right: parent.right; anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(3)
            Text {
                width: parent.width
                text: side.app.fileName(qr.path).replace(/\.[a-z0-9]{2,4}$/i, "")
                elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WrapAnywhere
                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: !qr.info || !qr.info.width ? (qr.remote ? "link" : "") :
                      (qr.info.height >= 2000 ? "4K" : qr.info.height >= 1000 ? "1080p" : qr.info.height >= 700 ? "720p" : qr.info.height + "p")
                      + " · " + (qr.info.codec || "").toUpperCase()
                      + (qr.info.subs ? " · " + qr.info.subs + " sub" : "") + (qr.info.audio > 1 ? " · " + qr.info.audio + " audio" : "")
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
            }
        }
        MouseArea { id: qm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: side.app.play(qr.index) }
    }
}
