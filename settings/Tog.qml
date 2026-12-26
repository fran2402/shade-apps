import QtQuick
import Shade

// A switch row.
Box {
    id: r
    property bool checked: false
    property color accent: Theme.primary
    property color accentInk: Theme.primaryInk
    signal toggled(bool on)
    Toggle { accent: r.accent; accentInk: r.accentInk; on: r.checked; onToggled: (o) => r.toggled(o) }
}
