import QtQuick
import QtQuick.Effects
import Shade
import ShadeSettings

// Where the window's shadow falls: drag the shadow (or anywhere on the pad) and it follows,
// twice its real offset so a pixel is visible; the window stays put. The shadow is drawn with the
// size, falloff and color it has. Double-click puts it back under the window; arrow keys nudge it.
Vis {
    id: s
    property point value: Qt.point(0, 0)
    property real limit: 20
    property real size: 4                // the shadow's range, px
    property real power: 3               // Hyprland's render_power: higher = a harder edge
    property color tint: "#ee1a1a1a"
    property string image                // the wallpaper it falls on; empty: the plain ground
    signal done(point v)
    sub: "drag the shadow"
    readout: value.x === 0 && value.y === 0 ? "centered" : "→ " + value.x + "  ↓ " + value.y
    typed: (n) => set(n[0], n.length > 1 ? n[1] : value.y, true)
    stageH: Theme.px(128)
    Accessible.role: Accessible.Slider

    readonly property real k: 2
    function set(x, y, finish) {
        x = Math.max(-limit, Math.min(limit, Math.round(x))); y = Math.max(-limit, Math.min(limit, Math.round(y)));
        if (x !== value.x || y !== value.y) value = Qt.point(x, y);
        if (finish) done(value);
    }
    Keys.onLeftPressed: set(value.x - 1, value.y, true)
    Keys.onRightPressed: set(value.x + 1, value.y, true)
    Keys.onUpPressed: set(value.x, value.y - 1, true)
    Keys.onDownPressed: set(value.x, value.y + 1, true)

    Item {
        id: st
        anchors.fill: parent
        clip: true
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: padMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
        readonly property real cx: width / 2
        readonly property real cy: height / 2
        // what it falls on
        Image {
            anchors.fill: parent
            source: s.image.length ? "file://" + s.image : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 640
            asynchronous: true
            opacity: 0.85
        }
        // the ± limit, as a faint frame, and the centre cross
        Rectangle {
            width: (s.limit * 2) * s.k + win.width; height: (s.limit * 2) * s.k + win.height
            anchors.centerIn: parent
            color: "transparent"; radius: Theme.rControl
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
        }
        Rectangle { x: st.cx; y: 0; width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.05) }
        Rectangle { x: 0; y: st.cy; width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.05) }

        RectangularShadow {
            anchors.fill: win
            anchors.horizontalCenterOffset: s.value.x * s.k
            anchors.verticalCenterOffset: s.value.y * s.k
            radius: win.radius
            blur: Math.max(1, s.size * s.k) * (1.6 - Math.min(4, s.power) * 0.25)
            spread: s.size * 0.25 * (Math.min(4, s.power) - 1)
            color: Qt.rgba(s.tint.r, s.tint.g, s.tint.b, Math.max(0.35, s.tint.a))
        }
        // where the shadow sits, outlined, for shadows too faint to see
        Rectangle {
            anchors.centerIn: win
            anchors.horizontalCenterOffset: s.value.x * s.k
            anchors.verticalCenterOffset: s.value.y * s.k
            width: win.width; height: win.height; radius: win.radius
            color: "transparent"
            border.width: 1; border.color: Qt.rgba(1, 1, 1, ma.pressed ? 0.45 : 0.18)
        }
        // the window
        Rectangle {
            id: win
            width: Theme.px(92); height: Theme.px(62)
            anchors.centerIn: parent
            radius: Theme.rControl
            color: Theme.panelSolid
            border.width: 1; border.color: Theme.line
            Row { x: Theme.px(8); y: Theme.px(7); spacing: Theme.px(4)
                Repeater { model: 3; Rectangle { width: Theme.px(5); height: width; radius: width / 2; color: Qt.rgba(1, 1, 1, 0.18) } } }
            Rectangle { x: Theme.px(8); y: Theme.px(22); width: parent.width * 0.6; height: Theme.px(4); radius: 2; color: Qt.rgba(1, 1, 1, 0.12) }
            Rectangle { x: Theme.px(8); y: Theme.px(31); width: parent.width * 0.4; height: Theme.px(4); radius: 2; color: Qt.rgba(1, 1, 1, 0.08) }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            preventStealing: true
            property point grab
            property point start
            onPressed: (m) => { s.forceActiveFocus(); grab = Qt.point(m.x, m.y); start = s.value }
            onPositionChanged: (m) => { if (pressed) s.set(start.x + (m.x - grab.x) / s.k, start.y + (m.y - grab.y) / s.k, false) }
            onReleased: s.done(s.value)
            onDoubleClicked: s.set(0, 0, true)
        }
    }
    Item {
        id: padMask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: Theme.rControl; color: "black" }
    }
}
