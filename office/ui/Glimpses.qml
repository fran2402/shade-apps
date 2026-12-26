import QtQuick
import Shade

// One slice of a slider's track, showing what the value there would look like (Slide's `slice`):
// size, lines, spread, wide, up, alpha, turn, thick, light. `mark`: the value the slider stands at.
Item {
    id: g
    property string looks
    property string face: Theme.font
    property var line                       // the SlideLine
    readonly property real v: parent ? parent.v : 0
    readonly property real span: line ? line.to - line.from : 1
    readonly property real part: line ? (v - line.from) / span : 0
    readonly property bool past: line ? v <= line.now : false
    readonly property color ink: past ? Theme.tertiary : Theme.textFaint
    anchors.fill: parent
    Rectangle { anchors.fill: parent; color: g.past ? Theme.soft(Theme.tertiary, 0.14) : "transparent" }
    Text {
        visible: ["size", "spread", "wide", "up", "turn"].indexOf(g.looks) >= 0
        anchors.horizontalCenter: parent.horizontalCenter
        // letters of all sizes stand on one line
        y: g.looks === "size" ? Math.round(parent.height * 0.76 - baselineOffset) : Math.round((parent.height - height) / 2 - (g.looks === "up" ? (g.part - 0.5) * parent.height * 0.5 : 0))
        rotation: g.looks === "turn" ? g.v : 0
        text: g.looks === "turn" ? "A" : g.looks === "spread" ? "ab" : "a"
        color: g.ink
        font.family: g.face
        font.pixelSize: g.looks === "size" ? Math.round(Theme.px(8) + Theme.px(17) * g.part) : Theme.px(13)
        font.letterSpacing: g.looks === "spread" ? (g.part - 0.25) * Theme.px(7) : 0
        transform: Scale { xScale: g.looks === "wide" ? 0.5 + g.part * 1.3 : 1; origin.x: width / 2 }
    }
    Column {
        visible: g.looks === "lines" || g.looks === "gap"
        anchors.centerIn: parent
        spacing: g.looks === "gap" ? 0 : Theme.px(1.5) + g.part * Theme.px(8)
        Repeater { model: g.looks === "gap" ? 0 : 3; delegate: Rectangle { required property int index; width: Math.round(g.width * 0.6); height: Theme.px(2); color: g.ink } }
        Rectangle { visible: g.looks === "gap"; width: Math.round(g.width * 0.6); height: Theme.px(4); color: g.ink }
        Item { visible: g.looks === "gap"; width: 1; height: Theme.px(1) + g.part * Theme.px(16) }
        Rectangle { visible: g.looks === "gap"; width: Math.round(g.width * 0.6); height: Theme.px(4); color: g.ink }
    }
    Rectangle { visible: g.looks === "alpha"; anchors.fill: parent; color: Theme.soft(Theme.tertiary, 0.08 + 0.92 * g.part) }
    Rectangle { visible: g.looks === "thick"; anchors.centerIn: parent; width: parent.width; height: Math.max(1, Theme.px(1) + g.part * Theme.px(17)); color: g.ink }
    Rectangle { visible: g.looks === "light"; anchors.fill: parent; color: Qt.hsla(0, 0, 0.08 + 0.84 * g.part, 1) }
}
