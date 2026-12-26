import QtQuick
import Shade

// The marks of the Color Sampler and Count tools on the picture, and the measured line. On the artwork, not on
// the interface: white with a dark edge, seen on any picture.
Item {
    id: p
    required property var app
    required property var board
    readonly property var doc: app.doc
    function px(v) { return (v - board.origin.x) * board.zoom }
    function py(v) { return (v - board.origin.y) * board.zoom }
    component Mark: Item {
        id: mk
        property string text
        property bool ringed: true
        width: 0; height: 0
        Rectangle { visible: mk.ringed; anchors.centerIn: parent; width: Theme.px(13); height: width; radius: width / 2; color: "transparent"; border.width: 3; border.color: Qt.rgba(0, 0, 0, 0.7) }
        Rectangle { visible: mk.ringed; anchors.centerIn: parent; width: Theme.px(11); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: "white" }
        Rectangle { anchors.centerIn: parent; width: Theme.px(4); height: width; radius: width / 2; color: "white"; border.width: 1; border.color: "black" }
        Rectangle { x: Theme.px(8); y: Theme.px(4); width: Math.max(height, no.implicitWidth + Theme.px(8)); height: Theme.px(17); radius: Theme.px(4); color: "#1c1c1e"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.6)
            Txt { id: no; anchors.centerIn: parent; text: mk.text; color: "white"; font.pixelSize: Theme.fsCaption } }
    }
    Repeater {
        model: p.app.tool === "sampler" || p.app.page === "info" ? (p.doc.samplers || []).length : 0
        delegate: Mark { required property int index; readonly property var m: (p.doc.samplers || [])[index] || [0, 0]; x: p.px(m[0]); y: p.py(m[1]); text: index + 1 }
    }
    Repeater {
        model: p.app.tool === "count" || p.app.page === "info" ? (p.doc.counts || []).length : 0
        delegate: Item {
            id: grp
            required property int index
            readonly property var g: (p.doc.counts || [])[index] || ({ at: [], on: false })
            visible: g.on
            Repeater { model: grp.g.at.length; delegate: Mark { required property int index; readonly property var m: grp.g.at[index] || [0, 0]; ringed: false; x: p.px(m[0]); y: p.py(m[1]); text: index + 1 } }
        }
    }
}
