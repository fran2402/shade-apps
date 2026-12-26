import QtQuick
import Shade
import ShadeDevelop

// What the file says about the photo, and what you think of it.
Column {
    id: p
    required property var app
    required property var develop
    readonly property var i: develop.info
    readonly property var file: app.current.length ? Os.info(app.current) : ({})
    readonly property var facts: [
        ["camera", String(i.camera || "").replace(/^(\S+) \1 /, "$1 ")], ["lens", i.lens], ["focal length", i.focal ? Math.round(i.focal * 10) / 10 + " mm" : ""], ["aperture", i.aperture ? "f/" + Math.round(i.aperture * 10) / 10 : ""],
        ["shutter", i.shutter ? String(i.shutter).replace(/ ?s$/, "") + " s" : ""], ["ISO", i.iso ? String(i.iso) : ""],
        ["dimensions", develop.sourceWidth ? develop.sourceWidth + " × " + develop.sourceHeight + "  (" + (develop.sourceWidth * develop.sourceHeight / 1e6).toFixed(1) + " MP)" : ""],
        ["date", i.captured ? Qt.formatDateTime(new Date(i.captured), "d MMM yyyy, hh:mm") : ""],
        ["file size", file.size ? (file.size / 1048576).toFixed(1) + " MB" : ""], ["folder", app.folder.replace(Os.home, "~")]].filter(f => f[1])
    spacing: Theme.s2

    Section { width: parent.width; icon: "star"; text: "rating & flag" }
    Marking { app: p.app }
    Item { width: 1; height: Theme.s1 }
    Section { width: parent.width; icon: "info"; text: "photo" }
    Column {
        width: parent.width
        spacing: Theme.px(4)
        Repeater {
            model: p.facts
            delegate: Item {
                id: f
                required property var modelData
                width: p.width
                height: Math.max(Theme.px(24), val.implicitHeight + Theme.px(4))
                Txt { x: Theme.px(6); y: Theme.px(2); width: Theme.px(92); text: Theme.cap(f.modelData[0]); color: Theme.textFaint; font.weight: Theme.wStrong }
                Txt { id: val; x: Theme.px(104); y: Theme.px(2); width: f.width - x; text: f.modelData[1]; wrapMode: Text.WrapAtWordBoundaryOrAnywhere }
            }
        }
    }
}
