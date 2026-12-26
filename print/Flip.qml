import QtQuick
import Shade

// On or off, as the caller's `value` says.
Toggle {
    id: t
    property bool value: false
    property string name
    signal flipped(bool on)
    on: value
    onToggled: (v) => { t.on = Qt.binding(() => t.value); t.flipped(v) }
    KeyStop { role: Accessible.CheckBox; name: t.name; value: t.value ? "on" : "off"; onStep: (d) => t.flipped(d > 0); onGo: t.flipped(!t.value) }
}
