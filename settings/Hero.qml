import QtQuick
import Shade

// The framed picture on top of a page: a title, a quieter line, a note on the right, then the
// picture filling the rest.
Rectangle {
    id: h
    property string title
    property string sub
    property string note
    property color noteColor: Theme.textFaint
    default property alias content: area.data
    readonly property alias area: area
    radius: Theme.rounding
    color: Theme.soft(Theme.textPrimary, 0.03)
    border.width: 1
    border.color: Theme.line
    clip: true
    Item {
        id: head
        x: Theme.px(14); y: Theme.s3
        width: h.width - Theme.px(28); height: Theme.px(16)
        Row {
            spacing: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            Txt { text: h.title; color: Theme.textPrimary; font.weight: Theme.wStrong }
            Txt { text: h.sub; font.pixelSize: Theme.fs(10); color: Theme.textFaint; anchors.baseline: parent.children[0].baseline }
        }
        Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: h.note; font.pixelSize: Theme.fs(10); color: h.noteColor }
    }
    Item {
        id: area
        x: Theme.px(14); y: head.y + head.height + Theme.s2
        width: h.width - Theme.px(28)
        height: h.height - y - Theme.s3
    }
}
