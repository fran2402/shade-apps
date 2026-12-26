import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Properties of whatever is chosen: objects, a selection, an artboard, a layer, or the document when
// nothing is. (What the tool can be set to is in the options bar.)
PanelPage {
    id: page
    required property var app
    readonly property var art: app.art
    readonly property var chosen: app.layer
    readonly property var t: Tools.all[app.tool] || ({ text: "", icon: "cursor" })
    readonly property var board: chosen ? (app.doc.boards || []).find(b => b.id === (app.tool === "board" ? app.doc.board : chosen.id)) || null : null
    readonly property bool bare: board === null && !shapes && (app.tool === "crop" || chosen === null)
    readonly property bool shapes: app.tool !== "board" && art.count > 0 && app.tool !== "crop"

    Loader { width: parent.width; active: page.board !== null; visible: active; sourceComponent: BoardParts { app: page.app; m: page.board || ({ id: -1, name: "", box: [0, 0, 1, 1], paper: "" }) } }
    // ── nothing is chosen: the document
    Part {
        visible: page.bare && (page.app.picked === null || page.app.tool === "crop")
        icon: "=paneldocument"
        text: "Document"
        Pairs { model: [{ name: "W", value: page.app.said(page.app.doc.w) }, { name: "H", value: page.app.said(page.app.doc.h) }]; enabled: false; opacity: 0.8 }
        Item {
            width: parent.width; height: Theme.px(28)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Units"; font.pixelSize: Theme.fsSmall }
            Drop { anchors.right: parent.right; width: Theme.px(190); implicitWidth: 0; implicitHeight: Theme.px(28); searchable: false; options: page.app.units.map(u => page.app.unitName(u)); current: page.app.unitName(page.app.unit); onPicked: (i) => page.app.unit = page.app.units[i] }
        }
        SwitchLine { name: "Rulers"; on: page.app.rulers; onToggled: (v) => page.app.rulers = v }
        SwitchLine { name: "Grid"; on: page.app.mesh; onToggled: (v) => page.app.mesh = v }
        SwitchLine { name: "Smart Guides"; on: page.app.smart; onToggled: (v) => page.app.smart = v }
        Choices { list: true; columns: 1; model: [{ text: "Guides & Snapping Panel", icon: "caret-right" }]; onPicked: page.app.openPage("guides") }
        Choices { columns: 2; model: [{ text: "Document Setup…", run: () => page.app.openPage("canvas") }, { text: "Edit Artboards", tip: "Artboard Tool", run: () => page.app.setTool("board") }, { text: "Preferences…", run: () => page.app.preferences() }, { text: "Place Embedded…", run: () => page.app.choosePicture() }]; onPicked: (i, m) => m.run() }
    }
    Part {
        visible: page.shapes && !!page.art.box
        icon: "=freetransform"
        text: "Transform"
        Pairs {
            readonly property var b: page.art.box || [0, 0, 0, 0]
            function n(v) { return page.app.said(v) }
            model: [{ name: "X", value: n(b[0]) }, { name: "Y", value: n(b[1]) }, { name: "W", value: n(b[2]) }, { name: "H", value: n(b[3]) }]
            onTyped: (i, t) => { const v = page.app.meant(t); page.app.vec(i < 2 ? "object.move" : "object.setBounds", i === 0 ? { dx: v - b[0], dy: 0 } : i === 1 ? { dx: 0, dy: v - b[1] } : i === 2 ? { width: v, reference: 0 } : { height: v, reference: 0 }) }
        }
        Choices {
            flat: true
            columns: 6
            model: [["horizontal", "left", "align-left", "Horizontal Align Left"], ["horizontal", "center", "align-center-horizontal", "Horizontal Align Center"], ["horizontal", "right", "align-right", "Horizontal Align Right"], ["vertical", "top", "align-top", "Vertical Align Top"], ["vertical", "center", "align-center-vertical", "Vertical Align Center"], ["vertical", "bottom", "align-bottom", "Vertical Align Bottom"]]
                .map(a => ({ axis: a[0], way: a[1], icon: a[2], tip: Theme.cap(a[3]) }))
            onPicked: (i, m) => page.app.align(m.axis, m.way)
        }
        Choices {
            flat: true
            columns: 6
            model: [["arrange.bringToFront", "arrow-line-up", "Bring to Front"], ["arrange.bringForward", "arrow-up", "Bring Forward (Ctrl+])"], ["arrange.sendBackward", "arrow-down", "Send Backward (Ctrl+[)"], ["arrange.sendToBack", "arrow-line-down", "Send to Back"],
                    ["group", "=group", "Group (Ctrl+G)"], ["ungroup", "=ungroup", "Ungroup (Ctrl+Shift+G)"]].map((a, i) => ({ id: a[0], icon: a[1], tip: a[2], enabled: i === 4 ? page.art.count > 1 : i === 5 ? page.art.group === true : true }))
            onPicked: (i, m) => page.app.vec("object." + m.id)
        }
        Choices { list: true; columns: 1; model: [{ text: "Align & Transform Panel", icon: "caret-right" }]; onPicked: page.app.openPage("place") }
    }
    // ── shapes
    Part {
        visible: page.shapes || page.t.art === true
        icon: "=appearance"
        text: page.shapes ? "Appearance" : "Default Appearance"
        context: page.shapes ? (page.art.count > 1 ? page.art.count + " objects" : String(page.art.kind || "").replace(/[<>]/g, "")) : ""
        tools: [
            SmallButton { visible: page.shapes; icon: "=addnewstroke"; tip: "Add New Stroke"; onClicked: rows.add("stroke") },
            SmallButton { visible: page.shapes; icon: "=addnewfill"; tip: "Add New Fill"; onClicked: rows.add("fill") },
            SmallButton { visible: page.shapes; icon: "caret-right"; tip: "Appearance Panel"; onClicked: page.app.openPage("look") }
        ]
        // (one fill and one stroke are told by the lines under it)
        StackList { id: rows; visible: page.shapes && ["fill", "stroke"].some(k => stack.filter(i => i.kind === k).length > 1); app: page.app }
        ColorLine { app: page.app; name: "fill"; canBeNone: true; current: page.app.fill; onPicked: (v, last) => page.app.setColor("fill", v, last) }
        FadeParts { visible: page.shapes && page.app.fill !== ""; app: page.app; bare: true }
        ColorLine { app: page.app; name: "Stroke"; canBeNone: true; current: page.app.stroke; onPicked: (v, last) => page.app.setColor("stroke", v, last) }
        SizeLine {
            visible: page.shapes && page.app.stroke.length > 0
            app: page.app
            name: "Weight"; looks: ""; unit: " px"; least: 0.1; most: 1000
            sizes: [0.25, 0.5, 1, 1.5, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 30, 40, 60, 80, 120, 200]
            size: page.art.line ? page.art.line.width : 1
            set: (v) => ["vec:stroke.set", { weight: v }]
        }
        SlideLine { visible: page.shapes; app: page.app; name: "Opacity"; from: 0; to: 100; resetTo: 100; format: (v) => Math.round(v) + "%"; value: page.art.opacity === undefined ? 100 : page.art.opacity; act: (v) => ["vec:transparency.set", { opacity: v }] }
        Offer {
            readonly property var live: page.art.live || ({})
            readonly property string what: live.shape || ""
            visible: page.shapes && set.length > 0
            app: page.app
            set: what === "rectangle" ? [{ key: "radius", name: "Corner", from: 0, to: Math.max(1, Math.round(Math.min(live.w, live.h) / 2)), rest: 0, unit: " px" }]
               : what === "polygon" ? [{ key: "sides", name: "sides", from: 3, to: 20 }]
               : what === "star" ? [{ key: "points", name: "Anchor Points", from: 3, to: 30 }] : []
            values: what === "rectangle" ? { radius: live.radii[0] } : live
            onChanged: (k, v, last) => page.app.live("vec:object.setLiveShape", { [k]: v }, last)
        }
        Pairs {
            id: each
            readonly property var r: page.shapes && page.art.live && page.art.live.shape === "rectangle" ? page.art.live.radii : []
            visible: r.length === 4
            columns: 4
            model: r.map((v, i) => ({ name: ["TL", "TR", "BR", "BL"][i], value: +Number(v).toFixed(1) }))
            onTyped: (i, v) => page.app.vec("object.setLiveShape", { radius: Math.max(0, v), corners: [i] })
        }
        Choices {
            visible: each.visible && each.r.some(v => v > 0)
            columns: 3
            model: [{ text: "Round", kind: "round" }, { text: "Inverted Round", kind: "invertedRound" }, { text: "Chamfer", kind: "chamfer" }]
            onPicked: (i, m) => page.app.vec("object.setLiveShape", { kind: m.kind })
        }
    }
    Part {
        visible: page.shapes && !!page.art.line && page.app.stroke.length > 0
        icon: "=panelstroke"
        text: "Stroke"
        fold: true
        key: "studio-line"
        Loader { width: parent.width; active: parent.visible; sourceComponent: LineParts { app: page.app } }
    }
    LetterParts { visible: page.shapes && !!page.art.text || ["text", "areatext", "pathtext"].indexOf(page.app.tool) >= 0; app: page.app }
    UniteParts { visible: page.shapes && page.art.count > 1; app: page.app }

    Loader { width: parent.width; active: page.shapes; visible: active; sourceComponent: ShapeParts { app: page.app } }

    // ── what is selected of the pixels
    Part {
        visible: page.app.picked !== null && page.app.tool !== "crop"
        icon: "=panelselect"
        text: "Selection"
        context: page.app.picked ? page.app.picked[2] + " × " + page.app.picked[3] : ""
        Acts {
            of: [{ text: "fill", tip: "Fills with the foreground color", run: () => page.app.run("edit.fill", { contents: "color", color: page.app.colors.front }) },
                    { text: "Content-Aware Fill", tip: "Fills the area from its surroundings", run: () => page.app.run("edit.contentAwareFill") },
                    { text: "Add Layer Mask", tip: "Reveals only the selected area", run: () => page.app.run("layer.layerMask.revealSelection") },
                    { text: "Layer via Copy", tip: "Ctrl+J", run: () => page.app.run("layer.new.layerViaCopy") },
                    { text: "Inverse", tip: "Ctrl+Shift+I", run: () => page.app.run("select.inverse") },
                    { text: "Deselect", tip: "Ctrl+Shift+A", run: () => page.app.engine.ask("none") }]
            onPicked: (i, m) => m.run()
        }
        Acts {
            of: [{ text: "Stroke…", set: [{ key: "width", name: "Weight", from: 1, to: 250, rest: 4, unit: " px" }, { key: "color", name: "color", kind: "color", rest: page.app.colors.front }, { key: "location", name: "Location", kind: "choice", rest: "center", options: [{ text: "Inside", value: "inside" }, { text: "Center", value: "center" }, { text: "Outside", value: "outside" }] }], id: "edit.stroke" },
                    { text: "Select and Mask…", tip: "Refines hair, fur and soft edges", id: "refine", set: [] },
                    { text: "Border…", id: "select.modify.border", set: [{ key: "radius", name: "Weight", from: 1, to: 200, rest: 10, unit: " px" }] },
                    { text: "Smooth Selection…", id: "select.modify.smooth", set: [{ key: "radius", name: "radius", from: 1, to: 200, rest: 10, unit: " px" }] },
                    { text: "Similar", tip: "Adds similar colors throughout the image", id: "select.similar", set: [{ key: "tolerance", name: "tolerance", from: 0, to: 255, rest: 32 }] },
                    { text: "Save Selection", tip: "Stores it as an alpha channel", id: "select.saveSelection", set: [] },
                    { text: "Define Brush Preset", tip: "Dark areas paint, white is transparent", id: "brush", set: [] }]
            onPicked: (i, m) => { if (m.id === "refine") page.app.refine(); else if (m.id === "brush") page.app.run("edit.defineBrushPreset", { name: "My brush " + (page.app.tips.length + 1) }, () => { page.app.lookUp(); page.app.setTool("brush"); page.app.say("Added to the brush presets", "done") }); else if (m.set.length) page.app.tryOut(m, page.app.rests(m.set)); else page.app.run(m.id, {}, () => page.app.say("Selection saved. Use Load Selection to restore it.", "done")) }
        }
        Pairs {
            columns: 3
            model: [{ name: "Feather", value: "–" }, { name: "Expand", value: "–" }, { name: "Contract", value: "–" }]
            onTyped: (i, v) => { if (v > 0) page.app.run("select.modify." + ["feather", "expand", "contract"][i], { radius: v }) }
        }
    }

    Part {
        visible: !page.shapes && page.chosen !== null && ["object", "quick", "wand", "rect", "oval", "lasso", "poly"].indexOf(page.app.tool) >= 0
        icon: "=toolobject"
        text: "Select"
        Acts {
            of: [{ text: "subject", id: "select.subject", set: [] }, { text: "sky", id: "select.sky", set: [{ key: "threshold", name: "Threshold", from: 0, to: 100, rest: 50 }, { key: "softness", name: "Softness", from: 0, to: 100, rest: 50 }] },
                    { text: "Color Range…", id: "select.colorRange", set: [{ key: "color", name: "color", kind: "color", rest: page.app.colors.front }, { key: "fuzziness", name: "Fuzziness", from: 0, to: 200, rest: 40 }] },
                    { text: "Tonal Range…", id: "select.colorRange", set: [{ key: "select", name: "Select", kind: "list", rest: "highlights", options: [["highlights", "Highlights"], ["midtones", "Midtones"], ["shadows", "Shadows"], ["skinTones", "Skin Tones"], ["reds", "reds"], ["yellows", "yellows"], ["greens", "greens"], ["cyans", "cyans"], ["blues", "blues"], ["magentas", "magentas"]].map(o => ({ value: o[0], text: o[1] })) }] },
                    { text: "Focus Area…", id: "select.focusArea", set: [{ key: "range", name: "In-focus range", from: 0, to: 1, step: 0.01, rest: 0.5 }] },
                    { text: "Luminosity", tip: "Selects by brightness", id: "select.loadLuminosity", set: [] },
                    { text: "Layer Transparency", id: "select.loadSelection", params: { channel: "transparency" }, set: [] },
                    { text: "Load Selection", tip: "Loads the last saved selection", id: "kept", set: [] }]
            onPicked: (i, m) => {
                if (m.id === "kept") page.app.engine.ask("run", { id: "channel.list" }, (v, e) => { const l = v && v.alpha || []; if (e.length || !l.length) page.app.say("No saved selections"); else page.app.run("select.loadSelection", { channel: l[l.length - 1].name }) });
                else if (m.set.length) page.app.tryOut(m, page.app.rests(m.set)); else page.app.run(m.id, m.params || {});
            }
        }
    }

    // ── the Clone Stamp's source, seen another way
    Part {
        id: from
        property var m: ({ width: 100, height: 100, rotation: 0, flipH: false, flipV: false })
        function look() { page.app.engine.ask("run", { id: "cloneSource.list" }, (v, e) => { if (!e.length) m = v.sources[v.active] }) }
        function put(p) { page.app.engine.ask("run", { id: "cloneSource.set", params: p }, (v, e) => { if (e.length) page.app.say(page.app.plain(e), "warn"); look() }) }
        visible: page.app.tool === "clone"
        onVisibleChanged: if (visible) look()
        Component.onCompleted: if (visible) look()
        icon: "=clonesource"
        text: "Clone Source"
        SlideLine { name: "Scale"; from: 10; to: 400; step: 1; resetTo: 100; format: (v) => Math.round(v) + "%"; value: from.m.width; onDone: (v) => from.put({ width: Math.round(v), height: Math.round(v) }) }
        SlideLine { name: "Rotate"; from: -180; to: 180; step: 1; resetTo: 0; bipolar: true; format: (v) => Math.round(v) + "°"; value: from.m.rotation; onDone: (v) => from.put({ rotation: Math.round(v) }) }
        SwitchLine { name: "Flip Horizontal"; on: from.m.flipH === true; onToggled: (v) => from.put({ flipH: v }) }
        SwitchLine { name: "Flip Vertical"; on: from.m.flipV === true; onToggled: (v) => from.put({ flipV: v }) }
        Choices { columns: 1; model: [{ text: "Reset Transform" }]; onPicked: page.app.engine.ask("run", { id: "cloneSource.resetTransform" }, () => from.look()) }
    }

    // ── the layer
    Part {
        id: lies
        readonly property var b: page.chosen && page.chosen.box ? page.chosen.box : [0, 0, 0, 0]
        visible: page.chosen !== null && !page.shapes && page.board === null && page.app.tool !== "crop" && b[2] > 0 && page.app.kind !== "adjustment"
        icon: "=freetransform"
        text: "Transform"
        Pairs {
            model: ["X", "Y", "W", "H"].map((n, i) => ({ name: n, value: page.app.said(lies.b[i]) }))
            onTyped: (i, t) => { const v = Math.round(page.app.meant(t)); if (i < 2) page.app.run("layer.translate", { dx: i ? 0 : v - lies.b[0], dy: i ? v - lies.b[1] : 0 }); else if (v > 0) page.app.run("edit.transform", { [i === 2 ? "scaleX" : "scaleY"]: v / lies.b[i] * 100, reference: "topLeft" }) }
        }
        Choices {
            flat: true
            columns: 4
            model: [["edit.transform.flipHorizontal", "flip-horizontal", "Flip Horizontal"], ["edit.transform.flipVertical", "flip-vertical", "Flip Vertical"], ["edit.transform.rotate90Ccw", "arrow-counter-clockwise", "Rotate 90° Counter Clockwise"], ["edit.transform.rotate90Cw", "arrow-clockwise", "Rotate 90° Clockwise"]].map(a => ({ id: a[0], icon: a[1], tip: a[2] }))
            onPicked: (i, m) => page.app.run(m.id)
        }
    }
    Loader { width: parent.width; active: page.chosen !== null && page.board === null && !page.shapes && page.app.tool !== "crop"; visible: active; sourceComponent: LayerParts { app: page.app } }
    Part {
        visible: page.board === null && ["pixels", "smart", "vector", "fill", "text", "shape"].indexOf(page.app.kind) >= 0 && !page.shapes && page.app.tool !== "crop"
        icon: "lightning"
        text: "Quick Actions"
        Acts {
            visible: ["pixels", "smart", "vector"].indexOf(page.app.kind) >= 0
            of: [{ text: "Warp", tip: "Reshapes the layer with a 3 × 3 grid", k: ["warp", 3, 3] }, { text: "Warp 5 × 5", tip: "Reshapes the layer with a 5 × 5 grid", k: ["warp", 5, 5] }, { text: "Perspective Warp", tip: "Corrects the perspective of a plane", k: ["lean", 1, 1] }, { text: "Vanishing Point", tip: "Pastes the clipboard onto a perspective plane", k: ["lay", 1, 1] }]
            onPicked: (i, m) => page.app.startPull(...m.k)
        }
        Choices {
            readonly property string kind: page.app.kind
            list: true
            columns: 1
            model: [
                kind === "pixels" || kind === "smart" ? { text: "Remove Background", icon: "=removebackground", run: () => page.app.run("layer.removeBackground") } : null,
                kind === "pixels" || kind === "smart" ? { text: "Select Subject", icon: "=subject", run: () => page.app.run("select.subject") } : null,
                kind === "pixels" ? { text: "Image Trace", icon: "=paneltrace", tip: "Creates a vector layer from the pixels", run: () => page.app.ask("trace", { colors: 12 }) } : null,
                kind !== "pixels" && kind !== "group" && kind !== "adjustment" && kind !== "filter" ? { text: "Rasterize Layer", icon: "=rasterize", tip: "Converts to pixels. Shapes and text are no longer editable.", run: () => page.app.run("layer.rasterize.layer") } : null
            ].filter(m => m !== null)
            onPicked: (i, m) => m.run()
        }
    }
    Commands { visible: page.lay("pixels"); app: page.app; group: "matting"; fold: true }
    Commands { visible: page.lay("smart"); app: page.app; group: "smart"; fold: true }
    Commands { visible: page.lay("smart"); app: page.app; group: "stack"; fold: true }
    function lay(kind) { return chosen !== null && board === null && !shapes && app.tool !== "crop" && app.kind === kind }
}
