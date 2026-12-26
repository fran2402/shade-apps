import QtQuick
import QtQuick.Effects
import Shade
import ShadeSettings

// A Slide whose slices are your wallpaper as the setting would leave it. `look(v)` says
// what a value does to it:
//   { blur: 0..1, brightness: -1..1, contrast: -1..1, saturation: -1..1,
//     shade: black laid over 0..1, panel: a window laid over, its opacity 0..1 }
Slide {
    id: w
    format: (v) => Math.round(v) + " %"
    property string image                  // a path; empty: a plain ground stands in
    property var look: (v) => ({ shade: v / 100 })
    slice: Component {
        Item {
            id: sl
            readonly property var fx: w.look(parent.v) || ({})
            readonly property real sx: parent.sx
            readonly property real tw: parent.tw
            anchors.fill: parent
            Image {
                id: pic
                x: -sl.sx; width: sl.tw; height: sl.height
                source: w.image.length ? "file://" + w.image : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 640
                asynchronous: true
                visible: false
            }
            MultiEffect {
                source: pic
                x: pic.x; width: pic.width; height: pic.height
                blurEnabled: (sl.fx.blur || 0) > 0
                blurMax: 40
                blur: sl.fx.blur || 0
                brightness: sl.fx.brightness || 0
                contrast: sl.fx.contrast || 0
                saturation: sl.fx.saturation || 0
            }
            // a window laid over: a lifted surface with two lines of "text", as opaque as asked
            Item {
                anchors.fill: parent
                visible: (sl.fx.panel || 0) > 0
                opacity: sl.fx.panel || 0
                Rectangle { anchors.fill: parent; color: Qt.tint(Qt.rgba(Theme.panelSolid.r, Theme.panelSolid.g, Theme.panelSolid.b, 1), Qt.rgba(1, 1, 1, 0.10)) }
                Rectangle { x: -sl.sx + Theme.px(10); y: parent.height * 0.3; width: sl.tw * 0.55; height: Math.max(2, Theme.px(4)); radius: 2; color: Qt.rgba(1, 1, 1, 0.35) }
                Rectangle { x: -sl.sx + Theme.px(10); y: parent.height * 0.58; width: sl.tw * 0.35; height: Math.max(2, Theme.px(4)); radius: 2; color: Qt.rgba(1, 1, 1, 0.22) }
            }
            Rectangle { anchors.fill: parent; visible: (sl.fx.shade || 0) > 0; color: "black"; opacity: sl.fx.shade || 0 }
        }
    }
}
