import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Styles and layers: the base map (all light: OpenFreeMap's vector styles, or imagery with the
// roads over it), 3D buildings and terrain, then the overlays to lay over it, each with a switch.
Panel {
    id: ly
    required property var app
    height: Math.min(app.height - Theme.px(32), col.implicitHeight + Theme.px(28))

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: Theme.px(14)
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }
        Column {
            id: col
            width: flick.width
            spacing: Theme.s3

            Section { width: parent.width; icon: "map-trifold"; text: "style" }
            Grid {
                id: grid
                width: parent.width
                columns: 4
                spacing: Theme.s2
                readonly property real cw: (width - spacing * 3) / 4
                Repeater {
                    model: ly.app.styles
                    Item {
                        id: cell
                        required property var modelData
                        readonly property bool here: ly.app.styleId === modelData.id
                        width: grid.cw
                        height: grid.cw + Theme.px(22)
                        // a swatch of the style: land, a road, a park, water
                        Rectangle {
                            id: frame
                            width: parent.width
                            height: grid.cw
                            radius: Theme.rControl
                            color: cell.modelData.swatch[0]
                            clip: true
                            border.width: cell.here ? Theme.selOutline : 1
                            border.color: cell.here ? Theme.primary : hov.containsMouse ? Theme.textFaint : Theme.line
                            Rectangle { x: frame.width * 0.55; y: -2; width: frame.width * 0.5; height: frame.height * 0.45; radius: width / 2; color: cell.modelData.swatch[2] }
                            Rectangle { x: -frame.width * 0.2; y: frame.height * 0.62; width: frame.width * 0.75; height: frame.height * 0.6; radius: width / 2; color: cell.modelData.swatch[3] }
                            Rectangle { x: -4; y: frame.height * 0.42; width: frame.width + 8; height: Theme.px(5); rotation: -18; color: cell.modelData.swatch[1]; border.width: 1; border.color: Qt.darker(cell.modelData.swatch[1], 1.25) }
                            Icon { anchors.centerIn: parent; name: cell.modelData.icon; size: Theme.px(18); color: cell.modelData.id === "satellite" ? "white" : "#5a5a5a" }
                        }
                        Txt {
                            anchors.top: frame.bottom
                            anchors.topMargin: Theme.px(5)
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cell.modelData.name; font.pixelSize: Theme.fsCaption
                            font.weight: cell.here ? Theme.wHeavy : Theme.wStrong; color: cell.here ? Theme.textPrimary : Theme.textBody
                        }
                        MouseArea { id: hov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ly.app.setStyle(cell.modelData.id) }
                        Tip { target: hov; text: cell.modelData.sub }
                    }
                }
            }

            Section { width: parent.width; icon: "cube"; text: "3D" }
            Column {
                width: parent.width
                spacing: Theme.px(2)
                Switch { icon: "buildings"; name: "Buildings"; sub: "in 3D from zoom 15; Ctrl+T or right-drag to tilt"; on: ly.app.buildings; onToggled: ly.app.setBuildings(!ly.app.buildings) }
                Switch { icon: "mountains"; name: "Terrain"; sub: "hills and relief in 3D (AWS terrain tiles)"; on: ly.app.terrain; onToggled: ly.app.setTerrain(!ly.app.terrain) }
            }

            Section { width: parent.width; icon: "stack"; text: "layers"; context: ly.app.shown.length ? ly.app.shown.length + " on" : "" }
            Column {
                width: parent.width
                spacing: Theme.px(2)
                Repeater {
                    model: ly.app.overlays
                    Switch {
                        required property var modelData
                        icon: modelData.icon; name: modelData.name; sub: modelData.sub
                        on: ly.app.isShown(modelData.id)
                        onToggled: ly.app.toggle(modelData.id)
                    }
                }
            }
            Note { text: "Map data © OpenStreetMap contributors, vector tiles by OpenFreeMap, cached in ~/.cache/shade-maps." }
        }
    }

    component Switch: Rectangle {
        id: sw
        property string icon
        property string name
        property string sub
        property bool on
        signal toggled()
        width: parent.width
        height: Theme.px(44)
        radius: Theme.rControl
        color: ra.containsMouse ? Theme.inner : "transparent"
        Icon { id: oi; name: sw.icon; size: Theme.px(16); color: sw.on ? Theme.primary : Theme.textMuted; x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter }
        Column {
            anchors.left: oi.right
            anchors.leftMargin: Theme.px(10)
            anchors.right: tg.left
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Txt { text: sw.name; font.weight: Theme.wStrong }
            Txt { width: parent.width; text: sw.sub; elide: Text.ElideRight; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        }
        Toggle { id: tg; anchors.right: parent.right; anchors.rightMargin: Theme.px(10); on: sw.on }
        MouseArea { id: ra; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled() }
    }
}
