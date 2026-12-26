import QtQuick
import Shade

// A value as a slider. Plain: its name, the track, the value on one line. With `looks` (see
// Glimpses): a card, the track drawn with what each value looks like. `act(value)` => [command, params]
// runs while it is dragged, all of a drag being one undo; without it moved and done say so.
Item {
    id: s
    property string name
    property string looks
    property string face: Theme.font
    property var app: null
    property var act: null
    property real nameW: Theme.px(88)      // wide enough for the longest name, so that tracks line up
    property alias slide: sl
    property alias from: sl.from
    property alias to: sl.to
    property alias step: sl.step
    property alias format: sl.format
    property alias parse: sl.parse
    property alias bipolar: sl.bipolar
    property alias resetTo: sl.resetTo
    property alias slices: sl.slices
    property real value: 0
    readonly property real now: sl.value
    readonly property bool drawn: looks.length > 0
    signal moved(real v)
    signal done(real v)
    function tell(v, last) { const a = act ? act(v) : null; if (a) app.live(a[0], a[1], last) }
    width: parent ? parent.width : 0
    height: drawn ? sl.implicitHeight : Theme.px(26)
    Txt { id: l; visible: !s.drawn; anchors.verticalCenter: parent.verticalCenter; opacity: s.enabled ? 1 : 0.4; text: Theme.cap(s.name); font.pixelSize: Theme.fsSmall }
    Slide {
        id: sl
        bare: !s.drawn
        text: s.drawn ? s.name : ""
        wheel: false
        discrete: false
        slices: 11
        trackH: s.drawn ? Theme.px(30) : Theme.px(18)
        x: s.drawn ? 0 : Math.max(s.nameW, l.width + Theme.s2)
        width: s.width - x
        anchors.verticalCenter: parent.verticalCenter
        slice: s.drawn ? glimpse : null
        onMoved: (v) => { s.moved(v); s.tell(v, false) }
        onDone: (v) => { s.done(v); s.tell(v, true) }
        Accessible.name: Theme.cap(s.name)
    }
    Component { id: glimpse; Glimpses { looks: s.looks; face: s.face; line: s } }
    Binding { target: sl; property: "value"; value: s.value; when: !sl.pressed }
}
