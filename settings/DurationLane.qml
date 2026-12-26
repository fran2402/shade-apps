import QtQuick
import Shade
import ShadeSettings

// How long things take, shown by doing it: a small window runs across the lane and back, taking
// exactly the chosen time on the chosen curve, then rests. Under it, the stops (100 ms each); click
// or drag across them. Arrow keys step; double-click resets. Still while disabled.
Vis {
    id: d
    property int value: 4                      // tenths of a second
    property int from: 1
    property int to: 10
    property int resetTo: 4
    property var curve: [0, 0.75, 0.15, 1]
    signal moved(int v)
    signal done(int v)
    readout: value * 100 + " ms"
    typed: (n) => set(n[0] / 100, true)
    stageH: Theme.px(78)
    Accessible.role: Accessible.Slider

    function set(v, finish) { v = Math.max(from, Math.min(to, Math.round(v))); if (v !== value) { value = v; moved(v) } if (finish) done(value) }
    Keys.onLeftPressed: set(value - 1, true)
    Keys.onRightPressed: set(value + 1, true)

    Column {
        anchors.fill: parent
        spacing: Theme.px(8)
        Rectangle {
            id: lane
            width: parent.width; height: Theme.px(36)
            radius: Theme.rControl
            color: Qt.rgba(0, 0, 0, 0.16)
            border.width: 1; border.color: Theme.line
            clip: true
            Rectangle {
                id: chip
                width: Theme.px(34); height: Theme.px(22)
                anchors.verticalCenter: parent.verticalCenter
                x: Theme.px(7)
                radius: Theme.px(4)
                color: Theme.panelSolid
                border.width: 1; border.color: Theme.tertiary
                Row { x: Theme.px(4); y: Theme.px(4); spacing: Theme.px(2)
                    Repeater { model: 3; Rectangle { width: Theme.px(3); height: width; radius: width / 2; color: Theme.tertiary; opacity: 0.7 } } }
            }
            Connections { target: d; function onValueChanged() { if (run.running) run.restart() } function onCurveChanged() { if (run.running) run.restart() } }
            SequentialAnimation {
                id: run
                running: d.enabled && d.visible && lane.width > 0
                loops: Animation.Infinite
                onRunningChanged: if (!running) chip.x = Theme.px(7)
                NumberAnimation { target: chip; property: "x"; from: Theme.px(7); to: lane.width - chip.width - Theme.px(7); duration: d.value * 100
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: [d.curve[0], d.curve[1], d.curve[2], d.curve[3], 1, 1] }
                PauseAnimation { duration: 700 }
                NumberAnimation { target: chip; property: "x"; to: Theme.px(7); duration: d.value * 100
                                  easing.type: Easing.BezierSpline; easing.bezierCurve: [d.curve[0], d.curve[1], d.curve[2], d.curve[3], 1, 1] }
                PauseAnimation { duration: 700 }
            }
        }
        Item {
            id: stops
            width: parent.width; height: Theme.px(26)
            readonly property int n: d.to - d.from + 1
            function sx(i) { return Theme.px(8) + (width - Theme.px(16)) * i / (n - 1) }
            Rectangle { x: stops.sx(0); width: stops.sx(stops.n - 1) - x; y: Theme.px(6); height: Math.max(1, Theme.px(2)); radius: 1; color: Qt.rgba(1, 1, 1, 0.10) }
            Rectangle { x: stops.sx(0); width: stops.sx(d.value - d.from) - x; y: Theme.px(6); height: Math.max(1, Theme.px(2)); radius: 1; color: Theme.tertiary }
            Repeater {
                model: stops.n
                delegate: Rectangle {
                    required property int index
                    readonly property bool here: index === d.value - d.from
                    width: here ? Theme.px(13) : Theme.px(6); height: width; radius: width / 2
                    x: stops.sx(index) - width / 2; y: Theme.px(7) - height / 2
                    color: here ? Theme.tertiary : index < d.value - d.from ? Theme.tertiary : Qt.rgba(1, 1, 1, 0.22)
                    border.width: here ? Math.max(2, Theme.px(2)) : 0
                    border.color: sm.pressed || d.activeFocus ? Theme.primary : Theme.textPrimary
                }
            }
            Txt { x: stops.sx(0) - Theme.px(4); y: Theme.px(14); text: "quick"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
            Txt { x: stops.sx(stops.n - 1) - width + Theme.px(4); y: Theme.px(14); text: "slow"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
            MouseArea {
                id: sm
                anchors.fill: parent
                anchors.topMargin: -Theme.px(4)
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function at(m) { return d.from + Math.round((m.x - Theme.px(8)) / (stops.width - Theme.px(16)) * (stops.n - 1)) }
                onPressed: (m) => { d.forceActiveFocus(); d.set(at(m), false) }
                onPositionChanged: (m) => { if (pressed) d.set(at(m), false) }
                onReleased: d.done(d.value)
                onDoubleClicked: d.set(d.resetTo, true)
            }
        }
    }
}
