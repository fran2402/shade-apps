import QtQuick
import Shade

// A name and what is chosen for it. from: [[value, name]]; picked(value).
Item {
    id: k
    property string name
    property var from: []
    property var now
    property real boxW: Theme.px(178)
    signal picked(var value)
    readonly property var hit: from.find(x => x[0] === now)
    width: parent ? parent.width : 0
    height: Theme.px(30)
    opacity: enabled ? 1 : 0.4
    Txt { anchors.verticalCenter: parent.verticalCenter; width: box.x - Theme.s2; elide: Text.ElideRight; text: Theme.cap(k.name); font.pixelSize: Theme.fsSmall }
    Drop { id: box; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: k.boxW; implicitHeight: Theme.px(26); options: k.from.map(x => ({ text: x[1], value: x[0] })); current: k.hit ? k.hit[1] : k.now === undefined || k.now === null ? "" : String(k.now); onPicked: (i, v) => k.picked(v) }
}
