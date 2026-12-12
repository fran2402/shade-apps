import QtQuick
import Shade

// A quiet line: what a setting needs, why something is missing.
Row {
    id: n
    property string icon: "info"
    property string text
    property color tint: Theme.textFaint
    width: parent ? parent.width : 0
    spacing: Theme.s2
    Icon { id: ic; name: n.icon; size: Theme.px(13); color: n.tint; anchors.top: parent.top; anchors.topMargin: Theme.px(1) }
    Txt {
        width: n.width - ic.width - n.spacing
        text: n.text
        wrapMode: Text.Wrap
        color: n.tint
        font.weight: Theme.wBody
        font.pixelSize: Theme.fsCaption
        textFormat: Text.PlainText
    }
}
