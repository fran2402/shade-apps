import QtQuick
import Shade

// One thing to choose: its name on the left, the control on the right, on a tile. `under`: what goes
// with it, below (a field, a second choice).
Rectangle {
    id: l
    property string text
    property string note                // quieter, after the name
    default property alias control: tail.data
    property alias under: more.data
    width: parent ? parent.width : 0
    implicitHeight: Theme.px(42) + (more.implicitHeight > 0 ? more.implicitHeight + Theme.px(7) : 0)
    radius: Theme.rControl
    color: Theme.inner
    opacity: enabled ? 1 : 0.45
    Row {
        id: head
        x: Theme.s3
        height: Theme.px(42)
        spacing: Theme.s2
        Txt { anchors.verticalCenter: parent.verticalCenter; text: l.text; color: Theme.textPrimary; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
        Txt { anchors.verticalCenter: parent.verticalCenter; visible: l.note.length > 0; text: l.note; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
    }
    Row {
        id: tail
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(6)
        height: Theme.px(42)
        spacing: Theme.s2
    }
    Column {
        id: more
        // (never hidden itself: its children would count as hidden with it, and stay so)
        x: Theme.px(6)
        y: Theme.px(42)
        width: parent.width - Theme.px(12)
        spacing: Theme.px(6)
    }
}
