import QtQuick
import Shade

// One of many: a Drop that shows what `value` says, and takes the arrow keys.
Drop {
    id: d
    property string value
    property string name
    signal chosen(string value)
    readonly property int at: options.findIndex(o => o.value === value)
    width: Math.min(implicitWidth, Theme.px(210))
    implicitHeight: Theme.px(30)
    current: at >= 0 ? options[at].text : ""
    onPicked: (i, v) => d.chosen(v)
    KeyStop {
        name: d.name; value: d.current
        onStep: (s) => { const i = d.at + s; if (i >= 0 && i < d.options.length) d.chosen(d.options[i].value) }
    }
}
