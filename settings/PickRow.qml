import QtQuick
import Shade
import ShadeSettings

// A choice among a few values, each drawn as what it gives (`glyph`: a Component; it reads
// `parent.v`, the value, and `parent.here`, whether it is the chosen one), standing on one line so
// their sizes compare. Click one, or drag across (picked once, on release); arrow keys step.
Vis {
    id: r
    property var values: []
    property var value
    property Component glyph
    property var format: (v) => String(v)
    signal picked(var v)
    readout: value === undefined ? "" : format(value)
    stageH: Theme.px(64)
    Accessible.role: Accessible.List

    readonly property int cur: values.indexOf(value)
    function pick(i, quiet) { i = Math.max(0, Math.min(values.length - 1, i)); if (values[i] !== value) { value = values[i]; if (!quiet) picked(value) } }
    Keys.onLeftPressed: pick((cur < 0 ? 0 : cur) - 1)
    Keys.onRightPressed: pick((cur < 0 ? 0 : cur) + 1)

    Row {
        id: row
        anchors.fill: parent
        spacing: Theme.px(4)
        readonly property real cellW: (width - spacing * (r.values.length - 1)) / Math.max(1, r.values.length)
        Repeater {
            model: r.values
            delegate: Rectangle {
                id: cell
                required property var modelData
                required property int index
                readonly property bool here: index === r.cur
                width: row.cellW; height: row.height
                radius: Theme.rControl
                color: here ? Theme.selBg : hov.hovered ? Theme.hoverBg : "transparent"
                HoverHandler { id: hov }
                Loader {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.px(8)
                    sourceComponent: r.glyph
                    property var v: cell.modelData
                    property bool here: cell.here
                }
                Rectangle {
                    visible: cell.here
                    anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - Theme.px(8), Theme.px(22)); height: Math.max(2, Theme.px(3)); radius: height / 2
                    color: Theme.primary
                }
            }
        }
    }
    MouseArea {
        anchors.fill: row
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        function at(m) { return Math.floor(m.x / (row.cellW + row.spacing)) }
        property var start
        onPressed: (m) => { r.forceActiveFocus(); start = r.value; r.pick(at(m), true) }
        onPositionChanged: (m) => { if (pressed) r.pick(at(m), true) }
        onReleased: if (r.value !== start) r.picked(r.value)
    }
}
