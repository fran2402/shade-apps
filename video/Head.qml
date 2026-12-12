import QtQuick
import Shade

// A menu's head, as in the player's design: a small icon, the name in capitals, a close button.
Item {
    id: hd
    property string icon
    property string text
    signal close()
    width: parent ? parent.width : 0
    height: Theme.controlSm
    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Icon { name: hd.icon; size: Theme.px(14); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Txt { text: hd.text.toUpperCase(); color: Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 1; anchors.verticalCenter: parent.verticalCenter }
    }
    IconButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "x"; tip: "close"; onClicked: hd.close() }
}
