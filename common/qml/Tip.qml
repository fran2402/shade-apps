import QtQuick
import QtQuick.Controls.Basic as T

// Hover label for icon-only controls: a small solid chip, after a short delay.
T.ToolTip {
    id: tip
    property Item target
    parent: target
    visible: text.length > 0 && target && target.containsMouse
    delay: 500
    timeout: 4000
    padding: Theme.px(6)
    font.family: Theme.font
    font.pixelSize: Theme.fsCaption
    font.weight: Theme.wBody
    font.styleName: ""
    contentItem: Text { text: tip.text; font: tip.font; color: Theme.textPrimary }
    background: Rectangle {
        radius: Theme.rControl
        color: Theme.panelSolid
        border.width: 1
        border.color: Theme.line
    }
}
