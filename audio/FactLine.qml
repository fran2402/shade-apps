import QtQuick
import Shade

// A name and what it is.
Item {
    property string name
    property string value
    property color ink: Theme.textPrimary
    width: parent ? parent.width : 0
    height: Theme.px(24)
    Txt { id: n; anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(parent.name); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - n.width - Theme.s2); elide: Text.ElideMiddle; text: parent.value; textFormat: Text.PlainText; color: parent.ink; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
}
