import QtQuick
import Shade
import ShadeDevelop

// Colour grading on one wheel: a dot for each range of tones. The angle is the hue, the distance
// from the middle how much. Shift keeps the hue, double click takes it out.
Column {
    id: g
    required property var develop
    readonly property var ranges: ["shadows", "midtones", "highlights", "global"]
    property int range: 1
    readonly property string at: "grading." + ranges[range]
    function hue(i) { return develop.now["grading." + ranges[i] + ".hue"] || 0 }
    function sat(i) { return develop.now["grading." + ranges[i] + ".sat"] || 0 }
    spacing: Theme.s1

    Seg {
        id: seg
        width: parent.width
        height: Theme.controlSm
        fill: true
        model: [{ text: "shadows" }, { text: "midtones" }, { text: "highlights" }, { text: "global" }]
        onActivated: (i) => g.range = i
        Binding { target: seg; property: "currentIndex"; value: g.range }
    }
    Item {
        width: parent.width
        height: wheel.height + Theme.s3 * 2
        Canvas {
            id: wheel
            anchors.centerIn: parent
            width: Theme.px(184); height: width
            readonly property real r: width / 2
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                // wedges that overlap a little, so no seam shows
                for (let a = 0; a < 360; a += 3) {
                    c.beginPath();
                    c.moveTo(r, r);
                    c.arc(r, r, r - 1, -(a + 4) * Math.PI / 180, -a * Math.PI / 180);
                    c.closePath();
                    c.fillStyle = String(Qt.hsla(a / 360, 0.55, 0.52, 1));
                    c.fill();
                }
                const m = c.createRadialGradient(r, r, 0, r, r, r);
                m.addColorStop(0, String(Theme.solidRaised));
                m.addColorStop(1, String(Theme.soft(Theme.solidRaised, 0)));
                c.beginPath(); c.arc(r, r, r, 0, 2 * Math.PI); c.fillStyle = m; c.fill();
            }
            Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.line; antialiasing: true }
        }
        Repeater {
            model: 4
            delegate: Rectangle {
                required property int index
                readonly property bool on: index === g.range
                readonly property real a: g.hue(index) * Math.PI / 180
                readonly property real d: g.sat(index) / 100 * (wheel.r - Theme.px(3))
                z: on ? 2 : 1
                visible: on || d > 0
                width: Theme.px(on ? 22 : 18); height: width; radius: width / 2
                x: wheel.x + wheel.r + Math.cos(a) * d - width / 2
                y: wheel.y + wheel.r - Math.sin(a) * d - height / 2
                color: on ? Theme.textPrimary : Theme.solidRaised
                border.width: Theme.px(2)
                border.color: on ? Theme.primary : Theme.textMuted
                Txt {
                    anchors.centerIn: parent
                    text: ["S", "M", "H", "G"][index]
                    color: parent.on ? Theme.base : Theme.textMuted
                    font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy
                }
            }
        }
        MouseArea {
            id: ma
            anchors.fill: wheel
            preventStealing: true
            cursorShape: Qt.CrossCursor
            property bool open: false
            function put(m) {
                const dx = m.x - wheel.r, dy = wheel.r - m.y;
                if (!open) { open = true; g.develop.begin("Color grading") }
                if (!(m.modifiers & Qt.ShiftModifier))
                    g.develop.set(g.at + ".hue", Math.round((Math.atan2(dy, dx) * 180 / Math.PI + 360) % 360));
                g.develop.set(g.at + ".sat", Math.round(Math.min(1, Math.hypot(dx, dy) / (wheel.r - Theme.px(3))) * 100));
            }
            onPressed: (m) => {
                // on another range's dot: that one
                for (let i = 0; i < 4; i++) {
                    const a = g.hue(i) * Math.PI / 180, d = g.sat(i) / 100 * (wheel.r - Theme.px(3));
                    if (i !== g.range && d > 0 && Math.hypot(wheel.r + Math.cos(a) * d - m.x, wheel.r - Math.sin(a) * d - m.y) < Theme.px(10)) { g.range = i; return; }
                }
                put(m);
            }
            onPositionChanged: (m) => put(m)
            onReleased: { if (open) { open = false; g.develop.end() } }
            onDoubleClicked: g.develop.run("develop.set", { control: g.at + ".sat", value: 0 })
        }
    }
    Repeater {
        model: [["hue", "hue"], ["sat", "saturation"], ["lum", "luminance"]]
        delegate: Adjust { required property var modelData; width: g.width; develop: g.develop; control: g.at + "." + modelData[0]; name: modelData[1]; group: g.ranges[g.range]; hue: g.hue(g.range) }
    }
    Adjust { width: g.width; develop: g.develop; control: "grading.blending"; name: "blending"; group: "grading" }
    Adjust { width: g.width; develop: g.develop; control: "grading.balance"; name: "balance"; group: "grading" }
}
