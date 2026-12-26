import QtQuick
import Shade
import ShadeOrganizer
import "attach.js" as Attach

// A message's attachments as Gmail lays them out: cards with a look at what's inside (the picture,
// a PDF's first page, else the file's kind), its name and size. A click opens it in its own app
// (the PDF reader, the picture viewer); on hover, save to Downloads.
Column {
    id: at
    required property var app
    required property var message
    readonly property var files: message ? message.attachments : []
    spacing: Theme.s2

    function bytes(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MB" : n > 1024 ? Math.round(n / 1024) + " KB" : n + " B" }
    function save(f) {
        Mail.call("attachment", { acct: message.acct, folder: message.folder, uid: message.uid, index: f.index, dest: Os.home + "/Downloads" },
                  (ok, d) => app.notify(ok ? "saved to Downloads/" + d.path.split("/").pop() : d, ok ? "done" : "warn"));
    }

    Rectangle { width: parent.width; height: 1; color: Theme.hair; visible: at.files.length > 0 }
    Row {
        visible: at.files.length > 0
        spacing: Theme.s2
        Txt {
            text: at.files.length === 1 ? "1 attachment" : at.files.length + " attachments"
            color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
        }
        Txt {
            visible: at.files.length > 1
            text: "· Save all"; font.weight: Theme.wStrong
            color: saveAll.containsMouse ? Theme.primary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            MouseArea { id: saveAll; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: at.files.forEach(f => at.save(f)) }
        }
    }
    Flow {
        width: parent.width
        spacing: Theme.s2
        Repeater {
            model: at.files
            delegate: Rectangle {
                id: card
                required property var modelData
                required property int index
                readonly property string kind: Attach.kind(modelData.name, modelData.type)
                readonly property color tint: Attach.tint(modelData.name, modelData.type)
                property string thumb: kind === "image" ? modelData.path : ""
                width: Theme.px(176)
                height: Theme.px(132)
                radius: Theme.rControl
                color: Theme.inner
                border.width: 1
                border.color: hov.hovered ? Theme.soft(Theme.primary, 0.6) : Theme.hair
                clip: true
                Component.onCompleted: if (kind === "pdf") Mail.call("thumb", { path: modelData.path }, (ok, d) => { if (ok && d.path) card.thumb = d.path })

                // what's inside
                Rectangle {
                    id: look
                    width: parent.width
                    height: parent.height - foot.height
                    color: Theme.soft(card.tint, 0.10)
                    Icon {
                        anchors.centerIn: parent
                        visible: pic.status !== Image.Ready
                        name: Attach.icon(card.modelData.name, card.modelData.type)
                        weight: "duotone"
                        size: Theme.px(40)
                        color: card.tint
                    }
                    Image {
                        id: pic
                        anchors.fill: parent
                        source: card.thumb.length ? "file://" + card.thumb : ""
                        sourceSize: Qt.size(Theme.px(352), Theme.px(192))
                        fillMode: Image.PreserveAspectCrop
                        verticalAlignment: Image.AlignTop
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
                    }
                }
                Rectangle {
                    id: foot
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Theme.px(38)
                    color: Theme.solidRaised
                    Rectangle { width: parent.width; height: 1; color: Theme.hair }
                    Icon { id: fi; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: Attach.icon(card.modelData.name, card.modelData.type); weight: "fill"; size: Theme.px(16); color: card.tint }
                    Column {
                        anchors.left: fi.right; anchors.leftMargin: Theme.s2
                        anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        Txt { width: parent.width; elide: Text.ElideMiddle; text: card.modelData.name
                            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                        Txt { text: at.bytes(card.modelData.size); color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsMicro }
                    }
                }
                HoverHandler { id: hov }         // on the card: stays on over its buttons
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Os.openUrl(card.modelData.path) }
                // on hover: save, open outside
                Rectangle {
                    anchors.fill: look
                    visible: hov.hovered
                    color: Qt.rgba(0, 0, 0, 0.35)
                    Row {
                        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.px(6)
                        spacing: Theme.px(4)
                        IconButton { compact: true; icon: "download-simple"; tip: "save to Downloads"; onClicked: at.save(card.modelData) }
                    }
                }
            }
        }
    }
}
