import QtQuick
import Shade

// One of a few, side by side. options: [{ value, text, icon }]; picked(value): the choice stays with the
// caller, this shows what `value` says.
Seg {
    id: p
    property var options: []
    property string value
    property string name
    signal picked(string value)
    readonly property int at: options.findIndex(o => o.value === value)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    implicitHeight: Theme.px(30)
    model: options
    currentIndex: at
    onActivated: (i) => { p.currentIndex = Qt.binding(() => p.at); p.picked(p.options[i].value) }
    KeyStop {
        name: p.name; value: p.at >= 0 ? p.options[p.at].text : ""
        onStep: (d) => { const i = p.at + d; if (i >= 0 && i < p.options.length) p.picked(p.options[i].value) }
        onGo: p.picked(p.options[(p.at + 1) % p.options.length].value)
    }
}
