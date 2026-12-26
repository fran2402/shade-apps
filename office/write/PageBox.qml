import QtQuick
import Shade
import ShadeOffice

// The page in small: its margins are pulled with the mouse, or typed at the side they are on.
Item {
    id: b
    required property var app
    required property var s                 // the section
    required property var len               // points as they are read
    required property real unit             // points in one of the units typed
    property var live: null                 // the margins while one is pulled
    readonly property var m: live || ({ top: Math.abs(s.marginTop || 0), bottom: Math.abs(s.marginBottom || 0), left: s.marginLeft || 0, right: s.marginRight || 0 })
    readonly property real k: Math.min((width - 2 * side) / s.pageW, Theme.px(168) / Math.max(s.pageH, s.pageW))
    readonly property real side: Theme.px(62)
    width: parent ? parent.width : 0
    height: Math.round(s.pageH * k) + 2 * Theme.px(28)
    function put(key, pt, last) {
        const across = key === "left" || key === "right", other = across ? (key === "left" ? m.right : m.left) : (key === "top" ? m.bottom : m.top);
        const v = Math.max(0, Math.min((across ? s.pageW : s.pageH) - other - 72, pt));
        live = Object.assign({}, m, { [key]: v });
        app.live("layout.margins", { [key]: v }, last);
        if (last) rest.restart();
    }
    // (until what was asked for is there)
    Timer { id: rest; interval: 250; onTriggered: b.live = null }
    Rectangle {
        id: sheet
        x: Math.round((b.width - width) / 2); y: Theme.px(28)
        width: Math.round(b.s.pageW * b.k); height: Math.round(b.s.pageH * b.k)
        color: Theme.soft(Theme.textPrimary, 0.09)
        border.width: 1
        border.color: Theme.soft(Theme.textPrimary, 0.3)
        Rectangle {
            id: area
            x: b.m.left * b.k; y: b.m.top * b.k
            width: Math.max(2, parent.width - x - b.m.right * b.k); height: Math.max(2, parent.height - y - b.m.bottom * b.k)
            color: "transparent"
            clip: true
            Row {
                anchors.fill: parent
                spacing: Theme.px(5)
                Repeater {
                    model: b.s.columns ? b.s.columns.count : 1
                    delegate: Column {
                        readonly property int n: b.s.columns ? b.s.columns.count : 1
                        width: (area.width - (n - 1) * Theme.px(5)) / n
                        spacing: Theme.px(5)
                        Repeater { model: 40; delegate: Rectangle { required property int index; width: parent.width * (index % 7 === 6 ? 0.55 : 1); height: Theme.px(2); color: Theme.soft(Theme.textFaint, 0.5) } }
                    }
                }
            }
        }
        component Edge: Item {
            id: e
            property string key
            readonly property bool across: key === "left" || key === "right"
            readonly property bool at: hand.containsMouse || hand.pressed
            readonly property real place: key === "left" || key === "top" ? b.m[key] * b.k : (across ? sheet.width : sheet.height) - b.m[key] * b.k
            x: across ? place - width / 2 : 0
            y: across ? 0 : place - height / 2
            width: across ? Theme.px(13) : sheet.width
            height: across ? sheet.height : Theme.px(13)
            Rectangle { anchors.centerIn: parent; width: e.across ? (e.at ? 2 : 1) : parent.width; height: e.across ? parent.height : (e.at ? 2 : 1); color: e.at ? Theme.primary : Theme.soft(Theme.primary, 0.55) }
            MouseArea {
                id: hand
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: e.across ? Qt.SizeHorCursor : Qt.SizeVerCursor
                function pull(m, last) {
                    const q = mapToItem(sheet, m.x, m.y), pt = (e.across ? q.x : q.y) / b.k, step = b.unit / 10;
                    b.put(e.key, Math.round((e.key === "left" || e.key === "top" ? pt : (e.across ? b.s.pageW : b.s.pageH) - pt) / step) * step, last);
                }
                onPositionChanged: (m) => { if (pressed) pull(m, false) }
                onReleased: (m) => { if (b.live) pull(m, true) }
            }
        }
        Edge { key: "left" }
        Edge { key: "right" }
        Edge { key: "top" }
        Edge { key: "bottom" }
    }
    component Size: ValueBox {
        property string key
        name: key + " margin"
        size: Theme.fsSmall
        width: Theme.px(58)
        text: b.len(b.m[key])
        onTyped: (n) => { if (n.length) b.put(key, n[0] * b.unit, true) }
    }
    Size { key: "top"; x: (b.width - width) / 2; y: 0 }
    Size { key: "bottom"; x: (b.width - width) / 2; y: b.height - height }
    Size { key: "left"; x: Math.max(0, sheet.x - width - Theme.px(6)); y: sheet.y + (sheet.height - height) / 2 }
    Size { key: "right"; x: Math.min(b.width - width, sheet.x + sheet.width + Theme.px(6)); y: sheet.y + (sheet.height - height) / 2 }
}
