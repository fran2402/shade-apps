import QtQuick
import Shade

// The plain row: a faint fill, an icon, a name with an optional line under it, and whatever the
// row controls on the right (`trailing`). `below` holds a wide control under the name instead.
Rectangle {
    id: box
    property string icon
    property color iconColor: Theme.textMuted
    property string title
    property string sub
    default property alias trailing: tail.data
    property alias below: under.data
    readonly property bool hasBelow: under.children.length > 0
    width: parent ? (parent.cell !== undefined ? parent.cell : parent.width) : 0
    implicitHeight: Math.max(Theme.px(48), col.implicitHeight + Theme.px(16))
    height: implicitHeight
    radius: Theme.rControl
    color: Theme.inner
    Column {
        id: col
        x: Theme.s3; y: Theme.px(8)
        width: box.width - Theme.s3 * 2
        spacing: Theme.px(8)
        Item {
            width: col.width
            height: Math.max(Theme.px(32), names.implicitHeight, tail.height)
            Icon { id: ic; name: box.icon; visible: box.icon.length > 0; size: Theme.px(16); color: box.iconColor; anchors.verticalCenter: parent.verticalCenter }
            Column {
                id: names
                x: box.icon.length ? ic.width + Theme.s3 : 0
                width: parent.width - x - tail.width - (tail.width > 0 ? Theme.s3 : 0)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(3)
                Txt { width: parent.width; text: box.title; elide: Text.ElideRight; color: Theme.textPrimary; font.weight: Theme.wStrong }
                Txt { width: parent.width; text: box.sub; visible: text.length > 0; wrapMode: Text.WordWrap; font.pixelSize: Theme.fs(10); color: Theme.textFaint }
            }
            Row { id: tail; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2 }
        }
        Item { id: under; width: col.width; height: childrenRect.height; visible: height > 0 }
    }
}
