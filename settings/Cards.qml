import QtQuick
import Shade

// Big choices in a grid: a sample, an icon or a drawing on top, the name, a line under it.
// model: [{ n, sub, icon, font, on }]; `art` draws something per card (gets modelData).
Grid {
    id: g
    property var model: []
    property int cols: 2
    property Component art: null
    signal picked(int index)
    width: parent ? parent.width : 0
    columns: cols
    spacing: Theme.px(8)
    Repeater {
        model: g.model
        Rectangle {
            id: card
            required property var modelData
            required property int index
            width: (g.width - g.spacing * (g.cols - 1)) / g.cols
            height: inner.implicitHeight + Theme.px(20)
            radius: Theme.rControl
            color: modelData.on ? Theme.selBg : ma.containsMouse ? Theme.soft(Theme.textPrimary, 0.06) : Theme.inner
            border.width: 1; border.color: modelData.on ? Theme.primary : "transparent"
            Column {
                id: inner
                x: Theme.s3; y: Theme.px(10); width: card.width - Theme.s3 * 2
                spacing: Theme.px(6)
                Loader { active: g.art !== null; sourceComponent: g.art; width: inner.width; property var modelData: card.modelData; visible: active }
                Txt { visible: !!card.modelData.font; text: "Aa 0O 1lI"; font.family: card.modelData.font || Theme.font; font.pixelSize: Theme.fs(22); color: Theme.textPrimary; width: inner.width; elide: Text.ElideRight }
                Icon { visible: !!card.modelData.icon; name: card.modelData.icon || ""; size: Theme.px(20); color: card.modelData.on ? Theme.primary : Theme.textMuted }
                Txt { text: card.modelData.font ? card.modelData.n : Theme.cap(card.modelData.n); width: inner.width; elide: Text.ElideRight; color: Theme.textPrimary; font.weight: Theme.wStrong }
                Txt { visible: !!card.modelData.sub; text: card.modelData.sub || ""; width: inner.width; elide: Text.ElideRight; font.pixelSize: Theme.fs(10); color: Theme.textFaint }
            }
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: g.picked(card.index) }
        }
    }
}
