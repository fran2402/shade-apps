import QtQuick
import Shade

// A name with a choice at its right, lined up with the sliders above and below it.
Item {
    id: p
    property string name
    property alias options: drop.options
    property alias current: drop.current
    default property alias trailing: more.data
    signal picked(int index, var value)
    // its name is never cut: the names of a group share one width, that of the longest
    readonly property real nameW: Math.ceil(label.implicitWidth) + Theme.px(4)
    readonly property real namesW: {
        let w = Theme.px(88);
        const all = parent ? parent.children : [];
        for (let i = 0; i < all.length; i++) if (all[i].visible && all[i].nameW > w) w = all[i].nameW;
        return Math.min(w, width / 2);
    }
    implicitHeight: Theme.px(36)
    Txt {
        id: label
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(6)
        anchors.verticalCenter: parent.verticalCenter
        width: p.namesW
        text: Theme.cap(p.name)
        elide: Text.ElideRight
        color: Theme.textMuted
        font.weight: Theme.wStrong
    }
    Drop {
        id: drop
        anchors.left: label.right
        anchors.leftMargin: Theme.px(4)
        anchors.right: more.left
        anchors.rightMargin: more.visibleChildren.length ? Theme.px(4) : 0
        implicitWidth: 0
        implicitHeight: Theme.controlSm
        anchors.verticalCenter: parent.verticalCenter
        onPicked: (i, v) => p.picked(i, v)
    }
    Row { id: more; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(2) }
}
