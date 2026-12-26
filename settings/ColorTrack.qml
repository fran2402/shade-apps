import QtQuick
import Shade
import ShadeSettings

// A slider whose track is the color range it moves through (hue, saturation, lightness, opacity).
Column {
    id: tr
    property string label
    property string text
    property real value: 0          // 0..1
    property var stops: []
    property color knob: "white"
    property bool checker: false
    signal moved(real v)
    signal released()
    property real most: 100         // what the number in `text` is at the end of the track
    spacing: Theme.px(4)
    Item {
        width: parent.width; height: Theme.px(20)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: tr.label; font.pixelSize: Theme.fsCaption; color: Theme.textBody }
        ValueBox { anchors.right: parent.right; height: parent.height; text: tr.text; name: tr.label
                   onTyped: (n) => { if (!n.length) return; tr.moved(Math.max(0, Math.min(1, n[0] / tr.most))); tr.released() } }
    }
    Item {
        width: parent.width; height: Theme.px(20)
        Checker { visible: tr.checker; x: 0; y: Theme.px(4); width: parent.width; height: Theme.px(12); radius: Theme.px(6) }
        Rectangle {
            y: Theme.px(4); width: parent.width; height: Theme.px(12); radius: Theme.px(6)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                stops: tr.stops.map((c, i) => grad.createObject(tr, { position: tr.stops.length > 1 ? i / (tr.stops.length - 1) : 0, color: c }))
            }
        }
        Rectangle {
            x: tr.value * (parent.width) - width / 2; width: Theme.px(10); height: parent.height; radius: Theme.px(2)
            color: tr.knob; border.width: 2; border.color: "#d7dae0"
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor; preventStealing: true
            function at(x) { return Math.max(0, Math.min(1, x / width)) }
            onPressed: (m) => tr.moved(at(m.x))
            onPositionChanged: (m) => { if (pressed) tr.moved(at(m.x)) }
            onReleased: tr.released()
        }
    }
    Component { id: grad; GradientStop {} }
}
