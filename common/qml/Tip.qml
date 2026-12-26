import QtQuick
import QtQuick.Controls.Basic as T

// Hover label for icon-only controls: a small solid chip, after a short delay, over the middle of
// its target (or at `x`, `y` in it). There is one on nearly every button, so the chip and its glass
// are only made while they are to be seen: made ahead, they were most of what a panel costs.
Item {
    id: tip
    property Item target
    property string text
    readonly property bool wanted: text.length > 0 && target !== null && target.containsMouse === true
    parent: target
    width: chip.item ? chip.item.implicitWidth : 0
    height: chip.item ? chip.item.implicitHeight : 0
    x: parent ? (parent.width - width) / 2 : 0
    y: -height - 3
    onWantedChanged: { wait.stop(); chip.active = false; if (wanted) wait.start() }
    Timer { id: wait; interval: 500; onTriggered: chip.active = true }
    Loader {
        id: chip
        active: false
        sourceComponent: T.ToolTip {
            id: t
            parent: tip
            x: 0; y: 0
            visible: true
            timeout: 4000
            padding: Theme.px(6)
            text: tip.text
            font.family: Theme.font
            font.pixelSize: Theme.fsCaption
            font.weight: Theme.wBody
            font.styleName: ""
            contentItem: Text { text: t.text; font: t.font; color: Theme.textPrimary }
            background: Frost { follow: t; radius: Theme.rControl }
        }
    }
}
