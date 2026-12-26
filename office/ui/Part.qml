import QtQuick
import Shade

// A part of a side panel: its name, what belongs in it, a hairline over every one but the first.
// `fold`: what is wanted now and then: closed until its name is clicked, and left as it was.
Column {
    id: p
    property string icon
    property string text
    property string context
    property bool fold: false
    property string key: text               // what its being open is kept under
    property bool open: !fold || Store.flag("office/open/" + key, false)
    property alias tools: head.trailing     // small buttons at the right of the name
    default property alias content: body.data
    property bool nested: false             // stands in a group of its own, under others
    readonly property bool first: {
        if (!parent || nested) return !parent;
        for (const c of parent.children) { if (c === p) return true; if (c.visible && c.height > 0) return false }
        return true;
    }
    function toggle() { open = !open; Store.setValue("office/open/" + key, open) }
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Rectangle { visible: !p.first; width: parent.width; height: 1; color: Theme.line }
    Item {
        width: parent.width
        height: Theme.px(26)
        Accessible.role: p.fold ? Accessible.Button : Accessible.Heading
        Accessible.name: Theme.cap(p.text)
        Accessible.onPressAction: if (p.fold) p.toggle()
        Rectangle { visible: p.fold && area.containsMouse; anchors.fill: parent; anchors.leftMargin: -Theme.px(4); anchors.rightMargin: -Theme.px(4); radius: Theme.rControl; color: Theme.inner }
        MouseArea { id: area; anchors.fill: parent; enabled: p.fold; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: p.toggle() }
        Section { id: head; width: parent.width - (p.fold ? Theme.px(20) : 0); height: parent.height; icon: p.icon; text: p.text; context: p.context }
        Icon { visible: p.fold; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(12); color: Theme.textFaint; rotation: p.open ? 180 : 0; Behavior on rotation { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } } }
        KeyTarget { enabled: p.fold; onGo: p.toggle() }
    }
    Column { id: body; visible: p.open; width: parent.width; spacing: Theme.px(6) }
}
