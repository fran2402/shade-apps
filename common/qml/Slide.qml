import QtQuick

// The slider (shade design, the same as the shell's UiSlider), in a card like SRow's: a framed track with the fill inset
// in the tertiary color, the icon at the fill's start in its ink, the readout in a box of its own on
// the right and the label above. Three looks:
//   continuous, above the start: the fill up to the value
//   continuous, at the start:    only a gray square around the icon (muted / off)
//   discrete (few steps):        a dot per step; dots under the fill in ink, the current one a ring
//   bipolar (-100 … +100 edits): the fill runs from zero to the value; the icon keeps its gray square
// moved(v) while dragging, done(v) on release (and for the wheel and the keyboard).
Rectangle {
    id: s
    property string icon
    property string text            // the label, above the track
    property string sub             // a quieter line beside the label
    property real from: 0
    property real to: 100
    property real step: 1
    property real value: 0
    property var format: (v) => Math.round(v) + ""
    // a dot per step when there are few of them; set false for a plain fill
    property bool discrete: !bipolar && steps > 1 && steps <= 24
    // fill from zero instead of from the start; double click goes back to zero
    property bool bipolar: false
    // double click sets this (bipolar: 0); NaN: double click does nothing
    property real resetTo: bipolar ? 0 : NaN
    property color fill: Theme.tertiary
    property color ink: Theme.tertiaryInk
    signal moved(real v)
    signal done(real v)

    readonly property int steps: step > 0 ? Math.round((to - from) / step) + 1 : 0
    readonly property real frac: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0
    readonly property real zero: bipolar && to > from ? Math.max(0, Math.min(1, (0 - from) / (to - from))) : 0
    readonly property bool atStart: !discrete && (bipolar ? Math.abs(frac - zero) < 1e-6 : frac <= 0)
    readonly property int inset: Theme.px(4)
    readonly property int trackH: Theme.px(32)
    readonly property int padX: Theme.s3
    readonly property int padY: Theme.px(10)

    width: parent ? parent.width : 0
    implicitHeight: 2 * padY + (head.visible ? head.height + Theme.px(8) : 0) + trackH
    radius: Theme.rControl
    color: Theme.inner
    opacity: enabled ? 1 : 0.4
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: text

    function snap(v) {
        v = Math.max(from, Math.min(to, v));
        return step > 0 ? Math.round((v - from) / step) * step + from : v;
    }

    Row {
        id: head
        x: s.padX
        y: s.padY
        visible: s.text.length > 0
        spacing: Theme.s2
        Txt { text: s.text; font.weight: Theme.wStrong }
        Txt { visible: s.sub.length > 0; text: s.sub; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.baseline: parent.children[0].baseline }
    }

    Rectangle {
        id: track
        x: s.padX
        y: s.height - s.padY - height
        width: s.width - 2 * s.padX - readout.width - Theme.s2
        height: s.trackH
        radius: Theme.rControl
        color: area.containsMouse || area.pressed ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(0, 0, 0, 0.16)
        border.width: 1
        border.color: area.pressed || s.activeFocus ? Theme.primary : Theme.line

        readonly property real innerW: width - 2 * s.inset
        readonly property real boxW: height - 2 * s.inset                 // the icon's square
        // discrete: where the dots sit (after the icon, if any)
        readonly property real dot0: s.inset + (s.icon.length ? boxW + Theme.px(8) : Theme.px(14))
        readonly property real dotN: width - s.inset - Theme.px(14)
        function dotX(i) { return s.steps > 1 ? dot0 + (dotN - dot0) * i / (s.steps - 1) : dot0 }
        readonly property int cur: Math.round(s.frac * (s.steps - 1))

        // bipolar: from zero to the value, the icon's square (gray) drawn over it at the start
        Rectangle {
            visible: s.bipolar && !s.atStart
            readonly property real lo: s.inset + track.innerW * Math.min(s.zero, s.frac)
            x: lo
            y: s.inset
            height: parent.height - 2 * s.inset
            width: Math.max(Theme.px(4), track.innerW * Math.abs(s.frac - s.zero))
            radius: Math.max(1, Theme.rControl - 1)
            color: s.fill
        }
        Rectangle {
            visible: s.bipolar && s.zero > 0 && s.zero < 1
            x: s.inset + track.innerW * s.zero - width / 2
            width: Math.max(1, Theme.px(2)); height: parent.height - 4 * s.inset
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.soft(Theme.textFaint, 0.5)
        }
        Rectangle {
            id: bar
            visible: !s.bipolar || s.icon.length > 0
            x: s.inset
            y: s.inset
            height: parent.height - 2 * s.inset
            width: s.bipolar ? track.boxW
                 : s.discrete ? track.dotX(track.cur) + Theme.px(9) - s.inset
                 : s.atStart ? (s.icon.length ? track.boxW : 0)
                 : Math.max(s.icon.length ? track.boxW : Theme.px(4), track.innerW * s.frac)
            radius: Math.max(1, Theme.rControl - 1)
            color: s.atStart || s.bipolar ? Theme.tick : s.fill
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        }
        Icon {
            visible: s.icon.length > 0
            name: s.icon
            size: Theme.px(15)
            color: s.atStart || s.bipolar ? s.fill : s.ink
            x: s.inset + (track.boxW - width) / 2
            anchors.verticalCenter: parent.verticalCenter
        }
        Repeater {
            model: s.discrete ? s.steps : 0
            delegate: Rectangle {
                required property int index
                readonly property bool here: index === track.cur
                readonly property bool under: index < track.cur
                width: here ? Theme.px(9) : Theme.px(5)
                height: width
                radius: width / 2
                x: track.dotX(index) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: here ? s.fill : under ? s.ink : Theme.soft(Theme.textFaint, 0.35)
                border.width: here ? Math.max(1, Theme.px(2)) : 0
                border.color: s.ink
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function at(x) {
                if (s.discrete && s.steps > 1)
                    return s.snap(s.from + Math.max(0, Math.min(1, (x - track.dot0) / (track.dotN - track.dot0))) * (s.to - s.from));
                return s.snap(s.from + (x - s.inset) / track.innerW * (s.to - s.from));
            }
            onPressed: (m) => { s.forceActiveFocus(); s.value = at(m.x); s.moved(s.value) }
            onPositionChanged: (m) => { if (pressed) { s.value = at(m.x); s.moved(s.value) } }
            onReleased: s.done(s.value)
            onDoubleClicked: if (!isNaN(s.resetTo)) { s.value = s.resetTo; s.moved(s.value); s.done(s.value) }
            onWheel: (w) => { s.value = s.snap(s.value + (w.angleDelta.y > 0 ? s.step : -s.step)); s.moved(s.value); wheelDone.restart() }
        }
    }
    Rectangle {
        id: readout
        anchors.right: parent.right
        anchors.rightMargin: s.padX
        anchors.verticalCenter: track.verticalCenter
        width: Math.max(Theme.px(56), rt.implicitWidth + Theme.px(18))
        height: s.trackH - Theme.px(8)
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.22)
        Txt { id: rt; anchors.centerIn: parent; text: s.format(s.value); font.weight: Theme.wStrong }
    }
    Timer { id: wheelDone; interval: 350; onTriggered: s.done(s.value) }
    Keys.onLeftPressed: { value = snap(value - step); moved(value); done(value) }
    Keys.onRightPressed: { value = snap(value + step); moved(value); done(value) }
}
