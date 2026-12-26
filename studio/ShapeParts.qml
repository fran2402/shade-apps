import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice
import ShadeStudio

// What more can be done with the chosen shapes than what their look and place say.
Column {
    id: s
    required property var app
    readonly property var art: app.art
    readonly property bool several: art.count > 1
    spacing: Theme.s3
    function go(m) { if (m.vec) app.vec(m.vec, m.params || {}); else app.useFound({ id: m.id, text: m.text, set: m.set }) }

    Part {
        nested: true
        icon: "=panelpaths"
        text: "Path"
        fold: true
        key: "studio-path"
        Acts {
            of: [
                { text: "Offset Path", id: "vec:object.path.offsetPath", set: [{ key: "offset", name: "Offset", from: -100, to: 100, rest: 10, unit: " px" }, { key: "joins", name: "Corner", kind: "choice", rest: "miter", options: [{ text: "Miter", value: "miter" }, { text: "Corner Radius", value: "round" }, { text: "Bevel", value: "bevel" }] }] },
                { text: "Outline Stroke", tip: "Converts the stroke to a filled path", vec: "object.path.outlineStroke" },
                { text: "Simplify", id: "vec:object.path.simplify", set: [{ key: "level", name: "Curve precision", from: 0, to: 100, rest: 50, unit: "%" }] },
                { text: "Smooth", id: "vec:object.path.smooth", set: [{ key: "level", name: "Smoothness", from: 0, to: 100, rest: 50, unit: "%" }] },
                { text: "Add Anchor Points", vec: "object.path.addAnchorPoints" },
                { text: "Reverse Path Direction", vec: "path.reverse" },
                { text: "Join", vec: "path.join" },
                { text: "Split Into Grid", id: "vec:object.path.splitIntoGrid", set: [{ key: "rows", name: "Rows", from: 1, to: 20, rest: 2 }, { key: "columns", name: "Columns", from: 1, to: 20, rest: 2 }, { key: "gutter", name: "Gutter", from: 0, to: 100, rest: 12, unit: " px" }] },
                { text: "Expand Shape", tip: "Converts live shape properties to a path", vec: "object.expandShape" },
                { text: "Shear", id: "vec:object.shear", set: [{ key: "angle", name: "angle", from: -80, to: 80, rest: 15, unit: "°" }] }
            ]
            onPicked: (i, m) => s.go(m)
        }
    }
    Part {
        nested: true
        icon: "=makeclippingmask"
        text: "Clipping, Compound & Blend"
        fold: true
        key: "studio-compound"
        visible: s.several || s.art.group === true
        Acts {
            of: [
                { text: "Make Clipping Mask", tip: "Uses the topmost object as a clipping path", vec: "object.clippingMask.make", enabled: s.several },
                { text: "Release Clipping Mask", vec: "object.clippingMask.release" },
                { text: "Make Compound Path", tip: "Overlapping areas become transparent", vec: "object.compoundPath.make", enabled: s.several },
                { text: "Release Compound Path", vec: "object.compoundPath.release" },
                { text: "Make Blend", tip: "Creates intermediate steps between objects", id: "vec:object.blend.make", set: [{ key: "steps", name: "Steps", from: 1, to: 60, rest: 5 }], enabled: s.several },
                { text: "Expand Blend", vec: "object.blend.expand" },
                { text: "Make Opacity Mask", tip: "Dark areas of the topmost object hide the artwork below", vec: "transparency.makeOpacityMask", enabled: s.several },
                { text: "Release Opacity Mask", vec: "transparency.releaseOpacityMask" }
            ]
            onPicked: (i, m) => s.go(m)
        }
        Acts { of: [{ text: "Even-Odd Fill Rule", r: "evenOdd" }, { text: "Non-Zero Fill Rule", r: "nonZero" }]; onPicked: (i, m) => s.app.vec("path.setFillRule", { rule: m.r }) }
    }
    Part {
        nested: true
        icon: "=isolategroup"
        text: "Isolate"
        fold: true
        key: "studio-inside"
        Acts {
            of: [
                { text: "Isolate Group", what: "group", tip: "Edits the group in isolation", enabled: s.art.group === true },
                { text: "New Opacity Mask", what: "newMask", tip: "Black hides, white reveals", enabled: !(s.art.mixing && s.art.mixing.mask) },
                { text: "Edit Opacity Mask", what: "mask", tip: "Opens the opacity mask for editing", enabled: !!(s.art.mixing && s.art.mixing.mask) },
                { text: "Edit Envelope Contents", what: "bent", tip: "Edits the original artwork", enabled: /envelope|warp/i.test(String(s.art.kind)) },
                { text: "Edit Clipped Contents", what: "clipped", enabled: s.art.group === true || /clip/i.test(String(s.art.kind)) },
                { text: "Edit Clipping Path", what: "clip", enabled: s.art.group === true || /clip/i.test(String(s.art.kind)) },
                { text: "Edit Symbol", what: "symbol", tip: "Updates all instances", enabled: /symbol/i.test(String(s.art.kind)) },
                { text: "Edit Pattern", what: "pattern", tip: "Edits the pattern tile", enabled: !!s.art.pattern, params: { name: s.art.pattern || "" } }
            ]
            onPicked: (i, m) => s.app.ask("inside", { what: m.what, params: m.params || {} })
        }
    }
    MixParts { nested: true; fold: true; app: s.app }
    Part {
        nested: true
        icon: "=textwrap"
        text: "Text Wrap"
        fold: true
        key: "studio-wrap"
        SwitchLine { name: "Enable Text Wrap"; on: !!s.art.wrap; onToggled: (v) => s.app.vec("object.textWrap." + (v ? "make" : "release")) }
        Offer { visible: !!s.art.wrap; app: s.app; set: [{ key: "offset", name: "Offset", from: -50, to: 200, rest: 6, unit: " px" }, { key: "invert", name: "Invert Wrap", kind: "switch" }]; values: s.art.wrap || ({}); onChanged: (k, v, last) => s.app.live("vec:object.textWrap.options", { [k]: v }, last) }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Affects area type below the object on the same layer."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    readonly property string sort: String(art.kind || "")
    readonly property bool bent: /envelope|warp/i.test(sort)
    readonly property bool again: /repeat/i.test(sort)
    readonly property bool live: /live paint/i.test(sort)
    readonly property var warps: [
        { key: "style", name: "shape", kind: "list", rest: "arc", options: ["arc", "arcLower", "arcUpper", "arch", "bulge", "shellLower", "shellUpper", "flag", "wave", "fish", "rise", "fisheye", "inflate", "squeeze", "twist"].map(v => ({ value: v, text: v.replace(/[A-Z]/g, c => " " + c.toLowerCase()) })) },
        { key: "bend", name: "Bend", from: -100, to: 100, rest: 50, unit: "%" }, { key: "h", name: "Horizontal", from: -100, to: 100, rest: 0, unit: "%" }, { key: "v", name: "Vertical", from: -100, to: 100, rest: 0, unit: "%" }
    ]
    Part {
        nested: true
        icon: "=warp"
        text: "Envelope Distort"
        fold: true
        key: "studio-envelope"
        Acts {
            of: [
                { text: "Make with Warp", id: "vec:object.envelope.makeWithWarp", set: s.warps },
                { text: "Make with Mesh", id: "vec:object.envelope.makeWithMesh", set: [{ key: "rows", name: "Rows", from: 1, to: 20, rest: 4 }, { key: "cols", name: "Columns", from: 1, to: 20, rest: 4 }] },
                { text: "Make with Top Object", tip: "Fits the artwork into the topmost object", vec: "object.envelope.makeWithTopObject", enabled: s.several },
                { text: "Reset with Warp", id: "vec:object.envelope.resetWithWarp", set: s.warps, enabled: s.bent },
                { text: "Release Envelope", tip: "Restores the original artwork", vec: "object.envelope.release", enabled: s.bent },
                { text: "Expand Envelope", tip: "Converts the envelope to paths", vec: "object.envelope.expand", enabled: s.bent }
            ]
            onPicked: (i, m) => s.go(m)
        }
        Offer {
            id: bends
            visible: s.bent
            app: s.app
            property var now: ({})
            readonly property string asks: visible ? "e" + s.app.doc.step : ""
            onAsksChanged: look()
            Component.onCompleted: look()
            function look() { if (asks.length) s.app.engine.ask("peek", { id: "object.envelope.info" }, (v, e) => { if (!e.length) bends.now = v }) }
            set: [{ key: "fidelity", name: "Fidelity", from: 0, to: 100, rest: 50 }, { key: "distortAppearance", name: "Distort Appearance", kind: "switch" }].concat(now.distortAppearance ? [{ key: "distortLinearGradients", name: "Distort Linear Gradients", kind: "switch" }, { key: "distortPatternFills", name: "Distort Pattern Fills", kind: "switch" }] : [])
            values: now
            onChanged: (k, v, last) => s.app.live("vec:object.envelope.options", { [k]: v }, last)
        }
    }
    Part {
        nested: true
        icon: "=gridrepeat"
        text: "Repeat"
        fold: true
        key: "studio-repeat"
        Acts {
            of: [
                { text: "Radial Repeat", id: "vec:object.repeat.radial", set: [{ key: "instances", name: "Instances", from: 2, to: 48, rest: 8 }, { key: "radius", name: "radius", from: 1, to: 1000, unit: " px" }] },
                { text: "Grid Repeat", id: "vec:object.repeat.grid", set: [{ key: "rows", name: "Rows", from: 1, to: 20, rest: 3 }, { key: "cols", name: "Columns", from: 1, to: 20, rest: 3 }, { key: "hSpacing", name: "Horizontal spacing", from: 0, to: 300, unit: " px" }, { key: "vSpacing", name: "Vertical spacing", from: 0, to: 300, unit: " px" }] },
                { text: "Mirror Repeat", id: "vec:object.repeat.mirror", set: [{ key: "angle", name: "Mirror axis", from: 0, to: 180, rest: 90, unit: "°" }, { key: "offset", name: "Offset", from: 0, to: 300, rest: 10, unit: " px" }] },
                { text: "Release Repeat", tip: "Restores the original artwork", vec: "object.repeat.release", enabled: s.again },
                { text: "Expand Repeat", tip: "Converts the instances to paths", vec: "object.repeat.expand", enabled: s.again }
            ]
            onPicked: (i, m) => s.go(m)
        }
    }
    Part {
        nested: true
        icon: "=makelivepaint"
        text: "Live Paint"
        fold: true
        key: "studio-livepaint"
        Acts {
            of: [
                { text: "Make Live Paint", tip: "Every enclosed area can be filled with the Live Paint Bucket", vec: "livePaint.make", enabled: !s.live },
                { text: "Merge Live Paint", mark: "Unite", tip: "Adds the selected paths to the Live Paint group", vec: "livePaint.merge", enabled: s.several },
                { text: "Release Live Paint", vec: "livePaint.release", enabled: s.live },
                { text: "Expand Live Paint", tip: "Converts areas and edges to paths", vec: "livePaint.expand", enabled: s.live },
                { text: "Live Paint Bucket", mark: "tool paintarea", tool: "paintarea" }
            ]
            onPicked: (i, m) => { if (m.tool) s.app.setTool(m.tool); else s.go(m) }
        }
        Offer {
            visible: s.live
            app: s.app
            property var now: ({})
            readonly property string asks: visible ? s.art.id + " " + s.app.doc.step : ""
            onAsksChanged: look()
            Component.onCompleted: look()
            function look() { if (asks.length && s.art.id !== undefined) s.app.engine.ask("peek", { id: "livePaint.info", params: { id: s.art.id } }, (v, e) => { if (!e.length) now = v.gapOptions }) }
            set: [{ key: "detect", name: "Gap Detection", kind: "switch" }].concat(now.detect ? [{ key: "size", name: "Paint Stops At", kind: "list", options: [["small", "Small Gaps"], ["medium", "Medium Gaps"], ["large", "Large Gaps"]].map(o => ({ value: o[0], text: o[1] })) }] : [])
            values: now
            onChanged: (k, v) => s.app.vec("livePaint.gapOptions", { [k]: v })
        }
    }
    Part {
        nested: true
        icon: "=rasterize"
        text: "Rasterize"
        fold: true
        key: "studio-raster"
        Acts {
            of: [
                { text: "Rasterize Object", tip: "Converts the artwork to an image", id: "vec:object.rasterize", set: [{ key: "ppi", name: "Resolution", from: 72, to: 600, rest: 300, unit: " ppi" }, { key: "background", name: "Background", kind: "choice", rest: "transparent", options: [{ text: "Transparent", value: "transparent" }, { text: "White", value: "white" }] }, { key: "padding", name: "Add Around Object", from: 0, to: 100, rest: 0, unit: " px" }] },
                { text: "Object Mosaic", tip: "Converts the selected image to colored tiles", id: "vec:object.createObjectMosaic", set: [{ key: "columns", name: "Columns", from: 1, to: 100, rest: 20 }, { key: "rows", name: "Rows", from: 1, to: 100, rest: 20 }, { key: "spacingX", name: "Horizontal spacing", from: 0, to: 20, rest: 0, unit: " px" }, { key: "spacingY", name: "Vertical spacing", from: 0, to: 20, rest: 0, unit: " px" }, { key: "deleteRaster", name: "Delete Image", kind: "switch", rest: false }], enabled: /image/i.test(s.sort) },
                { text: "Crop Image", mark: "Crop", tip: "Crops the image to its artboard", vec: "object.cropImage", enabled: /image/i.test(s.sort) },
                { text: "Mask Image", mark: "Make Clipping Mask", tip: "Clips the image with a rectangle", vec: "object.maskImage", enabled: /image/i.test(s.sort) }
            ]
            onPicked: (i, m) => s.go(m)
        }
    }
    Part {
        id: chart
        nested: true
        visible: / Graph$/.test(String(s.art.kind || ""))
        icon: "=toolstacked"
        text: "Graph Data"
        property string csv
        onCsvChanged: sheet.text = csv
        // (while its box is still being dragged there is nothing to read yet; the next step has it)
        readonly property string now: visible ? s.app.doc.step + JSON.stringify(s.art.box || 0) : ""
        onNowChanged: if (visible && !sheet.activeFocus) load()
        Component.onCompleted: if (visible) load()
        function load() { s.app.engine.ask("peek", { id: "graph.setData" }, (v, e) => { if (!e.length) csv = v.csv || "" }) }
        Rectangle {
            width: parent.width; height: Math.min(Theme.px(200), Math.max(Theme.px(90), sheet.implicitHeight))
            radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.22); border.width: 1; border.color: sheet.activeFocus ? Theme.primary : Theme.hair
            C.ScrollView {
                anchors.fill: parent
                C.TextArea { id: sheet; objectName: "sheet"; property bool keyTarget: true; color: Theme.textPrimary; selectionColor: Theme.selBg; selectedTextColor: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; Accessible.name: "Graph data, comma-separated, one row per line"; Keys.onEscapePressed: s.app.back(true) }
            }
        }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: /^Pie/.test(String(s.art.kind)) ? "The first row contains the slice names. Each further row is one pie: name and values, comma-separated." : "The first row contains the series names. Each further row is a category: name and values, comma-separated."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Button { compact: true; kind: "primary"; icon: "check"; text: "Apply"; onClicked: s.app.vec("graph.setData", { csv: sheet.text }, () => s.app.back(true)) }
        Acts { of: [["column", "Column"], ["stackedColumn", "Stacked Column"], ["bar", "Bar"], ["line", "Line"], ["area", "Area"], ["pie", "pie"], ["radar", "radar"], ["scatter", "scatter"]].map(a => ({ type: a[0], text: a[1] })); onPicked: (i, m) => s.app.vec("graph.setType", { type: m.type }) }
    }
    Part {
        nested: true
        icon: "=panelselect"
        text: "Select Same"
        fold: true
        key: "studio-same"
        Acts {
            of: [["fillColor", "Fill Color"], ["strokeColor", "Stroke Color"], ["strokeWeight", "Stroke Weight"], ["appearance", "Appearance"], ["shapeType", "Object Type"], ["opacity", "Opacity"], ["graphicStyle", "Graphic Style"], ["symbolInstance", "Symbol Instance"], ["blendingMode", "Blending Mode"], ["fontFamily", "Font Family"], ["fontSize", "Font Size"]].map(a => ({ id: a[0], text: a[1] }))
            onPicked: (i, m) => s.app.vec("select.same." + m.id)
        }
    }
}
