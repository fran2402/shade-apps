import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Right column: the document's outline and its annotations, switched by a segmented control.
Item {
    id: side
    property var doc
    property int currentPage: 0
    property int mode: 0                  // 0 outline · 1 annotations
    signal jump(int page, real y)

    Column {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Theme.s3
        Seg {
            model: [{ text: "outline", icon: "list-dashes" }, { text: "notes", icon: "highlighter" }]
            currentIndex: side.mode
            onActivated: (i) => side.mode = i
        }
        Section {
            width: parent.width
            icon: side.mode === 0 ? "book-open" : "highlighter"
            text: side.mode === 0 ? "outline" : "annotations"
            context: side.mode === 0 ? (doc ? doc.pageCount + " pages" : "")
                                     : (doc ? doc.annotations.length + " in this file" : "")
        }
    }

    ListView {
        id: outline
        visible: side.mode === 0
        anchors.top: head.bottom
        anchors.topMargin: Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        spacing: Theme.px(2)
        model: doc ? doc.outline : []
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: outline }
        delegate: Rectangle {
            required property var modelData
            readonly property bool here: {
                const next = outline.model[index + 1];
                return side.currentPage >= modelData.page && (!next || side.currentPage < next.page);
            }
            required property int index
            width: outline.width
            height: Theme.px(30)
            radius: Theme.rControl
            color: here ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
            Row {
                anchors.left: parent.left
                anchors.leftMargin: Theme.s2 + modelData.level * Theme.px(14)
                anchors.right: num.left
                anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Icon {
                    name: modelData.level === 0 ? "book-open" : "text-h-two"
                    size: Theme.px(12)
                    color: Theme.textFaint
                    anchors.verticalCenter: parent.verticalCenter
                }
                Txt {
                    width: parent.width - Theme.px(20)
                    text: modelData.title
                    elide: Text.ElideRight
                    color: here || modelData.level === 0 ? Theme.textPrimary : Theme.textBody
                    font.pixelSize: Theme.fsBody
                    font.weight: modelData.level === 0 ? Theme.wStrong : Theme.wBody
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Txt {
                id: num
                text: modelData.page >= 0 ? modelData.page + 1 : ""
                color: Theme.textFaint
                font.pixelSize: Theme.fsCaption
                font.weight: Theme.wBody
                anchors.right: parent.right
                anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
            }
            MouseArea {
                id: hov
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (modelData.page >= 0) side.jump(modelData.page, 0)
            }
        }
        Txt {
            visible: outline.count === 0
            text: "this document has no outline"
            color: Theme.textFaint
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsCaption
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.px(20)
        }
    }

    ListView {
        id: notes
        visible: side.mode === 1
        anchors.top: head.bottom
        anchors.topMargin: Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        spacing: Theme.px(6)
        model: doc ? doc.annotations : []
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: notes }
        delegate: Rectangle {
            required property var modelData
            width: notes.width
            height: body.implicitHeight + Theme.px(20)
            radius: Theme.rControl
            color: hovN.containsMouse ? Theme.hoverBg : Theme.inner
            Rectangle {
                width: Theme.px(3)
                radius: Theme.px(2)
                color: modelData.color
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(10)
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Theme.px(10)
            }
            Column {
                id: body
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(24)
                anchors.right: del.left
                anchors.rightMargin: Theme.px(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Txt {
                    width: parent.width
                    text: modelData.text.length ? modelData.text : "(" + modelData.type + ")"
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    color: Theme.textPrimary
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsBody
                    lineHeight: 1.3
                }
                Row {
                    spacing: Theme.px(5)
                    Icon {
                        name: modelData.type === "note" ? "note-pencil" : "highlighter"
                        size: Theme.px(11)
                        color: Theme.textFaint
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: "p. " + (modelData.page + 1) + " · " + modelData.type
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsCaption
                        font.weight: Theme.wBody
                    }
                }
            }
            MouseArea {
                id: hovN
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: side.jump(modelData.page, modelData.y)
            }
            IconButton {
                id: del
                visible: hovN.containsMouse || hovered
                compact: true
                icon: "trash"
                kind: "danger"
                tip: "delete"
                anchors.right: parent.right
                anchors.rightMargin: Theme.px(6)
                anchors.verticalCenter: parent.verticalCenter
                onClicked: doc.removeAnnotation(modelData.page, modelData.index)
            }
        }
        Txt {
            visible: notes.count === 0
            width: notes.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: doc && doc.editable ? "no annotations yet · pick the highlighter (H) and drag over text"
                                      : "annotations need a PDF"
            color: Theme.textFaint
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsCaption
            y: Theme.px(20)
        }
    }
}
