import QtQuick
import Shade

// Which photos of the folder the strip shows.
Popup {
    id: f
    required property var app
    function put(k, v) { const n = Object.assign({}, app.filter); n[k] = v; app.filter = n }
    contentItem: Column {
        spacing: Theme.s3
        Column {
            spacing: Theme.s2
            Txt { text: "Minimum rating"; color: Theme.textMuted; font.weight: Theme.wStrong }
            Row {
                spacing: Theme.px(2)
                Repeater {
                    model: 5
                    delegate: Item {
                        required property int index
                        readonly property bool on: index < f.app.filter.rating
                        width: Theme.px(28); height: Theme.controlSm
                        Icon { anchors.centerIn: parent; name: "star"; weight: parent.on ? "fill" : "bold"; size: Theme.px(18); color: parent.on ? Theme.yellow : Theme.textFaint }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: f.put("rating", f.app.filter.rating === index + 1 ? 0 : index + 1) }
                    }
                }
            }
        }
        Column {
            spacing: Theme.s2
            Txt { text: "Flag"; color: Theme.textMuted; font.weight: Theme.wStrong }
            Seg {
                id: fs
                model: [{ text: "any" }, { text: "picks" }, { text: "not rejected" }]
                onActivated: (i) => f.put("flag", ["any", "picked", "kept"][i])
                Binding { target: fs; property: "currentIndex"; value: ["any", "picked", "kept"].indexOf(f.app.filter.flag) }
            }
        }
        SwitchRow { width: parent.width; name: "edited only"; on: f.app.filter.edited; onToggled: (v) => f.put("edited", v) }
        Button { visible: f.app.filtered; compact: true; icon: "x"; text: "clear filter"; onClicked: { f.app.filter = { rating: 0, flag: "any", edited: false }; f.close() } }
    }
}
