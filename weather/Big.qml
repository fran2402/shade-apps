import QtQuick
import Shade

// A card's main figure: the value large, its unit small beside it, a line of meaning under it.
Column {
    property string value
    property string unit
    property string sub
    property color tint: Theme.textPrimary
    spacing: Theme.px(2)
    Row {
        spacing: Theme.px(4)
        Txt { id: v; text: parent.parent.value; color: parent.parent.tint; font.pixelSize: Theme.fs(28); font.weight: Theme.wHeavy }
        Txt { text: parent.parent.unit; visible: text.length > 0; color: Theme.textMuted; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong; anchors.baseline: v.baseline }
    }
    Txt { text: parent.sub; visible: text.length > 0; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; width: parent.width; wrapMode: Text.Wrap }
}
