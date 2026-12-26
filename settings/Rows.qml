import QtQuick
import Shade

// A list of things, one row each: an icon in a square, the name and a line, and on the right any
// of: a value, a tag, a switch, a button. model: [{ n, sub, icon, letter, right, tag, tagColor,
// tog (bool or undefined), btn, sel }]
Column {
    id: l
    property var model: []
    signal toggled(int index, bool on)
    signal pressed(int index)
    signal clicked(int index)
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Repeater {
        model: l.model
        Rectangle {
            id: r
            required property var modelData
            required property int index
            width: l.width
            height: Math.max(Theme.px(46), nm.implicitHeight + Theme.px(14))
            radius: Theme.rControl
            color: modelData.sel ? Theme.selBg : Theme.inner
            border.width: 1; border.color: modelData.sel ? Theme.primary : "transparent"
            Rectangle {
                id: sq
                x: Theme.px(10); width: Theme.px(30); height: width; radius: Theme.rControl
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.soft(Theme.textPrimary, 0.06)
                Icon { anchors.centerIn: parent; visible: !!r.modelData.icon; name: r.modelData.icon || ""; size: Theme.px(15); color: Theme.textMuted }
                Txt { anchors.centerIn: parent; visible: !r.modelData.icon; text: r.modelData.letter || ""; font.weight: Theme.wHeavy; color: Theme.textMuted }
            }
            Row {
                id: tail
                anchors.right: parent.right; anchors.rightMargin: Theme.px(10); anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Txt { visible: !!r.modelData.right; text: r.modelData.right || ""; color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                Rectangle { visible: !!r.modelData.tag; width: tg.implicitWidth + Theme.px(14); height: Theme.px(18); radius: Theme.px(2); anchors.verticalCenter: parent.verticalCenter
                    color: r.modelData.tagColor ? Theme.soft(r.modelData.tagColor, 0.85) : Theme.soft(Theme.textPrimary, 0.08)
                    Txt { id: tg; anchors.centerIn: parent; text: r.modelData.tag || ""; font.pixelSize: Theme.fs(10); font.weight: Theme.wStrong; color: r.modelData.tagColor ? Theme.primaryInk : Theme.textMuted } }
                Toggle { visible: r.modelData.tog !== undefined; on: !!r.modelData.tog; onToggled: (o) => l.toggled(r.index, o) }
                Rectangle { visible: !!r.modelData.btn; width: bl.implicitWidth + Theme.px(20); height: Theme.px(28); radius: Theme.px(3); color: bm.containsMouse ? Theme.inner : "transparent"
                    border.width: 1; border.color: Theme.line; anchors.verticalCenter: parent.verticalCenter
                    Txt { id: bl; anchors.centerIn: parent; text: Theme.cap(r.modelData.btn); font.weight: Theme.wStrong; color: Theme.textPrimary }
                    MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: l.pressed(r.index) } }
            }
            Column {
                id: nm
                x: sq.x + sq.width + Theme.px(10)
                width: tail.x - x - Theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Txt { width: parent.width; text: r.modelData.n; elide: Text.ElideRight; color: Theme.textPrimary; font.weight: Theme.wStrong }
                Txt { width: parent.width; visible: !!r.modelData.sub; text: r.modelData.sub || ""; elide: Text.ElideRight; font.pixelSize: Theme.fs(10); color: Theme.textFaint }
            }
            MouseArea { anchors.fill: nm; cursorShape: Qt.PointingHandCursor; onClicked: l.clicked(r.index) }
        }
    }
}
