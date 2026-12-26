import QtQuick
import Shade

// A name and its value in one box; the value is typed over. set(number): what was typed.
Rectangle {
    id: n
    property string name
    property string value
    signal typed(real number)
    width: parent ? parent.width : 0
    height: Theme.px(26)
    radius: Theme.rControl
    color: Qt.rgba(0, 0, 0, 0.22)
    border.width: 1
    border.color: v.editing ? Theme.primary : Theme.hair
    opacity: enabled ? 1 : 0.4
    Txt { id: l; x: Theme.px(7); anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(n.name); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    ValueBox {
        id: v
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(n.width - l.width - Theme.px(8), Math.max(Theme.px(48), implicitWidth))
        height: n.height - 2
        color: "transparent"
        border.width: 0
        size: Theme.fsSmall
        text: n.value
        name: n.name
        onTyped: (nums) => { if (nums.length) n.typed(nums[0]) }
    }
    MouseArea { anchors.fill: parent; anchors.rightMargin: v.width; cursorShape: Qt.IBeamCursor; onClicked: v.open() }
    KeyTarget { enabled: !v.editing; onGo: v.open() }
}
