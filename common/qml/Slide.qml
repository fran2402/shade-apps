import QtQuick
import QtQuick.Effects

// The slider, the one every shade app uses (the shell's UiSlider is drawn the same way: change
// both together). A card: the icon and the name (and a quieter line) on top, the value in a box on
// the right, the track under them. Change the look here and every slider changes with it.
//   continuous:          one well, filled in `fill` up to the value; the knob a frame at the value
//   discrete (≤ 20 options, not a %): a box per option, filled up to the chosen one, which is framed
//   bipolar (-x … +x):   the fill runs from zero (marked) to the value; double click goes back to zero
//   `slice`: a Component drawn along the track in slices instead of the fill (the settings'
//            wallpaper and color tracks): one per option when discrete, else `slices` of them.
//            It reads parent.v (the slice's value), parent.sx (where it starts), parent.tw (the
//            track's width) and fills its parent.
// With no `text` the icon leads the track and the value sits after it, on one line. `bare`: no card
// and no padding (inline, as in a player's control bar); the value box stays unless `format` gives "".
// Extras (the video player's time line and volume): `under`, a second, softer fill up to that value
// (what's buffered); `marks`, ticks on the track (numbers, or { v, color }); `iconClickable` and
// `readoutClickable` (iconClicked(), readoutClicked(): the box's right half); `pressed`, `hoverValue` (NaN when the pointer
// is away) and xOf(v) for drawing over it. A caller that binds `value` to something live keeps it
// with Binding { …; when: !slider.pressed }, as a drag sets `value` itself.
// The value can be typed: click its box. `parse(numbers, text)` says what was meant when what the box
// shows isn't the value itself (NaN: nothing). `trackH` lower than the usual squeezes the whole slider:
// the knob's width, its frame, the corners and the gaps go with it.
// moved(v) while dragging, done(v) on release (and for the wheel and the keyboard).
Rectangle {
    id: s
    property string icon
    property string text            // the name, above the track
    property string sub             // a quieter line beside the name
    property real from: 0
    property real to: 100
    property real step: 1
    property real value: 0
    property var format: (v) => Math.round(v) + ""
    // a box per option while there are few enough to count at a glance (≤ 20); a percentage is a
    // measure, not a set of options, so it always fills
    property bool discrete: !bipolar && steps > 1 && steps <= 20 && String(format(from)).indexOf("%") < 0
    property bool bipolar: false
    // double click sets this (bipolar: 0); NaN: double click does nothing
    property real resetTo: bipolar ? 0 : NaN
    property color fill: Theme.tertiary
    property color ink: Theme.tertiaryInk
    property Component slice: null
    property int slices: discrete ? steps : 10
    // one height for every slider, the drawn ones (wallpaper, color) and the plain ones alike
    property real trackH: Theme.px(36)
    // false: the wheel goes on to the page (settings: scrolling past a slider never changes it)
    property bool wheel: true
    property var parse: (n, t) => n.length ? n[0] : t.toLowerCase() === format(from).toLowerCase() ? from : t.toLowerCase() === format(to).toLowerCase() ? to : NaN
    readonly property real squeeze: Math.min(1, trackH / Theme.px(36))
    readonly property real corner: Theme.rControl * squeeze
    property bool bare: false
    property real under: NaN
    property var marks: []
    property bool iconClickable: false
    property bool iconAlert: false          // the icon in red (muted)
    property bool readoutClickable: false
    // (true before the press sets a value and until after the release: a Binding that waits for it puts
    // its old value back as it stops, which must not undo a plain click)
    readonly property bool pressed: area.held
    readonly property bool typing: box.editing
    readonly property real hoverValue: area.containsMouse ? area.at(area.mouseX) : NaN
    function xOf(v) { return stage.x + track.x + track.width * Math.max(0, Math.min(1, (v - from) / (to - from))) }
    signal moved(real v)
    signal done(real v)
    signal iconClicked()
    signal readoutClicked()

    readonly property int steps: step > 0 ? Math.round((to - from) / step) + 1 : 0
    readonly property real frac: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0
    readonly property real zero: bipolar && to > from ? Math.max(0, Math.min(1, (0 - from) / (to - from))) : 0
    readonly property int cur: discrete ? Math.round(frac * (steps - 1)) : -1
    readonly property bool atRest: !discrete && Math.abs(frac - zero) < 1e-6
    readonly property real keyStep: discrete ? step : step * Math.max(1, Math.round((to - from) / step / 20))
    readonly property int padX: bare ? 0 : Theme.s3
    readonly property int padY: bare ? 0 : Theme.px(10)
    readonly property bool headed: !bare && text.length > 0
    readonly property bool hasIcon: icon.length > 0
    // the icon: in the fill's color while the value is off its resting point
    readonly property color iconColor: iconAlert ? Theme.red : atRest || (discrete && cur === 0) ? Theme.textMuted : fill

    width: bare ? implicitWidth : parent ? (parent.cell !== undefined ? parent.cell : parent.width) : 0
    implicitHeight: 2 * padY + (headed ? head.height + Theme.px(8) : 0) + trackH
    height: implicitHeight
    radius: Theme.rControl
    color: bare ? "transparent" : Theme.inner
    opacity: enabled ? 1 : 0.4
    activeFocusOnTab: true
    border.width: activeFocus && !bare ? 1 : 0
    border.color: Theme.primary
    Accessible.role: Accessible.Slider
    Accessible.name: text
    Accessible.description: format(value)

    function snap(v) {
        v = Math.max(from, Math.min(to, v));
        return step > 0 ? Math.round((v - from) / step) * step + from : v;
    }
    function set(v, finish) {
        v = snap(v);
        if (v !== value) { value = v; moved(v) }
        if (finish) done(value);
    }

    // typed: exactly that, between the steps too, unless they are a set of options
    function type(v) {
        if (isNaN(v)) return;
        v = discrete ? snap(v) : Math.max(from, Math.min(to, v));
        if (v === value) return;
        value = v;
        moved(v);
        done(v);
    }

    // the head: icon · name · quieter line ……… value
    Item {
        id: head
        visible: s.headed
        x: s.padX; y: s.padY
        width: s.width - 2 * s.padX
        height: Math.max(nm.implicitHeight, Theme.px(24))
        Row {
            id: names
            spacing: Theme.s2
            width: box.x - Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            Icon { id: hi; visible: s.hasIcon; name: s.icon; size: Theme.px(16); color: s.iconColor; anchors.verticalCenter: parent.verticalCenter
                   Behavior on color { ColorAnimation { duration: Theme.motionMs } } }
            Txt { id: nm; text: Theme.cap(s.text); font.weight: Theme.wStrong; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
                  width: Math.min(implicitWidth, names.width - (hi.visible ? hi.width + names.spacing : 0)) }
            Txt { visible: s.sub.length > 0 && width > Theme.px(30); text: s.sub; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.baseline: nm.baseline
                  elide: Text.ElideRight; width: Math.min(implicitWidth, names.width - nm.width - (hi.visible ? hi.width + names.spacing : 0) - names.spacing) }
        }
    }
    // the value: on the head's line, or after the track when there is no head
    ValueBox {
        id: box
        visible: text.length > 0
        parent: s.headed ? head : s
        anchors.right: parent.right
        anchors.rightMargin: s.headed ? 0 : s.padX
        y: s.headed ? (head.height - height) / 2 : stage.y + (stage.height - height) / 2
        width: implicitWidth
        height: implicitHeight
        text: s.format(s.value)
        name: s.text
        onTyped: (n, t) => s.type(s.parse(n, t))
        // (a part of it may do something else: the video's time left)
        MouseArea { width: parent.width / 2; height: parent.height; x: width; enabled: s.readoutClickable && !box.editing; cursorShape: Qt.PointingHandCursor; onClicked: s.readoutClicked() }
    }
    // no head: the icon leads the track
    Icon {
        visible: s.hasIcon && !s.headed
        name: s.icon
        size: Theme.px(16)
        color: s.iconColor
        x: s.padX
        y: stage.y + (stage.height - height) / 2
        MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(6); enabled: s.iconClickable; cursorShape: Qt.PointingHandCursor; onClicked: s.iconClicked() }
    }

    Item {
        id: stage
        readonly property real lead: s.hasIcon && !s.headed ? Theme.px(16) + Theme.s2 : 0
        x: s.padX + lead
        y: s.height - s.padY - height
        width: s.width - 2 * s.padX - lead - (s.headed || !box.visible ? 0 : box.width + Theme.s2)
        height: s.trackH
        // continuous: the knob is a narrow frame; discrete: it frames the chosen box
        readonly property real knobW: Theme.px(12) * s.squeeze
        readonly property real frameW: Math.max(1.5, Theme.px(2.5) * s.squeeze)

        Item {
            id: track
            // continuous: leave half a knob at each end so it never hangs over the edge
            x: s.discrete ? stage.frameW + 1 : stage.knobW / 2
            width: parent.width - 2 * x
            y: s.discrete ? stage.frameW + 1 : Theme.px(3) * s.squeeze
            height: parent.height - 2 * y
            readonly property real gap: s.discrete ? Math.max(2, Theme.px(4)) : 0
            readonly property int n: s.slice || s.discrete ? s.slices : 1
            function boxX(i) { return Math.round((width + gap) * i / n) }
            function boxW(i) { return boxX(i + 1) - boxX(i) - gap }
            // where the fill runs, in track pixels (continuous)
            readonly property real lo: width * (s.bipolar ? Math.min(s.zero, s.frac) : 0)
            readonly property real hi: width * (s.bipolar ? Math.max(s.zero, s.frac) : s.frac)

            // the well under a continuous fill
            Rectangle {
                visible: !s.discrete && !s.slice
                anchors.fill: parent
                radius: s.corner
                color: area.containsMouse ? Theme.soft(Theme.textFaint, 0.24) : Theme.soft(Theme.textFaint, 0.16)
                Rectangle {   // `under`: what's buffered, softer
                    visible: !isNaN(s.under) && width > 0
                    width: track.width * Math.max(0, Math.min(1, (s.under - s.from) / (s.to - s.from))); height: parent.height
                    radius: parent.radius
                    color: Theme.soft(Theme.textPrimary, 0.16)
                }
                Rectangle {
                    x: track.lo; width: Math.max(0, track.hi - track.lo); height: parent.height
                    visible: width > 0
                    radius: parent.radius
                    color: s.fill
                }
            }
            // drawn slices (continuous): cut to the track's rounded shape
            Item {
                id: drawn
                visible: !!s.slice
                anchors.fill: parent
                layer.enabled: !!s.slice && !s.discrete
                layer.effect: MultiEffect { maskEnabled: true; maskSource: trackMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                Rectangle { anchors.fill: parent; visible: !s.discrete; color: Theme.base }
                Repeater {
                    model: s.slice ? track.n : 0
                    delegate: Loader {
                        required property int index
                        readonly property real v: s.discrete ? s.from + index * s.step : s.from + (s.to - s.from) * (index + 0.5) / track.n
                        readonly property real sx: x
                        readonly property real tw: track.width
                        x: s.discrete ? track.boxX(index) : Math.round(track.width * index / track.n)
                        width: s.discrete ? track.boxW(index) : Math.round(track.width * (index + 1) / track.n) - x
                        height: track.height
                        clip: true
                        sourceComponent: s.slice
                        // discrete: each box rounds itself
                        layer.enabled: s.discrete
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: boxMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                    }
                }
            }
            // plain discrete: a box per option, filled up to the chosen one
            Repeater {
                model: s.discrete && !s.slice ? s.steps : 0
                delegate: Rectangle {
                    required property int index
                    x: track.boxX(index); width: track.boxW(index); height: track.height
                    radius: Math.min(s.corner, width / 2)
                    color: index <= s.cur ? s.fill
                         : area.containsMouse ? Theme.soft(Theme.textFaint, 0.24) : Theme.soft(Theme.textFaint, 0.16)
                }
            }
            // marks: ticks across the track (chapters, loop points)
            Repeater {
                model: s.marks
                delegate: Rectangle {
                    required property var modelData
                    readonly property real mv: typeof modelData === "number" ? modelData : modelData.v
                    x: track.width * Math.max(0, Math.min(1, (mv - s.from) / (s.to - s.from))) - width / 2
                    width: Math.max(2, Theme.px(2)); height: track.height
                    color: typeof modelData === "number" || !modelData.color ? Qt.rgba(0, 0, 0, 0.45) : modelData.color
                }
            }
            // bipolar: where zero is
            Rectangle {
                visible: s.bipolar && s.zero > 0 && s.zero < 1
                x: track.width * s.zero - width / 2
                width: Math.max(1, Theme.px(2)); height: parent.height + Theme.px(4)
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.textFaint
            }
        }
        Item {
            id: trackMask
            anchors.fill: track
            visible: false
            layer.enabled: !!s.slice && !s.discrete
            Rectangle { anchors.fill: parent; radius: s.corner; color: "black" }
        }
        Item {
            id: boxMask
            width: track.boxW(0); height: track.height
            visible: false
            layer.enabled: !!s.slice && s.discrete
            Rectangle { anchors.fill: parent; radius: Math.min(s.corner, width / 2); color: "black" }
        }
        Rectangle { visible: !!s.slice && !s.discrete; anchors.fill: track; radius: s.corner; color: "transparent"; border.width: 1; border.color: Theme.line }

        // the knob over drawn slices: the picture under it fills it, top to bottom and at both ends of the track
        ShaderEffectSource {
            visible: !!s.slice && !s.discrete
            sourceItem: visible ? drawn : null
            readonly property real inset: knob.border.width - 0.5        // (just under the frame, clear of its round corners)
            x: knob.x + inset; y: inset
            width: knob.width - 2 * inset; height: knob.height - 2 * inset
            sourceRect: Qt.rect(Math.max(0, Math.min(track.width - width, x - track.x)), 0, width, track.height)
        }
        // the knob: a frame at the value, or around the chosen box
        Rectangle {
            id: knob
            readonly property bool boxed: s.discrete
            x: boxed ? track.x + track.boxX(s.cur) - stage.frameW - 1 : track.x + track.width * s.frac - width / 2
            y: boxed ? track.y - stage.frameW - 1 : 0
            width: boxed ? track.boxW(s.cur) + 2 * (stage.frameW + 1) : stage.knobW
            height: boxed ? track.height + 2 * (stage.frameW + 1) : parent.height
            radius: s.corner + (boxed ? stage.frameW : 0)
            // a plain continuous fill runs on into the knob; drawn slices show through it
            color: boxed || s.slice ? "transparent" : s.fill
            border.width: boxed ? stage.frameW : Math.max(1.5, Theme.px(3) * s.squeeze)
            border.color: area.pressed || s.activeFocus ? Theme.primary : Theme.textPrimary
            Behavior on x { enabled: s.discrete; NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
            Rectangle { visible: !parent.boxed; anchors.fill: parent; anchors.margins: -1; radius: parent.radius + 1; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.5) }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            property bool held: false
            function at(x) {
                const f = Math.max(0, Math.min(1, (x - track.x) / track.width));
                return s.discrete ? s.from + Math.min(s.steps - 1, Math.floor(f * s.steps)) * s.step : s.from + f * (s.to - s.from);
            }
            onPressed: (m) => { if (!s.bare) s.forceActiveFocus(); held = true; s.set(at(m.x), false) }
            onPositionChanged: (m) => { if (pressed) s.set(at(m.x), false) }
            onReleased: { s.done(s.value); held = false }
            onCanceled: held = false
            onDoubleClicked: if (!isNaN(s.resetTo)) s.set(s.resetTo, true)
            onWheel: (w) => { if (!s.wheel) { w.accepted = false; return } s.set(s.value + (w.angleDelta.y > 0 ? s.step : -s.step), false); wheelDone.restart() }
        }
    }

    Timer { id: wheelDone; interval: 350; onTriggered: s.done(s.value) }
    // (before a window's own arrow shortcuts)
    Keys.onShortcutOverride: (e) => e.accepted = (e.key === Qt.Key_Left || e.key === Qt.Key_Right) && !(e.modifiers & ~Qt.KeypadModifier)
    Keys.onLeftPressed: set(value - keyStep, true)
    Keys.onRightPressed: set(value + keyStep, true)
}
