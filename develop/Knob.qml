import QtQuick
import Shade

// The shared slider in its one-line form, the name before it: many fit in the panel. began() when a
// drag, the wheel or a key starts to change it, changed(v) at each step, ended() at the end. Double
// click either puts it back to `rest`. `value` is what it shows when it isn't held.
Item {
    id: k
    property string name
    property real value: 0
    property real from: -100
    property real to: 100
    property real step: 1
    property real rest: from < 0 && to > 0 ? 0 : from
    property int decimals: 0
    property string unit: ""
    // the slider's place for a value, and back: kelvin runs on a bent scale
    property var place: (v) => v
    property var valueAt: (p) => p
    property var format: (v) => (from < 0 && v > 0 && Number(v.toFixed(decimals)) !== 0 ? "+" : "") + (Number(v.toFixed(decimals)) || 0).toFixed(decimals) + unit
    property alias slice: s.slice
    property alias bipolar: s.bipolar
    property alias wheel: s.wheel
    readonly property bool held: s.open
    signal began()
    signal changed(real v)
    signal ended()

    // its name is never cut: the names of a group share one width, that of the longest
    readonly property real nameW: Math.ceil(label.implicitWidth) + Theme.px(4)
    readonly property real namesW: {
        let w = Theme.px(88);
        const all = parent ? parent.children : [];
        for (let i = 0; i < all.length; i++) if (all[i].visible && all[i].nameW > w) w = all[i].nameW;
        return Math.min(w, width / 2);
    }
    implicitHeight: Theme.px(30)
    opacity: enabled ? 1 : 0.4

    Txt {
        id: label
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(6)
        anchors.verticalCenter: parent.verticalCenter
        width: k.namesW
        text: Theme.cap(k.name)
        elide: Text.ElideRight
        color: Math.abs(k.value - k.rest) < 1e-6 ? Theme.textMuted : Theme.textPrimary
        font.weight: Theme.wStrong
        MouseArea {
            id: lm
            anchors.fill: parent
            hoverEnabled: label.truncated
            onDoubleClicked: { k.began(); k.changed(k.rest); k.ended() }
        }
        Tip { target: lm; text: label.truncated ? Theme.cap(k.name) : "" }
    }
    Slide {
        id: s
        anchors.left: label.right
        anchors.leftMargin: Theme.px(4)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        bare: true
        opacity: 1                  // (dimmed with its name, not twice)
        wheel: false                // the panel scrolls under it
        trackH: Theme.px(24)
        discrete: false
        slices: 1
        bipolar: k.from < 0 && k.to > 0
        from: k.from; to: k.to; step: k.step
        resetTo: k.place(k.rest)
        format: (p) => k.format(k.valueAt(p))
        text: k.name                // (not shown: for a screen reader)
        parse: (n) => n.length ? k.place(Number(n[0].toFixed(k.decimals))) : NaN
        property bool open: false
        onMoved: (p) => {
            if (!open) { open = true; k.began() }
            k.changed(k.valueAt(p));
        }
        onDone: { if (open) { open = false; k.ended() } }
        // what is set has the last word, but not while the slider is held
        Binding { target: s; property: "value"; value: k.place(k.value); when: !s.pressed && !s.open }
    }
}
