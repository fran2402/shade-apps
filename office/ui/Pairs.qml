import QtQuick
import Shade

// NumBoxes, `columns` in a row. model: [{ name, value, enabled }]; typed(index, number).
Grid {
    id: g
    property var model: []
    signal typed(int index, real number)
    width: parent ? parent.width : 0
    columns: 2
    columnSpacing: Theme.px(4)
    rowSpacing: Theme.px(4)
    Repeater {
        model: g.model.length
        delegate: NumBox {
            required property int index
            readonly property var m: g.model[index] || {}
            width: (g.width - g.columnSpacing * (g.columns - 1)) / g.columns
            name: m.name || ""
            value: m.value === undefined ? "" : String(m.value)
            enabled: m.enabled !== false
            onTyped: (v) => g.typed(index, v)
        }
    }
}
