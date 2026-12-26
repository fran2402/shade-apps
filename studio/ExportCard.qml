import QtQuick
import Shade
import ShadeOffice

// A copy to give away: of what, as what, how large, how good. What is chosen here is remembered, and
// can be kept under a name.
Popup {
    id: c
    required property var app
    readonly property var formats: [["png", "PNG"], ["jpg", "JPEG"], ["webp", "WebP"], ["svg", "SVG"], ["pdf", "PDF"], ["tif", "TIFF"], ["psd", "PSD"], ["jxl", "JPEG XL"], ["exr", "EXR"], ["gif", "GIF"], ["bmp", "BMP"], ["tga", "TGA"], ["ai", "AI"], ["eps", "EPS"], ["dxf", "DXF"]]
    readonly property var o: app.exporting
    readonly property bool lossy: o.format === "jpg" || o.format === "webp"
    readonly property bool fixed: ["svg", "psd", "ai", "eps", "dxf"].indexOf(o.format) >= 0
    readonly property var parts: [["all", "Document"], ["boards", "Artboards"], ["slices", "Slices"]].filter(p => p[0] === "all" || (app.doc[p[0]] || []).length > 0)
    readonly property string of: parts.some(p => p[0] === o.of) ? o.of : "all"
    readonly property var sizes: o.sizes || []
    readonly property bool several: !fixed && (sizes.length > 0)
    readonly property bool folder: of !== "all" || several
    property var kept: Store.list("studio/exports").map(k => { try { return JSON.parse(k) } catch (e) { return null } }).filter(k => k)
    property bool naming: false
    function put(k, v) { const n = Object.assign({}, o); n[k] = v; app.exporting = n }
    function keep(l) { kept = l; Store.setValue("studio/exports", l.map(k => JSON.stringify(k))) }
    onClosed: naming = false
    width: Theme.px(340)
    padding: Theme.s4
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; icon: "export"; text: "Export As"; SmallButton { icon: "bookmark-simple"; tip: "Save Preset"; onClicked: c.naming = true } }
        Loader { width: parent.width; active: c.naming; visible: active; sourceComponent: Field { implicitHeight: Theme.px(28); placeholder: "Preset name, then Enter"; Accessible.name: "Preset name"; Component.onCompleted: input.forceActiveFocus(); onAccepted: { const n = text.trim(); if (!n.length) return; c.keep(c.kept.filter(k => k.name !== n).concat([{ name: n, o: c.o }])); c.naming = false } onEscaped: c.naming = false } }
        Column {
            visible: c.kept.length > 0
            width: parent.width
            Repeater {
                model: c.kept.length
                delegate: ListRow {
                    required property int index
                    readonly property var k: c.kept[index] || ({ name: "", o: {} })
                    icon: "bookmark-simple"
                    text: k.name
                    sub: String(k.o.format || "").toUpperCase()
                    on: JSON.stringify(k.o) === JSON.stringify(c.o)
                    onClicked: c.app.exporting = Object.assign({}, k.o)
                    tools: SmallButton { icon: "trash"; tip: "Delete Preset"; onClicked: c.keep(c.kept.filter((_, i) => i !== index)) }
                }
            }
        }
        Choices { visible: c.parts.length > 1; columns: 3; model: c.parts.map(p => ({ text: p[1], id: p[0], on: c.of === p[0] })); onPicked: (i, m) => c.put("of", m.id) }
        Choices {
            columns: 4
            raw: true
            model: c.formats.map(f => ({ text: f[1], on: c.o.format === f[0] }))
            onPicked: (i) => c.put("format", c.formats[i][0])
        }
        Txt {
            width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall
            text: ({ png: "Lossless, with transparency.", jpg: "Small files for photos. Transparency is filled with white.", webp: "Compact files for the web, with transparency.",
                     svg: "Visible vector layers, scalable. Pixel layers are not included.", tif: "Lossless, for print production.", psd: "Editable layers, for Photoshop and other editors.", pdf: "Single page, for print and sharing.", jxl: "High quality at small sizes. Limited application support.", exr: "High dynamic range, for film and 3D.", gif: "Indexed color, 256 colors.", bmp: "Uncompressed, for legacy applications.", tga: "For games and 3D textures.",
                     ai: "Vector layers, for Illustrator. Pixel layers are not included.", eps: "Vector layers, for legacy print workflows. Pixel layers are not included.", dxf: "Vector paths only, for cutters and CAD." })[c.o.format] || ""
        }
        Column {
            width: parent.width
            spacing: Theme.px(5)
            SlideLine { visible: c.lossy; name: "quality"; from: 30; to: 100; resetTo: 90; value: c.o.quality; onMoved: (v) => c.put("quality", v) }
            SlideLine { visible: !c.fixed && !c.several; name: "Size"; from: 10; to: 400; step: 5; resetTo: 100; value: c.o.scale; format: (v) => Math.round(v) + "%"; onMoved: (v) => c.put("scale", v) }
            Label { visible: !c.fixed; name: "Multiple Scales" }
            Choices { visible: !c.fixed; columns: 6; raw: true; model: [25, 50, 100, 150, 200, 300].map(z => ({ text: +(z / 100) + "×", z: z, tip: z + "%", on: c.sizes.indexOf(z) >= 0 })); onPicked: (i, m) => c.put("sizes", (c.sizes.indexOf(m.z) >= 0 ? c.sizes.filter(z => z !== m.z) : c.sizes.concat([m.z])).sort((a, b) => a - b)) }
        }
        SwitchLine { visible: !c.folder && ["png", "jpg", "tif", "psd"].indexOf(c.o.format) >= 0; name: "Unique file per layer"; on: c.o.apart === true; onToggled: (v) => c.put("apart", v) }
        Item {
            width: parent.width; height: Theme.control
            Txt { anchors.verticalCenter: parent.verticalCenter; color: Theme.textFaint; font.pixelSize: Theme.fsSmall
                  text: { if (!c.app.doc.open) return ""; const n = (c.of === "all" ? 1 : c.app.doc[c.of].length) * (c.several ? c.sizes.length : 1); return c.folder ? n + (n === 1 ? " file" : " files") : c.fixed ? "" : Math.round(c.app.doc.w * c.o.scale / 100) + " × " + Math.round(c.app.doc.h * c.o.scale / 100) + " px" } }
            Button { anchors.right: parent.right; kind: "primary"; icon: "export"; text: "Export…"; onClicked: { c.close(); if (c.folder) c.app.exportParts(c.of); else c.app.exportCopy() } }
        }
    }
}
