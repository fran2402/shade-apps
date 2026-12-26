import QtQuick
import Shade
import ShadeOffice

// A part made of commands: what they are called, what they can be set to and whether they can be used
// now is what the engines say.
Part {
    id: c
    required property var app
    required property string group
    readonly property var groups: ({
        same: ["Select Same", "=panelselect", ["vec:select.same.appearance", "vec:select.same.appearanceAttribute", "vec:select.same.blendingMode", "vec:select.same.fillAndStroke", "vec:select.same.fillColor", "vec:select.same.opacity", "vec:select.same.strokeColor", "vec:select.same.strokeWeight", "vec:select.same.shapeType", "vec:select.same.symbolInstance", "vec:select.same.fontFamily", "vec:select.same.fontFamilyStyle", "vec:select.same.fontSize", "vec:select.same.textFillColor", "vec:select.same.textStrokeColor"]],
        object: ["Select Object", "=objecttype", ["vec:select.object.allOnSameLayers", "vec:select.object.directionHandles", "vec:select.object.brushStrokes", "vec:select.object.clippingMasks", "vec:select.object.openPaths", "vec:select.object.strayPoints", "vec:select.object.textObjects", "vec:select.object.pointText", "vec:select.object.areaText", "vec:select.object.notAlignedToPixelGrid", "vec:select.nextAbove", "vec:select.nextBelow"]],
        layers: ["Select Layers", "=panellayers", ["select.allLayers", "select.deselectLayers", "layer.selectLinkedLayers", "layer.hideLayers", "layer.lockLayers", "layer.linkLayers"]],
        anchors: ["Anchor Points", "=panelpaths", ["vec:addon.pathtools.smooth", "vec:addon.pathtools.corner", "vec:addon.pathtools.equalize", "vec:addon.pathtools.addPoints", "vec:addon.pathtools.crossings", "vec:path.removeAnchors", "vec:path.averageJoin", "vec:addon.pathtools.close", "vec:addon.pen.closeJoin", "vec:addon.cleanup.simplify", "vec:addon.cleanup.rejoin"]],
        dashes: ["Dashes & Centerline", "=divideintodashes", ["vec:addon.pathtools.divideDashes", "vec:addon.pathtools.expandDashes", "vec:addon.pathtools.centerline"]],
        around: ["Construct Shapes", "=boundingrectangle", ["vec:addon.pathtools.boundingRectangle", "vec:addon.pathtools.boundingCircle", "vec:addon.pathtools.inscribedCircle", "vec:addon.pathtools.shape.basicShape", "vec:addon.pathtools.shape.convert", "vec:object.shape.convertToShape"]],
        cutting: ["Cutting", "=divideobjectsbelow", ["vec:object.path.divideObjectsBelow", "vec:addon.cutting.bridges", "vec:addon.cutting.weed", "vec:addon.cutting.nest", "vec:object.createTrimMarks"]],
        cleanup: ["Clean Up", "=cleanup", ["vec:object.path.cleanUp", "vec:addon.cleanup.deepUngroup", "vec:addon.cleanup.releaseAll", "vec:object.makePixelPerfect", "vec:object.flattenTransparency"]],
        compound: ["Compound Shape", "=makecompoundshape", ["vec:object.compoundShape.make", "vec:object.compoundShape.setMode", "vec:object.compoundShape.release", "vec:object.compoundShape.expand", "vec:object.pathfinder.trap"]],
        weave: ["Intertwine & Objects on Path", "=makeintertwine", ["vec:object.intertwine.make", "vec:object.intertwine.edit", "vec:object.intertwine.release", "vec:object.objectsOnPath.attach", "vec:object.objectsOnPath.expand"]],
        blend: ["Blend Options", "=blend", ["vec:object.blend.options", "vec:object.blend.replaceSpine", "vec:object.blend.reverseSpine", "vec:object.blend.reverseFrontToBack", "vec:object.blend.release"]],
        arrange: ["Arrange Objects", "=sortobjects", ["vec:addon.arrange.grid", "vec:addon.arrange.offset", "vec:addon.arrange.size", "vec:addon.arrange.swap", "vec:addon.arrange.replace", "vec:addon.arrange.sort", "vec:addon.arrange.groupOverlapping", "vec:addon.arrange.groupRows", "vec:addon.arrange.markBounds", "vec:addon.arrange.randomizeOpacity"]],
        halftone: ["Halftone & Mesh", "=vectorhalftone", ["vec:object.vectorHalftone", "vec:object.mesh.create", "vec:object.mesh.expand"]],
        colors: ["Edit Colors", "=panelswatches", ["vec:edit.colors.adjustBalance", "vec:edit.colors.saturate", "vec:edit.colors.invert", "vec:edit.colors.toGrayscale", "vec:edit.colors.toCMYK", "vec:edit.colors.toRGB", "vec:edit.colors.blendFrontToBack", "vec:edit.colors.blendHorizontally", "vec:edit.colors.blendVertically", "vec:edit.colors.overprintBlack", "vec:addon.color.fillToStroke", "vec:addon.color.strokeToFill", "vec:addon.color.randomFill"]],
        type: ["Type Tools", "=paneltype", ["vec:addon.cleanup.breakText", "vec:addon.cleanup.joinText", "vec:addon.cleanup.combineText", "vec:addon.cleanup.splitText", "vec:addon.cleanup.removeBreaks", "vec:addon.cleanup.alignInPlace", "vec:addon.cleanup.resetTextTransform", "vec:addon.type.textTweaker", "vec:addon.type.numbers", "vec:addon.type.releasePath", "vec:type.fillPlaceholder"]],
        matting: ["Matting", "=defringe", ["layer.matting.defringe", "layer.matting.colorDecontaminate", "layer.matting.removeBlackMatte", "layer.matting.removeWhiteMatte", "layer.layerMask.fromTransparency", "edit.definePattern"]],
        smart: ["Smart Object", "=smartobject", ["layer.smartObjects.newSmartObjectViaCopy", "layer.smartObjects.resetTransform", "layer.smartObjects.convertToLayers", "layer.smartObjects.rasterize", "layer.smartFilter.disableSmartFilters", "layer.smartFilter.clearSmartFilters"]],
        stack: ["Stack Mode", "=smartobject", ["layer.smartObjects.stackMode.none", "layer.smartObjects.stackMode.mean", "layer.smartObjects.stackMode.median", "layer.smartObjects.stackMode.minimum", "layer.smartObjects.stackMode.maximum", "layer.smartObjects.stackMode.range", "layer.smartObjects.stackMode.summation", "layer.smartObjects.stackMode.standardDeviation", "layer.smartObjects.stackMode.variance", "layer.smartObjects.stackMode.entropy"]],
        style: ["Layer Style", "=addlayerstyle", ["layer.layerStyle.scaleEffects", "layer.layerStyle.hideAllEffects", "layer.layerStyle.createLayer", "layer.rasterize.layerStyle"]]
    })
    // where the engine's name says too little outside its menu
    readonly property var names: ({
        "vec:addon.pathtools.addPoints": "Add Points", "vec:addon.pathtools.crossings": "Points at Crossings", "vec:addon.cleanup.simplify": "Simplify Anchors", "vec:addon.pathtools.expandDashes": "Expand Dashes",
        "vec:addon.pathtools.boundingRectangle": "Bounding Rectangle", "vec:addon.pathtools.boundingCircle": "Bounding Circle", "vec:addon.pathtools.inscribedCircle": "Inscribed Circle", "vec:addon.pathtools.shape.convert": "To Parametric",
        "vec:object.compoundShape.make": "Make Compound Shape", "vec:object.compoundShape.release": "Release Compound Shape", "vec:object.compoundShape.expand": "Expand Compound Shape",
        "vec:object.intertwine.make": "Make Intertwine", "vec:object.intertwine.edit": "Edit Intertwine", "vec:object.intertwine.release": "Release Intertwine", "vec:object.objectsOnPath.attach": "Attach to Path", "vec:object.objectsOnPath.expand": "Expand Objects on Path", "vec:object.blend.release": "Release Blend", "layer.layerMask.fromTransparency": "Mask from Transparency", "layer.rasterize.layerStyle": "Rasterize Layer Style"
    })
    readonly property var g: groups[group]
    property var list: []
    readonly property string now: open && visible ? app.doc.step + ":" + (app.layer ? app.layer.id : "") + ":" + app.art.count + ":" + (app.art.id || "") + ":" + (app.art.points || 0) + ":" + group : ""
    onNowChanged: if (now.length) app.learn(g[2])
    Component.onCompleted: if (now.length) app.learn(g[2])
    readonly property var known: app.known
    onKnownChanged: { const l = g[2].map(id => known[id]).filter(x => !!x); if (l.length) list = l }
    icon: g[1]
    text: g[0]
    key: "studio-cmd-" + group
    Acts {
        visible: c.group !== "stack"
        of: c.group === "stack" ? [] : c.list.map(x => ({ text: names[x.id] || x.text, tip: x.can === false && x.why ? c.app.plain(x.why) : "", enabled: x.can !== false, c: x }))
        onPicked: (i, m) => c.app.useFound(m.c)
    }
    // (one of them at a time: how the pictures in it are made into one)
    Drop {
        visible: c.group === "stack"
        width: parent.width; implicitHeight: Theme.px(28)
        anchors.verticalCenter: undefined
        searchable: false
        placeholder: "Choose a Stack Mode"
        enabled: c.list.some(x => x.can !== false)
        options: c.group === "stack" ? c.list.map(x => ({ text: x.text, value: x.id })) : []
        onPicked: (i, v) => c.app.useFound(c.list.find(x => x.id === v))
    }
}
