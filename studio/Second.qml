import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The same picture once more, as close as wanted, while it is worked on in the other view.
Item {
    id: v
    required property var app
    readonly property var doc: app.doc
    property real zoom: 1
    property point origin: Qt.point(0, 0)
    property bool fitted: true
    clip: true
    readonly property var near: app.board_
    function fit() { if (!doc.open || width < 10) return; const m = Theme.px(20), r = near.all; zoom = Math.max(0.02, Math.min(64, Math.min((width - 2 * m) / r[2], (height - 2 * m) / r[3]))); origin = Qt.point(r[0] + r[2] / 2 - width / 2 / zoom, r[1] + r[3] / 2 - height / 2 / zoom); fitted = true }
    function zoomTo(z, x, y) { z = Math.max(0.02, Math.min(64, z)); if (x === undefined) { x = width / 2; y = height / 2 } const a = origin.x + x / zoom, b = origin.y + y / zoom; zoom = z; origin = Qt.point(a - x / z, b - y / z); fitted = false }
    onWidthChanged: if (fitted) fit()
    onHeightChanged: if (fitted) fit()
    readonly property string which: near.which
    onWhichChanged: if (fitted) fit()
    property point corner: near.corner
    property point had: near.corner
    onCornerChanged: { origin = Qt.point(origin.x + corner.x - had.x, origin.y + corner.y - had.y); had = corner }
    Component.onCompleted: fit()
    Paper { anchors.fill: parent; board: v; papers: v.near.papers }
    Easel { id: easel; anchors.fill: parent; what: "second"; office: v.app.engine; origin: v.origin; corner: v.corner; zoom: v.zoom }
    MouseArea {
        anchors.fill: parent
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point last
        onPressed: (m) => last = Qt.point(m.x, m.y)
        onPositionChanged: (m) => { v.origin = Qt.point(v.origin.x - (m.x - last.x) / v.zoom, v.origin.y - (m.y - last.y) / v.zoom); v.fitted = false; last = Qt.point(m.x, m.y) }
        onWheel: (w) => { const dy = w.pixelDelta.y || w.angleDelta.y / 2, dx = w.pixelDelta.x || w.angleDelta.x / 2; if (w.modifiers & Qt.ControlModifier) v.zoomTo(v.zoom * Math.pow(1.005, dy), w.x, w.y); else { v.origin = Qt.point(v.origin.x - dx / v.zoom, v.origin.y - dy / v.zoom); v.fitted = false } }
    }
    Frost {
        source: easel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s3
        width: row.width + Theme.px(8); height: Theme.px(34)
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.px(2)
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "minus"; tip: "Zoom Out"; onClicked: v.zoomTo(v.zoom / 1.25) }
            ValueBox { width: Theme.px(62); color: "transparent"; size: Theme.fsSmall; name: "Zoom level of the second view"; text: Math.round(v.zoom * 100) + "%"; onTyped: (n) => { if (n.length && n[0] > 0) v.zoomTo(n[0] / 100) } }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "plus"; tip: "Zoom In"; onClicked: v.zoomTo(v.zoom * 1.25) }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "corners-out"; tip: "Fit in Window"; on: v.fitted; onClicked: v.fit() }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "x"; tip: "Close View"; onClicked: v.app.second = false }
        }
    }
}
