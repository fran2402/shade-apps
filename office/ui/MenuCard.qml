import QtQuick
import Shade

// What can be done with what was right-clicked. show(item, x, y, [{ text, icon, key, enabled, run }, null …]):
// null is a hairline. The chosen one runs after the card is gone.
Popup {
    id: m
    property var entries: []
    property int current: -1               // where the keyboard is
    signal gone()
    function show(item, px, py, list) {
        entries = list.filter((e, i) => e !== undefined);
        const q = item.mapToItem(parent, px, py);
        current = -1;
        x = q.x; y = q.y;
        open();
    }
    width: Theme.px(236)
    padding: Theme.px(5)
    background: Frost { follow: m; deep: true }
    onClosed: gone()
    function step(by) { for (let n = current + by, i = 0; i < entries.length; i++, n += by) { n = (n + entries.length) % entries.length; if (entries[n] && entries[n].enabled !== false) { current = n; return } } }
    contentItem: Column {
        focus: true
        Keys.onUpPressed: { if (m.current < 0) m.current = 0; m.step(-1) }
        Keys.onDownPressed: m.step(1)
        Keys.onReturnPressed: rows.pick()
        Keys.onEnterPressed: rows.pick()
        Keys.onSpacePressed: rows.pick()
        Repeater {
            id: rows
            function pick() { if (m.current >= 0) itemAt(m.current).go() }
            model: m.entries
            delegate: Item {
                id: e
                required property var modelData
                required property int index
                readonly property bool line: modelData === null
                width: parent ? parent.width : 0
                height: line ? Theme.px(9) : Theme.px(28)
                enabled: !line && modelData.enabled !== false
                opacity: enabled || line ? 1 : 0.4
                Accessible.role: line ? Accessible.Separator : Accessible.MenuItem
                Accessible.name: line ? "" : Theme.cap(modelData.text)
                Accessible.onPressAction: e.go()
                function go() { m.close(); modelData.run() }
                Rectangle { visible: e.line; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.hair }
                Rectangle { visible: !e.line; anchors.fill: parent; radius: Theme.rControl; color: a.containsMouse || m.current === e.index ? Theme.hoverBg : "transparent" }
                Icon { id: ic; visible: !e.line && !!e.modelData.icon && !e.modelData.ink; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; name: visible ? e.modelData.icon : ""; size: Theme.px(14); color: Theme.textBody }
                // a color to choose, with a ring around the one that is
                Rectangle { visible: !e.line && !!e.modelData.ink; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(14); height: width; radius: width / 2; color: visible ? e.modelData.ink : "transparent"; border.width: visible && e.modelData.on ? Theme.px(2) : 0; border.color: Theme.textPrimary }
                Txt { visible: !e.line; x: Theme.px(30); width: parent.width - x - key.width - Theme.px(12); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: e.line ? "" : e.modelData.raw ? e.modelData.text : Theme.cap(e.modelData.text); font.pixelSize: Theme.fsSmall; font.weight: !e.line && e.modelData.raw ? Theme.wHeavy : Theme.wStrong }
                Txt { id: key; anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: e.line ? "" : e.modelData.key || ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                MouseArea { id: a; anchors.fill: parent; enabled: !e.line; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: e.go() }
            }
        }
    }
}
