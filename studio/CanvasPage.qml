import QtQuick
import Shade
import ShadeOffice

// The whole document: how large it is, and which way up.
PanelPage {
    id: page
    required property var app
    readonly property var d: app.doc
    property string anchor: "center"
    Part {
        icon: "=paneldocument"
        text: "Document"
        context: page.d.open ? page.d.bits + "-bit " + String(page.d.mode).toUpperCase() : ""
        Seg { width: parent.width; fill: true; raw: true; implicitHeight: Theme.px(28); model: page.app.units.map(u => ({ text: u })); currentIndex: page.app.units.indexOf(page.app.unit); onActivated: (i) => page.app.unit = page.app.units[i] }
        Label { name: "Image Size" }
        Pairs {
            model: [{ name: "W", value: page.app.said(page.d.w) }, { name: "H", value: page.app.said(page.d.h) }]
            onTyped: (i, t) => { const v = Math.round(page.app.meant(t)); if (v > 0 && v <= 30000) page.app.run("image.imageSize", i ? { width: Math.max(1, Math.round(v * page.d.w / page.d.h)), height: v } : { width: v, height: Math.max(1, Math.round(v * page.d.h / page.d.w)) }) }
        }
        Label { name: "Canvas Size" }
        Pairs {
            model: [{ name: "W", value: page.app.said(page.d.w) }, { name: "H", value: page.app.said(page.d.h) }]
            onTyped: (i, t) => { const v = Math.round(page.app.meant(t)); if (v > 0 && v <= 30000) page.app.run("image.canvasSize", { width: i ? page.d.w : v, height: i ? v : page.d.h, extensionColor: "transparent", anchor: page.anchor }) }
        }
        Choices {
            columns: 3
            model: [["topLeft", "Top Left", -45], ["top", "Top", 0], ["topRight", "Top Right", 45], ["left", "Left", -90], ["center", "Center"], ["right", "Right", 90], ["bottomLeft", "Bottom Left", -135], ["bottom", "Bottom", 180], ["bottomRight", "Bottom Right", 135]].map(a => ({ icon: a[2] === undefined ? "circle" : "arrow-up", turn: a[2] || 0, value: a[0], tip: "Anchor " + a[1], on: page.anchor === a[0] }))
            onPicked: (i, m) => page.anchor = m.value
        }
        NumBox { name: "Resolution (ppi)"; value: Math.round(page.d.dpi || 72); onTyped: (v) => { if (v >= 1) page.app.run("image.imageSize", { resolution: v, resample: "none" }) } }
    }
    Part {
        icon: "arrows-clockwise"
        text: "Image Rotation"
        Choices {
            flat: true
            columns: 5
            model: [["90ccw", "arrow-counter-clockwise", "Rotate 90° Counter Clockwise"], ["90cw", "arrow-clockwise", "Rotate 90° Clockwise"], ["180", "arrows-clockwise", "Rotate 180°"], ["flipCanvasHorizontal", "flip-horizontal", "Flip Canvas Horizontal"], ["flipCanvasVertical", "flip-vertical", "Flip Canvas Vertical"]].map(a => ({ id: a[0], icon: a[1], tip: a[2] }))
            onPicked: (i, m) => page.app.run("image.imageRotation." + m.id)
        }
        Acts {
            of: [{ text: "Straighten", id: "image.rotation.arbitrary", set: [{ key: "angle", name: "angle", from: -45, to: 45, rest: 0, step: 0.1, unit: "°" }] }, { text: "Trim Canvas", tip: "Trims transparent pixels from the edges", id: "image.trim", set: [] }, { text: "Reveal All", tip: "Enlarges the canvas to show all layer content", id: "image.revealAll", set: [] }, { text: "Flatten Image", id: "layer.flattenImage", set: [] }]
            onPicked: (i, m) => { if (m.set.length) page.app.tryOut(m, page.app.rests(m.set)); else page.app.run(m.id) }
        }
        Choices { list: true; columns: 1; model: [{ text: "Crop Tool", icon: "crop", tip: "C" }]; onPicked: page.app.setTool("crop") }
    }
    Part {
        icon: "=panelguides"
        text: "Rulers, Grid & Guides"
        SwitchLine { name: "Rulers"; on: page.app.rulers; onToggled: (v) => page.app.rulers = v }
        SwitchLine { name: "Grid"; on: page.app.mesh; onToggled: (v) => page.app.mesh = v }
        NumBox { visible: page.app.mesh; name: "Gridline every, px"; value: page.app.cell; onTyped: (v) => { if (v >= 2) { page.app.cell = Math.round(v); Store.setValue("studio/cell", page.app.cell) } } }
        Acts {
            of: [{ text: "New Guide Layout", id: "view.newGuideLayout", set: [{ key: "columns", name: "Columns", from: 0, to: 24, rest: 3 }, { key: "gutter", name: "Gutter", from: 0, to: 200, rest: 20, unit: " px" }, { key: "rows", name: "Rows", from: 0, to: 24, rest: 0 }, { key: "margin", name: "Margin", from: 0, to: 500, rest: 0, unit: " px" }, { key: "clearExisting", name: "Clear existing guides", kind: "switch", rest: true }] }, { text: "Clear Guides", id: "view.clearGuides", set: [] }]
            onPicked: (i, m) => { if (m.set.length) page.app.tryOut(m, page.app.rests(m.set)); else page.app.run(m.id) }
        }
    }
    Part {
        icon: "files"
        text: "Template"
        Choices { columns: 1; list: true; model: [{ text: "Save as Template", icon: "bookmark-simple", tip: "New documents can be created from it" }]; onPicked: page.app.keepTemplate() }
    }
    Part {
        icon: "palette"
        text: "Mode"
        fold: true
        key: "studio-mode"
        Choices { columns: 4; raw: true; model: [["Rgb", "RGB", "rgb"], ["Cmyk", "CMYK", "cmyk"], ["Lab", "Lab", "lab"], ["Grayscale", "Gray", "grayscale"]].map(a => ({ text: a[1], id: a[2], on: page.d.mode === a[0] })); onPicked: (i, m) => page.app.run("image.mode." + m.id) }
        Label { name: "Bit depth" }
        Choices { columns: 3; model: [8, 16, 32].map(b => ({ text: b + " bit", b: b, on: page.d.bits === b })); onPicked: (i, m) => page.app.run("image.mode.bits" + m.b) }
    }
}
