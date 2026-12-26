import QtQuick
import Shade
import ShadeOffice

// A freeform gradient: its points where they lie on the object, each with a color of its own. A click on
// the ground adds one, a drag moves it, Delete takes away the one in hand.
Column {
    id: r
    required property var app
    property var g: null
    property bool line: false
    readonly property var box: g && g.frame ? g.frame : [0, 0, 1, 1]
    readonly property var pts: g && g.free ? g.free.points || [] : []
    property int at: 0
    readonly property int hand: Math.max(0, Math.min(at, pts.length - 1))
    readonly property var it: pts[hand] || null
    property var held: null                 // where one is dragged to
    function put(p, last) { app.live("vec:paint.freeform.setPoint", Object.assign({ index: hand, stroke: line }, p), last) }
    width: parent ? parent.width : 0
    spacing: Theme.px(5)
    Rectangle {
        id: field
        width: parent.width
        height: Math.max(Theme.px(70), Math.min(Theme.px(180), width * r.box[3] / Math.max(1, r.box[2])))
        radius: Theme.rControl
        color: Theme.inner
        border.width: 1; border.color: field.activeFocus ? Theme.primary : Theme.hair
        activeFocusOnTab: true
        Accessible.role: Accessible.Grouping
        Accessible.name: "Freeform gradient points"
        function where(x, y) { return [r.box[0] + Math.max(0, Math.min(1, x / width)) * r.box[2], r.box[1] + Math.max(0, Math.min(1, y / height)) * r.box[3]] }
        Keys.onPressed: (e) => {
            const d = e.modifiers & Qt.ShiftModifier ? 10 : 1, to = ({ [Qt.Key_Left]: [-d, 0], [Qt.Key_Right]: [d, 0], [Qt.Key_Up]: [0, -d], [Qt.Key_Down]: [0, d] })[e.key];
            if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { if (r.pts.length > 1) r.app.vec("paint.freeform.deletePoint", { index: r.hand, stroke: r.line }) }
            else if (to && r.it) r.put({ at: [r.it.at[0] + to[0], r.it.at[1] + to[1]] }, true);
            else return;
            e.accepted = true;
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.CrossCursor; onClicked: (m) => { field.forceActiveFocus(); r.at = r.pts.length; r.app.vec("paint.freeform.addPoint", { at: field.where(m.x, m.y), stroke: r.line }) } }
        Repeater {
            model: r.pts.length
            delegate: Rectangle {
                id: dot
                required property int index
                readonly property var p: r.pts[index] || ({ at: [0, 0], color: "#808080" })
                readonly property var place: r.held && r.hand === index ? r.held : p.at
                x: (place[0] - r.box[0]) / Math.max(0.001, r.box[2]) * field.width - width / 2
                y: (place[1] - r.box[1]) / Math.max(0.001, r.box[3]) * field.height - height / 2
                width: Theme.px(18); height: width; radius: width / 2
                color: p.color
                border.width: r.hand === index ? 3 : 1.5; border.color: r.hand === index ? Theme.primary : Theme.textPrimary
                MouseArea {
                    anchors.fill: parent; anchors.margins: -Theme.px(3)
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: { field.forceActiveFocus(); r.at = dot.index }
                    onPositionChanged: (m) => { const q = mapToItem(field, m.x, m.y); r.held = field.where(q.x, q.y); r.put({ at: r.held }, false) }
                    onReleased: if (r.held) { const h = r.held; r.held = null; r.put({ at: h }, true) }
                    onCanceled: r.held = null
                }
            }
        }
    }
    ColorLine { visible: r.it !== null; app: r.app; name: "color"; current: r.it ? r.it.color : ""; onPicked: (v, last) => r.put({ color: v }, last) }
    SlideLine { visible: r.it !== null; app: r.app; name: "Opacity"; from: 0; to: 100; resetTo: 100; format: (v) => Math.round(v) + "%"; value: r.it ? Math.round((r.it.opacity === undefined ? 1 : r.it.opacity) * 100) : 100; act: (v) => ["vec:paint.freeform.setPoint", { index: r.hand, stroke: r.line, opacity: v / 100 }] }
    SlideLine { visible: r.it !== null; app: r.app; name: "Spread"; from: 0; to: 100; resetTo: 0; format: (v) => Math.round(v) + "%"; value: r.it ? Math.round((r.it.spread || 0) * 100) : 0; act: (v) => ["vec:paint.freeform.setPoint", { index: r.hand, stroke: r.line, spread: v / 100 }] }
}
