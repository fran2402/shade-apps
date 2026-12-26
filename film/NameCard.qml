import QtQuick
import Shade

// One line typed: what something is to be called. start(now, (text) => …)
Popup {
    id: c
    property var then: null
    function start(now, f) { then = f; name.text = now; open(); name.input.forceActiveFocus(); name.input.selectAll() }
    function take() { const t = name.text.trim(), f = then; close(); if (t.length && f) f(t) }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 3) : 0
    width: Theme.px(360)
    contentItem: Item {
        implicitHeight: name.implicitHeight
        Field { id: name; anchors.left: parent.left; anchors.right: ok.left; anchors.rightMargin: Theme.s2; placeholder: "Name"; onAccepted: c.take(); onEscaped: c.close() }
        Button { id: ok; anchors.right: parent.right; kind: "primary"; text: "done"; enabled: name.text.trim().length > 0; onClicked: c.take() }
    }
}
