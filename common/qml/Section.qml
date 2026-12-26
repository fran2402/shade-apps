import QtQuick

// A section label: duotone accent icon, CAPS label, optional context on the right.
Item {
    id: root
    property string icon
    property string text
    property string context
    property color iconColor: Theme.primary
    default property alias trailing: extra.data
    implicitHeight: Theme.px(22)
    implicitWidth: Theme.px(200)
    function others() {
        let w = 0;
        for (const c of extra.children) if (c !== ctx && c.visible) w += c.width + extra.spacing;
        return w;
    }

    Row {
        id: title
        spacing: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        Icon {
            visible: root.icon.length > 0
            name: root.icon
            weight: "duotone"
            size: Theme.px(15)
            color: root.iconColor
            anchors.verticalCenter: parent.verticalCenter
        }
        Txt {
            text: root.text.toUpperCase()
            color: Theme.textMuted
            font.pixelSize: Theme.fsSmall
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.fsSmall * 0.16
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    Row {
        id: extra
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(6)
        Txt {
            id: ctx
            visible: root.context.length > 0
            text: root.context
            // never over the title: what's left beside it (and the buttons), cut short in the middle
            width: Math.max(0, Math.min(implicitWidth, root.width - title.implicitWidth - Theme.s4 - root.others()))
            elide: Text.ElideMiddle
            color: Theme.textFaint
            font.pixelSize: Theme.fsCaption
            font.weight: Theme.wBody
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
