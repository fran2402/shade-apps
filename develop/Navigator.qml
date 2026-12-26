import QtQuick
import Shade
import ShadeDevelop

// The whole photo, small, with what the large view shows of it framed: drag the frame to look around.
Fold {
    id: n
    required property var app
    readonly property var view: app.viewer
    key: "side-navigator"; icon: "=panelnavigator"; text: "navigator"; startOpen: true
    body: Column {
        spacing: Theme.px(6)
        Rectangle {
            id: well
            width: n.width
            height: Math.max(Theme.px(60), Math.min(Theme.px(190), width / pic.aspect))
            radius: Theme.rControl
            color: Qt.rgba(0, 0, 0, 0.3)
            clip: true
            PhotoItem {
                id: pic
                develop: n.develop
                small: true
                height: Math.min(well.height, well.width / aspect)
                width: height * aspect
                anchors.centerIn: parent
                visible: ready && n.develop.error.length === 0
                opacity: n.develop.loading ? 0.35 : 1
                // (the mask's red is for the large view)
                Glimpse { anchors.fill: parent; develop: n.develop; what: "photo"; wanted: n.visible && n.app.tool === "mask"; visible: n.app.maskShown; smooth: true }
                Rectangle {
                    visible: n.view.zoomed
                    x: n.view.seen.x * pic.width; y: n.view.seen.y * pic.height
                    width: n.view.seen.width * pic.width; height: n.view.seen.height * pic.height
                    color: "transparent"
                    border.width: Theme.px(2); border.color: Theme.primary
                    Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.5) }
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: n.view.zoomed ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.PointingHandCursor
                    // not zoomed in yet: actual pixels, there
                    onPressed: (m) => { if (!n.view.zoomed) n.view.setZoom(1); n.view.centre(m.x / width, m.y / height) }
                    onPositionChanged: (m) => n.view.centre(m.x / width, m.y / height)
                }
            }
        }
        Seg {
            id: zooms
            width: n.width
            height: Theme.controlSm
            fill: true
            enabled: !n.view.cropping
            model: [{ text: "fit" }, { text: "100%" }, { text: "200%" }, { text: "400%" }]
            onActivated: (i) => n.view.setZoom([0, 1, 2, 4][i])
            Binding { target: zooms; property: "currentIndex"; value: !n.view.zoomed ? 0 : [1, 2, 4].findIndex(z => Math.abs(z - n.view.zoom) < 0.01) + 1 || -1 }
        }
    }
}
