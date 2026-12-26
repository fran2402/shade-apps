import QtQuick
import Shade
import ShadeOffice

// The colors of a gradient on a bar: click it for one more, drag one along it, or far off it to take it
// away. stops: [[where 0…1, "#rrggbb", …], …]; changed(stops, last).
Column {
    id: r
    required property var app
    property var stops: []
    signal changed(var stops, bool last)
    property int at: 0
    property var held: null                 // while one is dragged: as they are now
    readonly property var now: held || Array.from(stops || []).map(s => Array.from(s))
    readonly property int n: now.length
    readonly property int hand: Math.max(0, Math.min(at, n - 1))
    width: parent ? parent.width : 0
    spacing: Theme.px(5)
    function mix(t) {
        const l = now, i = l.findIndex(s => s[0] >= t);
        if (i <= 0) return String(l.length ? l[i < 0 ? l.length - 1 : 0][1] : "#808080");
        const a = l[i - 1], b = l[i], f = b[0] > a[0] ? (t - a[0]) / (b[0] - a[0]) : 0, x = Qt.color(a[1]), y = Qt.color(b[1]);
        return String(Qt.rgba(x.r + (y.r - x.r) * f, x.g + (y.g - x.g) * f, x.b + (y.b - x.b) * f, 1));
    }
    function addStop(t) { const l = now.map(s => s.slice()), s = n ? now[0].slice() : [0, ""]; s[0] = t; s[1] = mix(t); if (s.length > 2) s[2] = 1; l.push(s); l.sort((a, b) => a[0] - b[0]); at = l.indexOf(s); changed(l, true) }
    function drop(i) { if (n < 3) return; const l = now.map(s => s.slice()); l.splice(i, 1); at = Math.max(0, i - 1); changed(l, true) }
    function place(i, t, last) { const l = now.map(s => s.slice()), s = l[i]; s[0] = Math.max(0, Math.min(1, t)); l.sort((a, b) => a[0] - b[0]); at = l.indexOf(s); held = last ? null : l; changed(l, last) }
    function tint(i, c, last) { const l = now.map(s => s.slice()); l[i][1] = c; changed(l, last) }

    Item {
        width: r.width; height: Theme.px(44)
        Canvas {
            id: bar
            x: Theme.px(7); width: parent.width - 2 * x; height: Theme.px(24)
            readonly property string dep: JSON.stringify(r.now) + width
            onDepChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"), g = c.createLinearGradient(0, 0, width, 0);
                c.reset();
                for (const s of r.now) g.addColorStop(Math.max(0, Math.min(1, s[0])), s[1] || "#000000");
                c.fillStyle = g;
                c.fillRect(0, 0, width, height);
            }
            Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.hair }
            MouseArea { id: free; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; hoverEnabled: true; onClicked: (m) => r.addStop(m.x / width) }
            Tip { target: free; text: "Click to add a color stop" }
        }
        Repeater {
            model: r.n
            delegate: Item {
                id: grip
                required property int index
                readonly property var s: r.now[index] || [0, "#000000"]
                readonly property bool on: index === r.hand
                x: bar.x + s[0] * bar.width - width / 2; y: Theme.px(22)
                width: Theme.px(16); height: Theme.px(20)
                z: on ? 1 : 0
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: "Color stop at " + Math.round(s[0] * 100) + "%"
                onActiveFocusChanged: if (activeFocus) r.at = index
                Keys.onPressed: (e) => {
                    const d = e.modifiers & Qt.ShiftModifier ? 0.1 : 0.01;
                    if (e.key === Qt.Key_Left) r.place(index, s[0] - d, true); else if (e.key === Qt.Key_Right) r.place(index, s[0] + d, true);
                    else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) r.drop(index);
                    else return;
                    e.accepted = true;
                }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: Theme.px(4); width: Theme.px(14); height: width; radius: Theme.px(3); color: grip.s[1] || "#000000"; border.width: Theme.px(2); border.color: grip.on || grip.activeFocus ? Theme.primary : Theme.textPrimary }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 1; height: Theme.px(5); color: Theme.textPrimary }
            }
        }
        // (one area for all of them: they change places while they are dragged)
        MouseArea {
            id: drag
            y: Theme.px(22); width: parent.width; height: Theme.px(22)
            preventStealing: true
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            property bool off: false
            property bool moved: false
            function near(x) { let b = -1, d = Theme.px(12); r.now.forEach((s, i) => { const e = Math.abs(bar.x + s[0] * bar.width - x); if (e < d) { d = e; b = i } }); return b }
            onPressed: (m) => { const i = near(m.x); if (i < 0) { m.accepted = false; return } r.at = i; moved = off = false }
            onPositionChanged: (m) => {
                if (!pressed) return;
                off = r.n > 2 && Math.abs(m.y - height / 2) > Theme.px(40);
                const t = Math.max(0, Math.min(1, (m.x - bar.x) / bar.width));
                if (moved || Math.abs(t - r.now[r.hand][0]) * bar.width > Theme.px(2)) { moved = true; r.place(r.hand, Math.round(t * 1000) / 1000, false) }
            }
            onReleased: { const i = r.hand; if (off) { r.held = null; r.drop(i) } else if (moved) r.place(i, r.now[i][0], true); off = false }
            onDoubleClicked: (m) => { const i = near(m.x); if (i >= 0) { r.at = i; one.open() } }
        }
    }
    ColorLine { id: one; app: r.app; name: r.n ? "Stop " + (r.hand + 1) + " of " + r.n : "color"; current: r.n ? String(r.now[r.hand][1] || "") : ""; onPicked: (v, last) => r.tint(r.hand, v, last) }
    Item {
        width: r.width; height: Theme.px(26)
        NumBox { width: parent.width - tools.width - Theme.s2; name: "Location, %"; value: r.n ? String(Math.round(r.now[r.hand][0] * 100)) : ""; onTyped: (v) => r.place(r.hand, v / 100, true) }
        Row {
            id: tools
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            SmallButton { icon: "swap"; tip: "Reverse"; enabled: r.n > 1; onClicked: r.changed(r.now.map(s => { const c = s.slice(); c[0] = 1 - c[0]; return c }).reverse(), true) }
            SmallButton { icon: "plus"; tip: "Add Stop"; enabled: r.n > 1; onClicked: { const i = r.hand, l = r.now; r.addStop(i + 1 < l.length ? (l[i][0] + l[i + 1][0]) / 2 : (l[i][0] + l[i - 1][0]) / 2) } }
            SmallButton { icon: "trash"; tip: "Delete Stop"; enabled: r.n > 2; onClicked: r.drop(r.hand) }
        }
    }
}
