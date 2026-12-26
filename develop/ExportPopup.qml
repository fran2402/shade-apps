import QtQuick
import Shade
import ShadeDevelop

// Saving copies: which photos, as what, where. What is chosen here is remembered, and is what
// Ctrl+Shift+S uses.
Popup {
    id: card
    required property var app
    required property var develop
    readonly property var o: app.exporting
    readonly property var formats: [["jpeg", "JPEG"], ["png", "PNG"], ["tiff", "TIFF"], ["webp", "WebP"], ["avif", "AVIF"], ["jxl", "JPEG XL"]]
    readonly property var sizes: [[0, "full size"], [6000, "6000 px"], [4096, "4096 px"], [2560, "2560 px"], [2048, "2048 px"], [1600, "1600 px"], [1080, "1080 px"]]
    readonly property var spaces: [["srgb", "sRGB"], ["displayP3", "Display P3"], ["adobeRgb", "Adobe RGB"], ["proPhoto", "ProPhoto RGB"], ["rec2020", "Rec. 2020"]]
    readonly property var metas: [["all", "all"], ["allExceptCamera", "all except camera"], ["copyright", "copyright only"], ["none", "none"]]
    readonly property bool lossy: ["jpeg", "avif", "jxl"].indexOf(o.format) >= 0
    property int scope: 0
    readonly property var picked: app.photos.filter(p => app.marksOf(p).flag === 1)
    readonly property var chosen: scope === 0 ? [app.current] : scope === 1 ? app.shown : picked
    function put(k, v) { const n = Object.assign({}, o); n[k] = v; app.exporting = n }
    width: Theme.px(400)
    padding: Theme.s4
    onOpened: if (scope === 2 && !picked.length) scope = 0

    component Choice: PickRow {
        property string key
        property var all
        width: parent.width
        options: all.map(a => ({ text: Theme.cap(a[1]), value: a[0] }))
        current: { const c = all.find(a => a[0] === card.o[key]); return c ? Theme.cap(c[1]) : "" }
        onPicked: (i, v) => card.put(key, v)
    }
    contentItem: Column {
        spacing: Theme.s1
        Section { width: parent.width; icon: "export"; text: "export" }
        Item { width: 1; height: Theme.s1 }
        Seg {
            id: sc
            width: parent.width
            fill: true
            model: [{ text: "current" }, { text: "shown (" + card.app.shown.length + ")" }, { text: "picks (" + card.picked.length + ")" }]
            onActivated: (i) => card.scope = i
            Binding { target: sc; property: "currentIndex"; value: card.scope }
        }
        Item { width: 1; height: Theme.s1 }
        Choice { name: "format"; key: "format"; all: card.formats }
        Knob { width: parent.width; visible: card.lossy; name: "quality"; from: 40; to: 100; rest: 92; value: card.o.quality; onChanged: (v) => card.put("quality", v) }
        Choice { name: "long edge"; key: "longEdge"; all: card.sizes }
        Choice { name: "sharpening"; key: "sharpen"; all: [["none", "none"], ["screen", "screen"], ["matte", "matte paper"], ["glossy", "glossy paper"]] }
        Choice { name: "color space"; key: "colorSpace"; all: card.spaces; visible: card.o.format !== "avif" }
        Choice { name: "metadata"; key: "metadata"; all: card.metas }
        SwitchRow { width: parent.width; visible: card.o.metadata !== "none"; name: "remove location"; on: card.o.removeLocation; onToggled: (v) => card.put("removeLocation", v) }
        Item {
            width: parent.width; height: Theme.px(36)
            Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(88); text: "Folder"; color: Theme.textMuted; font.weight: Theme.wStrong }
            Button {
                x: Theme.px(98); anchors.verticalCenter: parent.verticalCenter
                compact: true; icon: "folder-open"
                text: card.o.folder.length ? card.app.fileName(card.o.folder) : "same as original"
                tip: card.o.folder
                onClicked: card.app.chooseExportFolder()
            }
            IconButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; compact: true; visible: card.o.folder.length > 0; icon: "x"; tip: "same as original"; onClicked: card.put("folder", "") }
        }
        Item { width: 1; height: Theme.s1 }
        Item {
            width: parent.width; height: Theme.control
            Txt { anchors.left: parent.left; anchors.leftMargin: Theme.px(6); anchors.right: go.left; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                  text: "Originals are not changed"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            Button {
                id: go
                anchors.right: parent.right
                kind: "primary"; icon: "floppy-disk"
                text: card.chosen.length === 1 ? "export" : "export " + card.chosen.length + " photos"
                enabled: card.chosen.length > 0 && card.app.current.length > 0 && !card.develop.saving
                onClicked: { card.app.saveCopies(card.chosen); card.close() }
            }
        }
    }
}
