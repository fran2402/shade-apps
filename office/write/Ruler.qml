import QtQuick
import Shade

// The page's width in inches or centimeters over it, with its margins (dragged) and the paragraph's
// own indents (the small marks under them).
Item {
    id: r
    required property var app
    required property var paper
    property real scrollX: 0
    height: Theme.px(18)
    readonly property var s: office.state.section || null
    readonly property var look: app.look
    readonly property real w: s ? s.pageW : 612
    readonly property real x0: Math.round(paper.mid - w * paper.zoom / 2) - scrollX
    readonly property bool metric: Qt.locale().measurementSystem === Locale.MetricSystem
    readonly property real unit: metric ? 72 / 2.54 : 72
    property var live: null         // { left, right } while dragged
    readonly property real leftM: live ? live.left : s ? s.marginLeft : 72
    readonly property real rightM: live ? live.right : s ? s.marginRight : 72
    Item {
        x: r.x0
        width: r.w * r.paper.zoom
        height: parent.height
        clip: true
        Rectangle { x: r.leftM * r.paper.zoom; width: parent.width - x - r.rightM * r.paper.zoom; height: Theme.px(9); y: Theme.px(4); color: Qt.rgba(1, 1, 1, 0.05) }
        Repeater {
            model: Math.ceil(r.w / r.unit * 2)
            delegate: Rectangle { required property int index; x: index * r.unit / 2 * r.paper.zoom; anchors.verticalCenter: parent.verticalCenter; width: 1; height: index % 2 ? Theme.px(4) : Theme.px(9); color: Theme.soft(Theme.textFaint, 0.55) }
        }
    }
    component Margin: Rectangle {
        id: m
        property bool atLeft: true
        width: Theme.px(7); height: Theme.px(8)
        y: Theme.px(5)
        radius: 1
        color: area.containsMouse || area.pressed ? Qt.lighter(Theme.primary, 1.15) : Theme.primary
        x: r.x0 + (atLeft ? r.leftM : r.w - r.rightM) * r.paper.zoom - width / 2
        MouseArea {
            id: area
            anchors.fill: parent; anchors.margins: -Theme.px(5)
            hoverEnabled: true
            cursorShape: Qt.SizeHorCursor
            onPositionChanged: (e) => {
                if (!pressed) return;
                const at = (mapToItem(r, e.x, e.y).x - r.x0) / r.paper.zoom, step = r.unit / 8;
                const v = Math.max(0, Math.min(r.w - 72 - (m.atLeft ? r.rightM : r.leftM), Math.round((m.atLeft ? at : r.w - at) / step) * step));
                r.live = m.atLeft ? { left: v, right: r.rightM } : { left: r.leftM, right: v };
            }
            onReleased: if (r.live) r.app.run("layout.margins", m.atLeft ? { left: r.live.left } : { right: r.live.right }, () => r.live = null)
        }
    }
    Rectangle { visible: !!r.look.left || !!r.look.first; x: r.x0 + (r.leftM + (r.look.left || 0) + (r.look.first || 0)) * r.paper.zoom - width / 2; y: Theme.px(1); width: Theme.px(5); height: Theme.px(3); color: Theme.textMuted }
    Rectangle { visible: !!r.look.left; x: r.x0 + (r.leftM + (r.look.left || 0)) * r.paper.zoom - width / 2; y: Theme.px(14); width: Theme.px(5); height: Theme.px(3); color: Theme.textMuted }
    Rectangle { visible: !!r.look.right; x: r.x0 + (r.w - r.rightM - (r.look.right || 0)) * r.paper.zoom - width / 2; y: Theme.px(14); width: Theme.px(5); height: Theme.px(3); color: Theme.textMuted }
    Margin { atLeft: true; visible: r.s !== null }
    Margin { atLeft: false; visible: r.s !== null }
    // where the margin will be, down the page
    Rectangle { visible: r.live !== null; x: r.live && r.live.left !== (r.s || {}).marginLeft ? r.x0 + r.leftM * r.paper.zoom : r.x0 + (r.w - r.rightM) * r.paper.zoom; y: r.height; width: 1; height: r.paper.height; color: r.paper.mark }
}
