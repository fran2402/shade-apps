import QtQuick
import Shade

// A section of a page, as in the mockup: a small icon, the name in spaced capitals, a quiet note on
// the right, then its rows 10 px apart.
Column {
    id: sec
    property string icon
    property color iconColor: Theme.primary
    property string title
    property string note
    property bool wide: false          // Masonry: span every column
    default property alias rows: body.data
    width: parent ? parent.width : 0
    spacing: Theme.px(10)
    Item {
        visible: sec.title.length > 0
        width: sec.width; height: Math.max(Theme.px(18), nt.implicitHeight)
        Icon { id: ic; name: sec.icon; visible: sec.icon.length > 0; size: Theme.px(15); color: sec.iconColor; anchors.verticalCenter: parent.verticalCenter }
        Txt { id: tt; x: sec.icon.length ? ic.width + Theme.px(8) : 0; anchors.verticalCenter: parent.verticalCenter; text: sec.title.toUpperCase()
              font.pixelSize: Theme.fs(11); font.weight: Theme.wStrong; font.letterSpacing: Theme.fs(11) * 0.16; color: Theme.textMuted }
        Txt { id: nt; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: sec.note; width: Math.min(implicitWidth, sec.width - tt.x - tt.implicitWidth - Theme.px(16))
              horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft; font.pixelSize: Theme.fs(10); color: Theme.textFaint }
    }
    Column { id: body; width: sec.width; spacing: Theme.px(10) }
}
