import QtQuick
import Shade

// What the options bar offers besides the tool's own settings: the actions wanted most for what is chosen and
// the tool in hand, a group for each purpose. groups: [{ name, acts: [{ text, mark, icon, tip, id, params, set, on, enabled, run }] }].
// An action is a command of an engine (`id`, dimmed while it can't be used), or `run`.
QtObject {
    id: q
    required property var app
    property bool wanted: true
    readonly property string tool: app.tool
    readonly property var art: app.art
    readonly property var sheet: app.layer && !(app.doc.boards || []).some(b => b.id === app.layer.id) ? app.layer : null      // (an artboard is no layer to work on)
    readonly property var v: app.options
    readonly property bool shapes: art.count > 0 && (tool === "move" || (Tools.all[tool] || {}).art === true)
    readonly property bool lettered: shapes && !!art.text
    readonly property bool nodes: ["node", "pickpoints", "pen", "curve", "addpoint", "droppoint", "turnpoint"].indexOf(tool) >= 0
    readonly property bool marquee: ["rect", "oval", "row", "column", "lasso", "poly", "magnet", "object", "quick", "selbrush", "wand"].indexOf(tool) >= 0
    readonly property bool raster: !!sheet && ["pixels", "smart"].indexOf(sheet.kind) >= 0
    readonly property var board: tool === "board" ? (app.doc.boards || []).find(b => b.id === app.doc.board) || null : null

    function use(m) {
        if (m.run) { m.run(); return }
        if (m.set) { app.useFound({ id: m.id, text: m.text, set: m.set }); return }
        if (m.id.indexOf("vec:") === 0) app.vec(m.id.slice(4), m.params || {}); else app.run(m.id, m.params || {});
    }
    function radius(rest, to) { return [{ key: "radius", name: "radius", from: 1, to: to || 250, rest: rest, unit: " px" }] }
    function toggle(key, text, icon) { return { text: text, icon: icon, on: v[key] === true, run: () => app.engine.ask("opt", { key: key, value: v[key] !== true }) } }

    readonly property var groups: {
        if (!wanted) return [];
        const a = app, l = [], s = sheet, add = (name, ...acts) => { const x = acts.filter(m => !!m); if (x.length) l.push({ name: name, acts: x }) };
        // ── the tools with actions of their own
        if (tool === "crop") {
            add("Crop", { text: "Swap Width and Height", mark: "Portrait / Landscape", run: () => { const c = a.crop, w = Math.min(c.h, a.doc.w), h = Math.min(c.w, a.doc.h); if (a.cropRatio) a.cropRatio = 1 / a.cropRatio; a.setCrop({ x: Math.max(0, Math.min(a.doc.w - w, c.x + (c.w - w) / 2)), y: Math.max(0, Math.min(a.doc.h - h, c.y + (c.h - h) / 2)), w: w, h: h }) } },
                { text: "Reset Crop", icon: "arrow-counter-clockwise", run: () => { a.cropRatio = 0; a.setCrop({ x: 0, y: 0, w: a.doc.w, h: a.doc.h }) } },
                { text: "Delete Cropped Pixels", icon: "trash", tip: "Off: they are kept outside the canvas", on: a.cropDeletes, run: () => a.cropDeletes = !a.cropDeletes });
            return l;
        }
        if (tool === "measure") {
            const some = !!a.doc.ruler;
            add("Measurement", { text: "Straighten Layer", tip: "Rotates the layer until the measured line is level", enabled: some && raster, run: () => a.ask("level") }, { text: "Clear Measurement", icon: "x", enabled: some, run: () => a.ask("unmeasure") });
            return l;
        }
        if (tool === "count" || tool === "sampler") {
            const n = tool === "count" ? (a.doc.counts || []).reduce((n, g) => n + g.at.length, 0) : (a.doc.samplers || []).length;
            add(tool === "count" ? "Count" : "Color Samplers", { text: "Info Panel", mark: "Info", run: () => a.openPage("info") }, { text: tool === "count" ? "Clear Count" : "Clear Samplers", icon: "trash", enabled: n > 0, run: () => a.clearMarks(tool) });
            return l;
        }
        if (tool === "board") {
            const b = board, on = b !== null;
            add("Artboard", { text: "Portrait / Landscape", tip: "Swaps width and height", enabled: on, run: () => a.ask("board", { op: "set", id: b.id, stay: true, box: [b.box[0], b.box[1], b.box[3], b.box[2]] }) },
                { text: "Fit to Artwork Bounds", enabled: on, run: () => a.ask("board", { op: "fit", id: b.id }) },
                { text: "Fit to Selected Art", enabled: on && art.count > 0, run: () => a.ask("board", { op: "set", id: b.id, stay: true, box: art.box.map(n => Math.round(n)) }) },
                { text: "Rearrange All Artboards", enabled: (a.doc.boards || []).length > 1, run: () => a.ask("board", { op: "tidy", columns: Math.ceil(Math.sqrt(a.doc.boards.length)), spacing: 80 }) });
            return l;
        }
        if (v.pressureSize !== undefined) add("Pen Pressure", toggle("pressureSize", "Pressure for Size", "pen-nib"), toggle("pressureOpacity", "Pressure for Opacity", "drop-half"));
        // ── a selection of pixels
        if (a.picked) {
            add("Selection", { text: "Fill", mark: "Fill", tip: "Fills with the foreground color (Alt+Backspace)", id: "edit.fill", params: { contents: "color", color: a.colors.front } },
                { text: "Content-Aware Fill", tip: "Fills the area from its surroundings", id: "edit.contentAwareFill" },
                { text: "Layer via Copy", tip: "Ctrl+J", id: "layer.new.layerViaCopy" }, { text: "Layer via Cut", tip: "Ctrl+Shift+J", id: "layer.new.layerViaCut" },
                { text: "Add Layer Mask", tip: "Reveals only the selected area", id: "layer.layerMask.revealSelection" });
            add("Modify Selection", { text: "Inverse", tip: "Ctrl+Shift+I", id: "select.inverse" }, { text: "Feather…", icon: "circle-dashed", id: "select.modify.feather", set: radius(5) },
                { text: "Expand…", icon: "arrows-out", id: "select.modify.expand", set: radius(5) }, { text: "Contract…", icon: "arrows-in", id: "select.modify.contract", set: radius(5) },
                { text: "Deselect", tip: "Ctrl+Shift+A", run: () => a.ask("none") });
            return l;
        }
        // ── anchor points
        if (nodes && shapes && !lettered) {
            add("Anchor Points", { text: "Convert to Corner", id: "vec:path.convertAnchors", params: { to: "corner" } }, { text: "Convert to Smooth", id: "vec:path.convertAnchors", params: { to: "smooth" } },
                { text: "Remove Anchor Points", tip: "Keeps the path closed", id: "vec:path.removeAnchors" }, { text: "Cut Path at Anchor Points", id: "vec:path.cutAtAnchors" }, { text: "Join", id: "vec:path.join" });
            add("Average", { text: "Align Horizontally", id: "vec:path.average", params: { axis: "horizontal" } }, { text: "Align Vertically", id: "vec:path.average", params: { axis: "vertical" } });
            add("Path", { text: "Simplify", id: "vec:object.path.simplify", set: [{ key: "level", name: "Curve precision", from: 0, to: 100, rest: 50, unit: "%" }] }, { text: "Add Anchor Points", id: "vec:object.path.addAnchorPoints" }, { text: "Reverse Path Direction", id: "vec:path.reverse" });
            return l;
        }
        // ── type
        if (lettered && art.text) {
            const t = art.text, at = t.position ? String(t.position.kind || t.position) : "normal", f = (o) => a.vec("text.setFormat", o);
            add("Character", { text: "All Caps", on: t.all_caps === true, run: () => f({ allCaps: t.all_caps !== true }) }, { text: "Small Caps", on: !!t.small_caps, run: () => f({ smallCaps: !t.small_caps }) },
                { text: "Superscript", on: at === "superscript", run: () => f({ position: at === "superscript" ? "normal" : "superscript" }) }, { text: "Subscript", on: at === "subscript", run: () => f({ position: at === "subscript" ? "normal" : "subscript" }) },
                { text: "Underline", on: t.underline === true, run: () => f({ underline: t.underline !== true }) });
            add("Type", { text: "Create Outlines", tip: "Ctrl+Shift+O", id: "vec:type.createOutlines" }, { text: "Type Panel", mark: "panel type", run: () => a.openPage("type") });
        }
        const ways = tool !== "move" && (Tools.all[tool] || {}).art === true ? [["normal", "Draw Normal", ""], ["behind", "Draw Behind", "New objects go behind the others"], ["inside", "Draw Inside", "New objects are clipped to the selected one"]].map(m => ({ text: m[1], tip: m[2], on: a.doc.drawing === m[0], enabled: m[0] !== "inside" || art.count === 1 || a.doc.drawing === "inside", run: () => a.vec("view.drawMode", { mode: m[0] }) })) : [];
        add("Drawing Mode", ...ways);
        if (shapes) {
            const many = art.count > 1;
            add("Arrange", { text: "Bring to Front", icon: "arrow-line-up", tip: "Ctrl+Shift+]", run: () => a.arrange("bringToFront") }, { text: "Bring Forward", icon: "arrow-up", tip: "Ctrl+]", run: () => a.arrange("bringForward") },
                { text: "Send Backward", icon: "arrow-down", tip: "Ctrl+[", run: () => a.arrange("sendBackward") }, { text: "Send to Back", icon: "arrow-line-down", tip: "Ctrl+Shift+[", run: () => a.arrange("sendToBack") });
            if (many && !lettered) add("Pathfinder", ...[["unite", "Unite"], ["minusFront", "Minus Front"], ["intersect", "Intersect"], ["exclude", "Exclude"], ["divide", "Divide"]].map(p => ({ text: p[1], id: "vec:object.pathfinder." + p[0] })));
            add("Transform", { text: "Flip Horizontal", icon: "flip-horizontal", id: "vec:object.reflect", params: { axis: "vertical" } }, { text: "Flip Vertical", icon: "flip-vertical", id: "vec:object.reflect", params: { axis: "horizontal" } },
                { text: "Rotate 90° Clockwise", icon: "arrow-clockwise", id: "vec:object.rotate", params: { angle: -90 } }, { text: "Transform Again", tip: "Ctrl+Shift+D", id: "vec:object.transformAgain" });
            if (many || art.group === true) add("Group", many ? { text: "Group", tip: "Ctrl+G", run: () => a.group() } : null, art.group === true ? { text: "Ungroup", tip: "Ctrl+Shift+G", id: "vec:object.ungroup" } : null,
                art.group === true ? { text: "Isolate Group", tip: "Edits the group in isolation", run: () => a.ask("inside", { what: "group" }) } : null, many ? { text: "Make Clipping Mask", tip: "Ctrl+7", id: "vec:object.clippingMask.make" } : null);
            if (!lettered) add("Object", { text: "Offset Path", id: "vec:object.path.offsetPath", set: [{ key: "offset", name: "Offset", from: -100, to: 100, rest: 10, unit: " px" }] }, { text: "Outline Stroke", tip: "Converts the stroke to a filled path", id: "vec:object.path.outlineStroke" });
            add("Similar Objects", { text: "Select Similar Objects", mark: "Similar", tip: "Selects all objects with the same appearance", id: "vec:select.same.appearance" }, { text: "Global Edit", tip: "Edits all similar objects at once", on: a.doc.alike === true, run: () => a.vec("select.globalEdit") },
                { text: "Recolor Artwork", mark: "Color Guide", run: () => a.openPage("recolor") });
            return l;
        }
        // ── a layer
        if (tool === "move" && a.together === null && s && !a.drawing) {
            const own = s.kind !== "adjustment" && s.kind !== "group";
            if (own) add("Transform", { text: "Flip Horizontal", icon: "flip-horizontal", id: "edit.transform.flipHorizontal" }, { text: "Flip Vertical", icon: "flip-vertical", id: "edit.transform.flipVertical" },
                { text: "Rotate 90° Clockwise", icon: "arrow-clockwise", id: "edit.transform.rotate90Cw" }, { text: "Warp", run: () => a.startPull("warp", 3, 3) });
            add("Masks", { text: s.mask ? "Delete Layer Mask" : "Add Layer Mask", run: () => a.toggleMask() }, { text: s.clipped ? "Release Clipping Mask" : "Create Clipping Mask", mark: "Make Clipping Mask", tip: "Ctrl+Alt+G", on: s.clipped === true, run: () => a.run("layer.setProps", { layer: s.id, clipped: !s.clipped }) });
            if (raster) add("Image", { text: "Remove Background", id: "layer.removeBackground" }, { text: "Select Subject", id: "select.subject" });
            add("Adjustments", { text: "Levels", icon: "=panelhistogram", tip: "Ctrl+L", run: () => a.adjust("levels") }, { text: "Curves", icon: "=toolcurve", tip: "Ctrl+M", run: () => a.adjust("curves") }, { text: "Hue/Saturation", icon: "palette", tip: "Ctrl+U", run: () => a.adjust("hueSaturation") });
            if (s.kind === "smart") add("Smart Object", { text: "Edit Contents", run: () => a.ask("dive", { layer: s.id }) });
            else if (s.kind === "pixels") add("Smart Object", { text: "Convert to Smart Object", id: "layer.smartObjects.convertToSmartObject" });
            return l;
        }
        // ── nothing is chosen
        if (tool === "move" && a.together === null) {
            add("Document", { text: "Document Setup", mark: "Document Setup", run: () => a.openPage("canvas") }, { text: "New Artboard", icon: "=toolboard", run: () => a.ask("board", { op: "add" }) }, { text: "Place Embedded…", icon: "image", run: () => a.choosePicture() });
            add("View", { text: "Rulers", icon: "ruler", tip: "Ctrl+R", on: a.rulers, run: () => a.rulers = !a.rulers }, { text: "Grid", icon: "grid-four", tip: "Ctrl+'", on: a.mesh, run: () => a.mesh = !a.mesh }, { text: "Guides", mark: "Guides & Snapping", tip: "Ctrl+;", on: a.guidesShown, run: () => a.guidesShown = !a.guidesShown },
                { text: "Smart Guides", icon: "magnet", on: a.smart, run: () => a.smart = !a.smart }, { text: "Snap to Pixel", mark: "Align to Pixel Grid", on: a.toPixel, run: () => a.toPixel = !a.toPixel }, { text: "Outline View", tip: "F7", on: a.outline, run: () => a.outline = !a.outline });
        }
        return l;
    }
    // (only the engines' commands are asked about)
    readonly property var asked: groups.reduce((l, g) => l.concat(g.acts.filter(m => !!m.id).map(m => m.id)), [])
    readonly property string now: asked.length ? app.moment + asked.join() : ""
    onNowChanged: if (now.length) app.askCan(asked)
    function can(m) { return m.enabled !== false && (!m.id || app.cannot[m.id] === undefined) }
    // (a key said in the tip goes behind the name, anything else under it)
    function tip(m) {
        const t = Theme.cap(m.text), why = m.id ? app.cannot[m.id] : undefined;
        if (why !== undefined && why.length) return t + "\n" + app.plain(why);
        return !m.tip ? t : /^(Ctrl|Alt|Shift|F[0-9])/.test(m.tip) ? t + " (" + m.tip + ")" : t + "\n" + m.tip;
    }
    function face(m) { return Signs.has(m.mark || m.text) ? Signs.name(m.mark || m.text) : m.icon || "dots-three" }
}
