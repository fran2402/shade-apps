import QtQuick
import Shade

// A number to count up and down, or to type.
Row {
    id: s
    property int value: 1
    property int from: 1
    property int to: 999
    property int by: 1
    property string name
    signal moved(int value)
    function set(v) { v = Math.max(from, Math.min(to, Math.round(v))); if (v !== value) moved(v) }
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    spacing: Theme.px(2)
    IconButton { compact: true; activeFocusOnTab: false; icon: "minus"; tip: "decrease"; enabled: s.value > s.from; onClicked: s.set(s.value - s.by) }
    ValueBox {
        id: box
        height: Theme.controlSm
        text: String(s.value)
        name: s.name
        onTyped: (n) => { if (n.length) s.set(n[0]) }
        KeyStop { enabled: !box.editing; role: Accessible.SpinBox; name: s.name; value: box.text; onStep: (d) => s.set(s.value + d * s.by); onGo: box.open() }
    }
    IconButton { compact: true; activeFocusOnTab: false; icon: "plus"; tip: "increase"; enabled: s.value < s.to; onClicked: s.set(s.value + s.by) }
}
