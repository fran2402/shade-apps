import QtQuick
import Shade

// Formats side by side as empty pages, each in its own proportions and all with the same area.
// Click takes one, a double click begins with it at once.
Item {
    id: s
    property var items: []                  // [{ name, sub, w, h, icon or mark: what stands in it }]
    property int current: -1
    property real tall: Theme.px(84)        // the room for the pages
    property bool one: false                // a single row: what has no place in it is left out
    property string removeTip               // when they can be taken away
    signal picked(int index)
    signal chosen(int index)
    signal removed(int index)
    readonly property int n: Math.max(1, Math.floor(width / Theme.px(112)))
    readonly property int shown: one ? Math.min(n, items.length) : items.length
    readonly property real cell: Math.min(Theme.px(168), width / Math.min(n, Math.max(1, one ? shown : n)))
    readonly property real rowH: tall + Theme.px(54)
    height: Math.ceil(shown / n) * rowH
    Repeater {
        model: s.shown
        delegate: Item {
            id: f
            required property int index
            readonly property var m: s.items[index] || ({ name: "", sub: "", w: 1, h: 1 })
            readonly property bool on: s.current === index
            readonly property bool lit: area.containsMouse || kt.activeFocus
            readonly property real k: Math.min(Math.sqrt(s.tall * s.tall * 0.5 / (m.w * m.h)), (s.tall - Theme.px(6)) / m.h, (width - Theme.px(18)) / m.w)
            x: index % s.n * s.cell; y: Math.floor(index / s.n) * s.rowH
            width: s.cell; height: s.rowH
            Accessible.role: Accessible.RadioButton
            Accessible.name: m.name + ", " + m.sub
            Accessible.checked: on
            Accessible.onPressAction: s.picked(index)
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: s.tall - height
                width: Math.max(Theme.px(6), Math.round(f.m.w * f.k)); height: Math.max(Theme.px(6), Math.round(f.m.h * f.k))
                radius: Theme.px(3)
                color: f.on ? Theme.primary : Theme.soft(Theme.textPrimary, f.lit ? 0.14 : 0.05)
                border.width: f.on ? 0 : Theme.px(1.5); border.color: f.lit ? Theme.textPrimary : Theme.textFaint
                Behavior on color { ColorAnimation { duration: Theme.motionMs } }
                readonly property color ink: f.on ? Theme.primaryInk : f.lit ? Theme.textPrimary : Theme.textMuted
                Icon { visible: !!f.m.icon && parent.height > Theme.px(24); anchors.centerIn: parent; name: f.m.icon || ""; size: Theme.px(18); color: parent.ink }
                Txt { visible: !!f.m.mark; anchors.centerIn: parent; text: f.m.mark || ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy; color: parent.ink }
            }
            Txt { x: Theme.px(3); width: parent.width - 2 * x; y: s.tall + Theme.px(9); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: f.m.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; color: f.on || f.lit ? Theme.textPrimary : Theme.textBody }
            Txt { x: Theme.px(3); width: parent.width - 2 * x; y: s.tall + Theme.px(26); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: f.m.sub; textFormat: Text.PlainText; font.pixelSize: Theme.fsCaption; color: Theme.textMuted }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.picked(f.index); onDoubleClicked: s.chosen(f.index) }
            KeyTarget { id: kt; anchors.bottomMargin: Theme.px(6); onGo: s.picked(f.index) }
            SmallButton { visible: s.removeTip.length > 0 && (f.lit || rh.hovered); anchors.right: parent.right; anchors.rightMargin: Theme.px(4); icon: "trash"; tip: s.removeTip; onClicked: s.removed(f.index); HoverHandler { id: rh } }
        }
    }
}
