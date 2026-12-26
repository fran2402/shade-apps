import QtQuick
import Shade
import ShadeDevelop

// Stars and a flag for the photo shown; the same star again takes it off.
Row {
    id: r
    required property var app
    readonly property var m: app.marksOf(app.current)
    spacing: Theme.px(2)
    Repeater {
        model: 5
        delegate: Item {
            required property int index
            readonly property bool on: index < r.m.rating
            width: Theme.px(26); height: Theme.controlSm
            Icon { anchors.centerIn: parent; name: "star"; weight: parent.on ? "fill" : "bold"; size: Theme.px(17); color: parent.on ? Theme.yellow : sm.containsMouse ? Theme.textPrimary : Theme.textFaint }
            MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.app.rate(r.m.rating === index + 1 ? 0 : index + 1) }
            Tip { target: sm; text: (index + 1) + (index ? " stars (" : " star (") + (index + 1) + ")" }
        }
    }
    Item { width: Theme.s2; height: 1 }
    IconButton { compact: true; icon: "flag"; checked: r.m.flag === 1; tip: "pick (P)"; onClicked: r.app.flag(1) }
    IconButton { compact: true; icon: "x-circle"; checked: r.m.flag === -1; tip: "reject (U)"; onClicked: r.app.flag(-1) }
}
