import QtQuick
import Shade

// How much ink or toner is left, one row of ten cells per color, in that color.
Column {
    id: k
    property var printer: null
    readonly property var list: {
        const p = printer || {}, n = p["marker-names"] || [], l = p["marker-levels"] || [], c = p["marker-colors"] || [], t = p["marker-types"] || [], low = p["marker-low-levels"] || [];
        return n.map((name, i) => ({ name: name, level: l[i] === undefined ? -1 : l[i], color: /^#[0-9a-f]{6}/i.test(c[i] || "") ? c[i].slice(0, 7) : "", low: low[i] > 0 ? low[i] : 10, waste: /waste/i.test(t[i] || "") }))
                .filter(m => !m.waste);
    }
    spacing: Theme.px(9)
    Repeater {
        model: k.list
        delegate: Item {
            id: m
            required property var modelData
            readonly property bool low: modelData.level >= 0 && modelData.level <= modelData.low
            // black ink on a dark window would be no color at all
            readonly property color ink: !modelData.color.length ? Theme.textMuted : modelData.color.toLowerCase() === "#000000" ? Theme.textBody : modelData.color
            width: k.width
            height: Theme.px(18)
            Txt { id: label; width: Theme.px(118); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: modelData.name.replace(/\s*(ink|toner|cartridge|supply)\b.*$/i, "") || modelData.name; color: Theme.textBody; font.pixelSize: Theme.fsSmall }
            Row {
                anchors { left: label.right; right: figure.left; leftMargin: Theme.s2; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                spacing: Theme.px(3)
                Repeater {
                    model: 10
                    delegate: Rectangle {
                        required property int index
                        width: (parent.width - 9 * parent.spacing) / 10
                        height: Theme.px(10)
                        radius: Theme.px(2)
                        color: m.modelData.level > index * 10 ? m.ink : Theme.hair
                    }
                }
            }
            Txt { id: figure; width: Theme.px(52); horizontalAlignment: Text.AlignRight; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: m.modelData.level < 0 ? "unknown" : m.modelData.level + "%"; color: m.low ? Theme.orange : Theme.textPrimary; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
        }
    }
}
