import QtQuick
import Shade
import ShadeSettings

// A hue shift as the circle it is: the rim shows the color the role gets at every angle (its own
// lightness and chroma, the hue turned), 0° at the top where the wallpaper puts it, clockwise
// positive. Angles past `from` / `to` stay on the rim, faint and thin. The knob sits on the chosen
// angle; the middle shows the result. Drag on the rim; double-click resets; arrow keys step.
// The wheel is left to the page.
Item {
    id: r
    property string title
    property color color: Theme.secondary     // the role as it is now, at `turned`
    property real turned: 0                    // the shift `color` was made with (the saved one)
    property real from: -180
    property real to: 180
    property real step: 5
    property real value: turned
    property real resetTo: 0
    property real size: Theme.px(132)
    signal moved(real v)
    signal done(real v)

    readonly property var lch: Col.oklch(color)
    readonly property real h0: lch[2] - turned                 // the hue at 0°
    function colorAt(deg) { return Col.fromOklch(lch[0], lch[1], h0 + deg) }
    function text(v) { v = Math.round(v); return (v > 0 ? "+" : "") + v + "°" }
    readonly property color now: colorAt(value)

    readonly property real thick: Theme.px(14)
    readonly property real radius: size / 2 - Theme.px(6) - thick / 2   // the rim's centre line

    width: size
    implicitHeight: size + Theme.px(8) + names.implicitHeight
    activeFocusOnTab: true
    Accessible.role: Accessible.Dial
    Accessible.name: title
    Accessible.description: text(value)

    function snap(deg) {
        let v = Math.round(deg / step) * step;
        v = ((v + 180) % 360 + 360) % 360 - 180;               // (-180, 180]
        if (v === -180 && to >= 180) v = 180;
        if (v < from || v > to) {                              // outside: the nearer end, around the circle
            const dist = (a, b) => { const d = Math.abs(a - b) % 360; return Math.min(d, 360 - d) };
            v = dist(v, from) <= dist(v, to) ? from : to;
        }
        return v;
    }
    function set(v, finish) { if (v !== value) { value = v; moved(v) } if (finish) done(value) }
    Keys.onLeftPressed: set(snap(value - step), true)
    Keys.onDownPressed: set(snap(value - step), true)
    Keys.onRightPressed: set(snap(value + step), true)
    Keys.onUpPressed: set(snap(value + step), true)

    Item {
        id: dial
        width: r.size; height: r.size
        anchors.horizontalCenter: parent.horizontalCenter

        Canvas {
            id: rim
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const g = getContext("2d");
                g.reset();
                const c = width / 2, half = r.step / 2;
                for (let d = -180; d < 180; d += r.step) {
                    if (d < r.from - 1e-6 || d > r.to + 1e-6) continue;
                    const a0 = (d - half - 90) * Math.PI / 180, a1 = (d + half - 90 + 0.6) * Math.PI / 180;
                    g.beginPath();
                    g.arc(c, c, r.radius, a0, a1, false);
                    g.lineWidth = r.thick;
                    g.strokeStyle = r.colorAt(d);
                    g.stroke();
                }
                // past the ends: one faint thin arc
                if (r.to - r.from < 360 - r.step) {
                    g.beginPath();
                    g.arc(c, c, r.radius, (r.to + half + 2 - 90) * Math.PI / 180, (r.from + 360 - half - 2 - 90) * Math.PI / 180, false);
                    g.lineWidth = Math.max(2, r.thick * 0.3);
                    g.lineCap = "round";
                    g.strokeStyle = Qt.rgba(1, 1, 1, 0.12);
                    g.stroke();
                }
            }
            Connections { target: r; function onLchChanged() { rim.requestPaint() } function onH0Changed() { rim.requestPaint() } }
        }
        // 0°: where the wallpaper puts it
        Rectangle {
            width: Theme.px(4); height: Theme.px(4); radius: width / 2
            x: (parent.width - width) / 2; y: Theme.px(1)
            color: Theme.textMuted
        }
        // the middle: the result
        Rectangle {
            readonly property real d: r.size - 2 * (Theme.px(6) + r.thick) - Theme.px(30)
            width: d; height: d; radius: d / 2
            anchors.centerIn: parent
            color: r.now
            border.width: 1
            border.color: Qt.rgba(0, 0, 0, 0.25)
        }
        // the knob
        Rectangle {
            readonly property real a: (r.value - 90) * Math.PI / 180
            width: r.thick + Theme.px(8); height: width; radius: width / 2
            x: r.size / 2 + r.radius * Math.cos(a) - width / 2
            y: r.size / 2 + r.radius * Math.sin(a) - height / 2
            color: r.now
            border.width: Math.max(2, Theme.px(2))
            border.color: area.pressed || r.activeFocus ? Theme.primary : Theme.textPrimary
            Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.45) }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function at(m) { return r.snap(Math.atan2(m.x - width / 2, -(m.y - height / 2)) * 180 / Math.PI) }
            onPressed: (m) => { r.forceActiveFocus(); r.set(at(m), false) }
            onPositionChanged: (m) => { if (pressed) r.set(at(m), false) }
            onReleased: r.done(r.value)
            onDoubleClicked: r.set(r.resetTo, true)
        }
        // (over the ring's own area, so that it can be clicked)
        ValueBox { anchors.centerIn: parent; color: "transparent"; ink: Col.ink(r.now); size: Theme.fs(15); text: r.text(r.value); name: r.title
                   onTyped: (n) => { if (n.length) r.set(Math.max(r.from, Math.min(r.to, Math.round(n[0]))), true) } }
    }
    Column {
        id: names
        anchors.top: dial.bottom
        anchors.topMargin: Theme.px(8)
        width: parent.width
        spacing: Theme.px(2)
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: r.title; font.weight: Theme.wStrong; elide: Text.ElideRight }
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; font.pixelSize: Theme.fsCaption; color: Theme.textFaint
              text: r.from <= -180 && r.to >= 180 ? "all the way round" : "up to " + r.to + "° either way" }
    }
}
