import QtQuick
import Shade
import ShadeSettings

// Color temperature on its own colors: the strip runs from candle-warm to daylight in the light
// each temperature actually gives (a blackbody fit), with a few everyday lights marked under it.
// Drag or click; double-click resets; arrow keys step.
Vis {
    id: k
    property real value: 4000
    property real from: 2500
    property real to: 6500
    property real step: 100
    property real resetTo: 4000
    signal moved(real v)
    signal done(real v)
    readout: Math.round(value) + " K"
    typed: (n) => set(n[0], true)
    stageH: Theme.px(62)
    Accessible.role: Accessible.Slider

    // Tanner Helland's blackbody fit, kelvin → sRGB
    function light(t) {
        t = t / 100;
        const c = (x) => Math.max(0, Math.min(255, x)) / 255;
        const r = t <= 66 ? 255 : 329.698727446 * Math.pow(t - 60, -0.1332047592);
        const g = t <= 66 ? 99.4708025861 * Math.log(t) - 161.1195681661 : 288.1221695283 * Math.pow(t - 60, -0.0755148492);
        const b = t >= 66 ? 255 : t <= 19 ? 0 : 138.5177312231 * Math.log(t - 10) - 305.0447927307;
        return Qt.rgba(c(r), c(g), c(b), 1);
    }
    function frac(v) { return (v - from) / (to - from) }
    function set(v, finish) {
        v = Math.max(from, Math.min(to, Math.round(v / step) * step));
        if (v !== value) { value = v; moved(v) }
        if (finish) done(value);
    }
    Keys.onLeftPressed: set(value - step, true)
    Keys.onRightPressed: set(value + step, true)

    Item {
        id: st
        anchors.fill: parent
        readonly property real knobW: Theme.px(12)
        Rectangle {
            id: strip
            x: st.knobW / 2; width: parent.width - st.knobW
            y: Theme.px(4); height: Theme.px(28)
            radius: Theme.rControl
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: k.light(k.from) }
                GradientStop { position: 0.125; color: k.light(k.from + (k.to - k.from) * 0.125) }
                GradientStop { position: 0.25; color: k.light(k.from + (k.to - k.from) * 0.25) }
                GradientStop { position: 0.5; color: k.light(k.from + (k.to - k.from) * 0.5) }
                GradientStop { position: 0.75; color: k.light(k.from + (k.to - k.from) * 0.75) }
                GradientStop { position: 1.0; color: k.light(k.to) }
            }
            Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.35) }
        }
        // everyday lights, under the strip
        Repeater {
            model: [[2700, "bulb"], [3500, "sunrise"], [4100, "moonlight"], [5500, "noon"], [6500, "daylight"]].filter(m => m[0] >= k.from && m[0] <= k.to)
            delegate: Item {
                required property var modelData
                x: strip.x + strip.width * k.frac(modelData[0])
                y: strip.y + strip.height + Theme.px(3)
                Rectangle { x: -0.5; width: 1; height: Theme.px(4); color: Theme.textFaint }
                Txt { y: Theme.px(6); x: Math.max(-parent.x, Math.min(-width / 2, st.width - parent.x - width)); text: Theme.cap(parent.modelData[1])
                      font.pixelSize: Theme.fsMicro; color: Math.abs(k.value - parent.modelData[0]) < 200 ? Theme.textPrimary : Theme.textFaint }
            }
        }
        // the knob: the light it stands on, framed
        Rectangle {
            width: st.knobW; height: strip.height + Theme.px(8)
            x: strip.x + strip.width * k.frac(k.value) - width / 2
            y: strip.y - Theme.px(4)
            radius: width / 2
            color: k.light(k.value)
            border.width: Math.max(2, Theme.px(2)); border.color: ma.pressed || k.activeFocus ? Theme.primary : "#1e2127"
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function at(m) { return k.from + (k.to - k.from) * Math.max(0, Math.min(1, (m.x - strip.x) / strip.width)) }
            onPressed: (m) => { k.forceActiveFocus(); k.set(at(m), false) }
            onPositionChanged: (m) => { if (pressed) k.set(at(m), false) }
            onReleased: k.done(k.value)
            onDoubleClicked: k.set(k.resetTo, true)
        }
    }
}
