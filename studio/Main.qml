import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeStudio

// shade studio: one document of pixels and shapes, laid out as Photoshop and Illustrator are: the options
// bar on top, tools at the left, the canvas in the middle, panel groups at the right. PhotoCraft's and VectorCraft's
// engines work on the same layers (engine/); here is what the parts of the window share.
Window {
    id: win
    width: Store.number("studio/width", 1500)
    height: Store.number("studio/height", 940)
    minimumWidth: 720
    minimumHeight: 520
    visible: true
    color: Theme.windowTint
    title: (doc.dirty ? "• " : "") + (doc.open ? doc.name || "Untitled" : "") + (doc.open ? " — " : "") + "Studio"

    // ── the document: one of several, each in an engine of its own. `office` is the one that is shown
    Native { id: native; window: win }
    readonly property var pen: native
    readonly property var board_: board
    property var office: native.first
    property var docs: [{ engine: native.first }]
    property int tab: 0
    readonly property var engine: office
    function keepPlace() { Object.assign(docs[tab], { zoom: board.zoom, origin: Qt.point(board.origin.x, board.origin.y), fitted: board.fitted, turn: board.turn, flipped: board.flipped, page: page, lower: lower }) }
    function goTab(i) {
        if (i === tab && !home) return;
        settleFilter();
        if (tool === "crop") office.ask("tool", { name: "move" });
        if (i === tab) { home = false; return }
        keepPlace();
        solo = false;
        home = false;
        showTab(i);
    }
    // (the panel is made anew: its pictures belong to the engine they were asked of)
    function showTab(i) {
        const d = docs[i];
        changing = true;
        tab = i;
        office = d.engine;
        if (d.zoom) { board.flipped = d.flipped; board.turn = d.turn; board.zoom = d.zoom; board.origin = d.origin; board.fitted = d.fitted; if (d.fitted) board.fit(); page = d.page; lower = d.lower === undefined ? "layers" : d.lower }
        else { board.flipped = false; board.turn = 0; board.fit(); page = "edit" }
        look();
        changing = false;
        back(true);
    }
    property bool changing: false
    // where the next document goes: here when nothing is, else in a tab of its own; `fail` takes that away again
    function room(then) {
        if (!doc.open) { then(() => {}); return }
        const was = tab;
        keepPlace();
        const e = native.another();
        e.ask("offers", {});
        docs = docs.concat([{ engine: e }]);
        showTab(docs.length - 1);
        then(() => win.dropTab(docs.findIndex(d => d.engine === e), was));
    }
    function dropTab(i, to) {
        if (i < 0) return;
        const e = docs[i].engine, left = docs.filter((_, k) => k !== i);
        if (!left.length) { office.ask("close", {}, answer()); return }
        const next = to !== undefined ? Math.min(to, left.length - 1) : tab === i ? Math.min(i, left.length - 1) : tab > i ? tab - 1 : tab;
        if (tab !== i) keepPlace();
        docs = left;
        if (tab === i) showTab(next); else tab = next;
        native.drop(e);
    }
    function closeTab(i) { if (i !== tab) goTab(i); home = false; leaveDoc(() => { office.ask("forget"); dropTab(tab) }) }
    function stepTab(by) { if (docs.length > 1) goTab((tab + by + docs.length) % docs.length) }
    readonly property var doc: office.state.doc || ({ open: false, dirty: false, w: 0, h: 0 })
    readonly property var layers: office.state.layers || []
    readonly property var layer: office.state.layer || null
    readonly property string kind: layer ? layer.kind : ""
    readonly property var objects: office.state.objects || []
    readonly property var art: office.state.together ? { count: 0 } : office.state.art || { count: 0 }
    readonly property var colors: office.state.colors || ({ front: "#000000", back: "#ffffff" })
    readonly property var history: office.state.history || ({ steps: [], at: 0 })
    readonly property var picked: office.state.picked || null
    readonly property string fill: typeof art.fill === "string" ? art.fill : ""
    readonly property string stroke: typeof art.stroke === "string" ? art.stroke : ""
    readonly property string says: office.state.says || ""
    onSaysChanged: if (says.length) say(plain(says))
    property var offers: ({})
    readonly property string inside: office.state.inside || ""      // what of a shape is worked on: its mask, a pattern …
    function leaveInside(keep) { settleFilter(); ask(inside.length ? "outside" : "rise", { keep: keep }) }

    // ── ways of looking. Outlines belong to the engine, the rest is only here
    property bool outline: false
    onOutlineChanged: look()
    function look() { office.ask("look", { outline: outline }) }
    property bool overview: Store.flag("studio/overview", false)
    onOverviewChanged: Store.setValue("studio/overview", overview)
    property bool second: false
    property bool notes: true
    readonly property var blendModes: ["Normal", "Multiply", "Darken", "Color Burn", "Screen", "Lighten", "Color Dodge", "Linear Burn", "Linear Dodge (Add)", "Overlay", "Soft Light", "Hard Light", "Vivid Light", "Linear Light", "Pin Light", "Hard Mix", "Dissolve", "Darker Color", "Lighter Color", "Difference", "Exclusion", "Subtract", "Divide", "Hue", "Saturation", "Color", "Luminosity"]

    // ── Quick Access: the commands kept in the title bar, as they were found by Search: { id, text, icon, set }
    property var pinned: { try { return JSON.parse(Store.value("studio/pinned", "")) } catch (e) { return [{ id: "own:Paste in Place", text: "Paste in Place", icon: "clipboard" }, { id: "vec:object.transformAgain", text: "Transform Again", icon: "=transformagain" }, { id: "own:Smart Guides", text: "Smart Guides", icon: "magnet" }, { id: "own:Outline View", text: "Outline View", icon: "=outlineview" }] } }
    onPinnedChanged: { Store.setValue("studio/pinned", JSON.stringify(pinned)); if (moment.length) askCan(pinned.map(p => p.id).filter(i => i.indexOf("own:") !== 0)) }
    onMomentChanged: askCan(pinned.map(p => p.id).filter(i => i.indexOf("own:") !== 0))
    function pin(m) { pinned = pinned.some(p => p.id === m.id) ? pinned.filter(p => p.id !== m.id) : pinned.concat([{ id: m.id, text: Theme.cap(m.text), icon: Signs.has(m.text) ? Signs.name(m.text) : m.icon, set: m.c ? m.c.set : undefined }]).slice(-10) }
    function usePinned(p) { if (p.id.indexOf("own:") === 0) { const m = find.own().find(x => x.id === p.id); if (m) m.run() } else useFound({ id: p.id, text: p.text, set: p.set || [] }) }
    function pinOn(p) { return ({ "own:Rulers": rulers, "own:Grid": mesh, "own:Guides": guidesShown, "own:Smart Guides": smart, "own:Snap to Pixel": toPixel, "own:Outline View": outline, "own:Quick Mask": doc.masking === true })[p.id] === true }
    function movePin(i, by) { const l = pinned.slice(), t = i + by; if (t < 0 || t >= l.length) return; l.splice(t, 0, l.splice(i, 1)[0]); pinned = l }

    function offerPin(item, i) {
        menu.show(item, 0, item.height, [{ text: "Move Left", icon: "arrow-left", enabled: i > 0, run: () => win.movePin(i, -1) }, { text: "Move Right", icon: "arrow-right", enabled: i < pinned.length - 1, run: () => win.movePin(i, 1) }, null,
            { text: "Remove from Quick Access", icon: "x", run: () => win.pin(win.pinned[i]) }]);
    }
    function quickMask() { run("select.editInQuickMaskMode") }
    function fade() { tryOut({ id: "edit.fade", text: "Fade", set: [{ key: "opacity", name: "Opacity", from: 0, to: 100, rest: 100, unit: "%" }, { key: "mode", name: "Mode", kind: "list", rest: "normal", options: Tools.blends }] }, { opacity: 100, mode: "normal" }) }
    function copyMerged() { ask("copyMerged", {}, (v) => { copied = Date.now() + ":" + tab; native.copyOut(v.png, "", copied); docs.forEach(d => d.clip = d.engine === office); say("Merged copy on the clipboard", "done") }) }
    function copyCode(what) { run(what === "css" ? "layer.copyCSS" : "layer.copySvg", {}, (v) => { Os.copy(v[what]); say(what === "css" ? "CSS copied" : "SVG code copied", "done") }) }
    function clearMarks(what) { if (what === "count") run("count.clear", { group: "all" }); else run("view.colorSamplers.clear") }
    function addNote(p) { notes = true; run("notes.add", { x: Math.round(p.x), y: Math.round(p.y) }, () => Qt.callLater(() => board.openNote((doc.notes || []).length - 1))) }

    // ── what sizes are said in. The picture itself is always pixels
    property string unit: Store.value("studio/unit", "px")
    onUnitChanged: Store.setValue("studio/unit", unit)
    readonly property var units: ["px", "mm", "cm", "in", "pt"]
    function unitOf(u, dpi) { return ({ px: 1, mm: dpi / 25.4, cm: dpi / 2.54, "in": dpi, pt: dpi / 72 })[u] || 1 }
    readonly property real perUnit: unitOf(unit, doc.dpi || 72)
    function said(px, dpi) { const v = px / (dpi ? unitOf(unit, dpi) : perUnit); return +v.toFixed(unit === "px" ? 2 : unit === "in" ? 3 : 2) }
    function meant(v, dpi) { return v * (dpi ? unitOf(unit, dpi) : perUnit) }

    // ── keys that can be changed: the tools' and this window's own
    property var ownKeys: { try { return JSON.parse(Store.value("studio/keys", "{}")) } catch (e) { return {} } }
    onOwnKeysChanged: { Store.setValue("studio/keys", JSON.stringify(ownKeys)); Tools.keys = ownKeys }
    function key(name, usual) { const k = ownKeys[name]; return k === undefined ? usual : k }
    readonly property bool canFilter: ["pixels", "smart", "vector", "text", "shape"].indexOf(kind) >= 0

    // ── one set of tools and panels for every layer. What is asked for goes by the layer that is chosen
    readonly property bool drawing: kind === "vector"
    property bool solo: false               // only the shapes are shown
    onSoloChanged: office.ask("solo", { on: solo })
    readonly property string chosen: layer ? layer.id + ":" + kind : ""
    // (the eraser and the magic wand are for pixels or for shapes, as the layer is)
    onChosenChanged: {
        if (!layer || kind === "group") return;
        if (!drawing) solo = false;
        if (Tools.fit(tool, kind) !== tool) office.ask("tool", { name: Tools.fit(tool, kind) });
    }
    // ── the panels: one of the upper ones over one of the lower ones, each to be put away by its button
    readonly property var dock: [["edit", "=panelproperties", "Properties"], ["adjust", "=paneladjustments", "Adjustments"], ["filter", "=panelfilters", "Filters"], ["effect", "=addlayerstyle", "Layer Styles"], null,
        ["look", "=appearance", "Appearance"], ["stroke", "=panelstroke", "Stroke"], ["fade", "=panelgradient", "Gradient"], ["mix", "=paneltransparency", "Transparency"], null,
        ["type", "=paneltype", "Type"], ["textstyles", "=paneltextstyles", "Text Styles"], null,
        ["place", "=panelalign", "Align & Transform"], ["unite", "=panelpathfinder", "Pathfinder"], ["paths", "=panelpaths", "Path Tools"], ["selects", "=panelselect", "Select"], ["trace", "=paneltrace", "Image Trace"], ["guides", "=panelguides", "Guides & Snapping"], null,
        ["swatches", "=panelswatches", "Swatches"], ["recolor", "=panelcolorguide", "Color Guide"], ["brushes", "=panelbrushes", "Brushes"], null,
        ["navigator", "=panelnavigator", "Navigator"], ["info", "=panelinfo", "Info"], ["history", "=panelhistory", "History & Actions"], ["motion", "=paneltimeline", "Timeline"], null,
        ["canvas", "=paneldocument", "Document Setup"], ["assets", "=panelassets", "Asset Export"], ["print", "=panelprint", "Print & Color Management"]]
    readonly property var lowers: [["layers", "=panellayers", "Layers"], ["channels", "=panelchannels", "Channels"], ["boards", "=panelartboards", "Artboards"]]
    function isFoot(name) { return lowers.some(p => p[0] === name) }
    // the libraries' things in the theme's colors, or as they were made
    property bool themed: Store.flag("studio/themed", true)
    onThemedChanged: Store.setValue("studio/themed", themed)
    readonly property var kitTint: themed ? { dark: String(Theme.base), light: String(Theme.textPrimary), hues: [Theme.primary, Theme.secondary, Theme.tertiary, Theme.red, Theme.orange, Theme.yellow, Theme.green].map(c => String(c)) } : undefined
    property bool dockWide: Store.flag("studio/dockWide", false)    // with the panels' names
    onDockWideChanged: Store.setValue("studio/dockWide", dockWide)
    property bool upper: true               // the upper panel is out
    property string lower: "layers"         // the lower one: layers, channels, boards, or none

    function peek(id, params, then) { office.ask("peek", { id: id, params: params || {} }, (v, e) => { if (e.length) say(plain(e), "warn"); else then(v) }) }

    // ── the tool in hand
    readonly property string tool: office.state.tool ? office.state.tool.name : "move"
    readonly property var options: office.state.tool ? office.state.tool.options : ({})
    readonly property bool full: visibility === Window.FullScreen
    property string page: "edit"            // edit, adjust, filter, effect, history, canvas
    property bool rulers: Store.flag("studio/rulers", true)
    onRulersChanged: Store.setValue("studio/rulers", rulers)
    // ── what helps to place things: each document's engine is told
    property bool guidesShown: true
    property bool guidesLocked: false
    property bool smart: Store.flag("studio/smart", true)           // Smart Guides
    property bool toGrid: false
    property bool toPixel: Store.flag("studio/toPixel", false)
    property bool widgets: Store.flag("studio/widgets", true)       // Live Corners and the handles like them
    onSmartChanged: Store.setValue("studio/smart", smart)
    onToPixelChanged: Store.setValue("studio/toPixel", toPixel)
    onWidgetsChanged: Store.setValue("studio/widgets", widgets)
    property bool taskBar: Store.flag("studio/taskBar", true)       // the Contextual Task Bar
    onTaskBarChanged: Store.setValue("studio/taskBar", taskBar)
    readonly property var aids: ({ smart: smart, guides: guidesShown, grid: toGrid ? cell : 0, pixel: toPixel, corners: widgets })
    onAidsChanged: office.ask("aids", aids)
    onOfficeChanged: office.ask("aids", aids)
    property bool mesh: false               // a grid over the picture, `cell` pixels wide
    property int cell: Store.number("studio/cell", 50)
    onCellChanged: Store.setValue("studio/cell", cell)

    // ── what things align to: each other, the artboard, or the one clicked once more, which is the key one
    property string alignTo: "selection"
    readonly property var together: office.state.together || null       // several layers are chosen: { count, key }
    readonly property var keyOne: together ? together.key : art.key || null
    readonly property bool several: together !== null || art.count > 1
    function setKey(id) { if (together) ask("keylayer", id ? { id: id } : {}); else vec("select.key", id ? { id: id } : {}) }
    function align(axis, way) {
        const to = keyOne === null && alignTo === "artboard" ? "artboard" : "auto";
        // one layer, and no selection to align it to: to its artboard, or the canvas
        if (together || !art.count && !picked && layer) ask("align", { axis: axis, way: way, to: together ? to : "artboard" });
        else if (art.count) vec("object.align", { [axis]: way, to: to });
        else run("layer.align." + (axis === "horizontal" ? { left: "leftEdges", center: "horizontalCenters", right: "rightEdges" } : { top: "topEdges", center: "verticalCenters", bottom: "bottomEdges" })[way]);
    }
    property bool showPanel: Store.flag("studio/panel", true)
    readonly property bool panelShown: showPanel && (upper || lower.length > 0) && !full && width >= Theme.px(760)
    // shapes have a fill and an outline, brushes a color and a second one
    readonly property bool colorsArt: Tools.all[tool].art === true || art.count > 0
    function setTool(name) {
        if (!doc.open) return;
        settleFilter();
        if (name === "crop") { cropRatio = 0; crop = picked ? { x: picked[0], y: picked[1], w: picked[2], h: picked[3] } : { x: 0, y: 0, w: doc.w, h: doc.h } }
        if (name === "leancrop" && layers.some(l => ["text", "smart", "vector"].indexOf(l.kind) >= 0)) say("Perspective Crop works with pixel, shape and fill layers only. Rasterize the other layers first.", "warn");
        office.ask("tool", { name: Tools.fit(name, kind) });
        back(true);
    }
    function openPage(name) {
        showPanel = true;
        if (isFoot(name)) { lower = name; return }
        upper = true;
        if (page !== name) settleFilter();
        page = name;
    }
    // (from its button: again puts it away)
    function showPage(name) {
        if (!panelShown || (isFoot(name) ? lower !== name : page !== name || !upper)) openPage(name);
        else if (isFoot(name)) lower = "";
        else { settleFilter(); upper = false }
    }
    function togglePanels() { if (!upper && !lower.length) { upper = true; lower = "layers"; showPanel = true } else showPanel = !showPanel }
    function sizeBrush(by) { const s = Number(options.size); if (s) office.ask("opt", { key: "size", value: Math.max(1, Math.min(5000, Math.max(by > 1 ? s + 1 : 0, Math.round(s * by)))) }) }

    // ── what is asked of it; what goes wrong is said
    function say(m, kind) { toast.show(m, kind) }
    function plain(e) { return Theme.cap(String(e).trim().replace(/^command `[^`]*` is not available right now: /i, "").replace(/^invalid parameters for `[^`]*`: /i, "")) }
    property int waiting: 0                 // what was asked and isn't done: said when it takes long
    onWaitingChanged: if (!waiting) { slow.stop(); slow.done = false } else if (!slow.running && !slow.done) slow.start()
    function answer(then) { waiting++; return (v, e) => { waiting--; if (e.length) say(plain(e), "warn"); else if (then) then(v) } }
    function ask(what, arg, then) { settleFilter(); office.ask(what, arg || {}, answer(then)) }
    function run(id, params, then) { settleFilter(); office.ask("run", { id: id, params: params || {} }, answer(then)) }
    function vec(id, params, then) { settleFilter(); office.ask("vec", { id: id, params: params || {} }, answer(then)) }
    // a value while it is dragged: the newest as soon as the one before it is done, all of them one step.
    // id: a command, or vec:<a command>, effect:<its place>, color:<which>, :opt. open: more of them may come
    property var sliding: ({ busy: false, next: null })
    function live(id, params, last, open) {
        const s = sliding;
        s.next = [id, params, last, open];
        if (s.busy) return;
        s.next = null;
        s.busy = true;
        const at = id.indexOf(":"), what = at < 0 ? "run" : id.slice(0, at), rest = id.slice(at + 1);
        const arg = at < 0 ? { id: id, params: params, again: true } : what === "vec" || what === "fx" ? { id: rest, params: params, again: true } : what === "effect" ? { index: Number(rest), params: params, again: true }
                  : what === "color" ? { which: rest, value: params.value, again: true } : params;
        office.ask(what.length ? what : rest, arg, (v, e) => {
            s.busy = false;
            if (open && filter) filterSays = e.length ? win.plain(e.replace(/^invalid parameters for `[^`]*`: /, "")) : "";
            else if (e.length) { s.next = null; win.say(win.plain(e), "warn") }
            if (last && !open) office.ask("still");
            if (s.next) win.live(s.next[0], s.next[1], s.next[2], s.next[3]);
        });
    }

    // ── colors
    function pickColor(item, now, none, then) { colorCard.show(item, now || "", none, then) }
    function setColor(which, v, last) { settleFilter(); live("color:" + which, { value: v.length ? v : null }, last) }
    function plainColors() { if (!colorsArt) { run("tools.defaultColors"); return } ask("color", { which: "fill", value: "#ffffff" }, () => ask("color", { which: "stroke", value: "#000000" })) }
    function swapColors() {
        const a = colorsArt ? ["fill", fill, "stroke", stroke] : ["front", colors.front, "back", colors.back];
        ask("color", { which: a[0], value: a[3].length ? a[3] : null }, () => ask("color", { which: a[2], value: a[1].length ? a[1] : null }));
    }
    function pickAt(p) {
        office.ask("pick", { x: p.x, y: p.y, c: p.c }, (v) => { if (v) office.ask("color", { which: art.count > 0 ? (p.alt ? "stroke" : "fill") : p.alt ? "back" : "front", value: v }) });
    }

    // ── a filter being tried: another one, or other values, take its place until it is kept
    property var filter: null               // { id, text, set }
    property var filterValues: ({})
    property string filterSays: ""          // what it still needs
    function rests(set) { const v = {}; for (const c of set) { if (c.rest === undefined || c.rest === null) continue; if (c.at === undefined) v[c.key] = c.rest; else { v[c.key] = v[c.key] || (typeof c.at === "string" ? {} : []); v[c.key][c.at] = c.rest } } return v }
    function tryOut(f, v) { filter = f; filterValues = v; filterSays = ""; showPanel = true; upper = true; live(f.id, v, true, true) }
    function useFilter(f) { settleFilter(); if (!f.set.length) { run(f.id); return } tryOut(f, rests(f.set)) }
    // (only what is changed is said: the engine knows the rest better)
    // what the panels' commands are and whether they can be used now: asked for all of them at once, as
    // each time goes through everything both engines can do
    property var known: ({})
    property var unsure: ({})
    function learn(ids) { for (const i of ids) unsure[i] = true; learning.restart() }
    Timer {
        id: learning
        interval: 90
        onTriggered: {
            if (win.filter !== null) return;
            const ids = Object.keys(win.unsure);
            win.unsure = {};
            if (ids.length) win.office.ask("some", { ids: ids }, (v, e) => { if (e.length) return; const k = {}; for (const x of v) k[x.id] = x; win.known = Object.assign({}, win.known, k) });
        }
    }
    // (as above, for buttons that only have to know that much: what can't be done now, and why)
    readonly property string moment: doc.step + ":" + (layer ? layer.id : "") + ":" + layers.length + ":" + art.count + ":" + (art.id || "") + ":" + (art.points || 0) + ":" + (picked ? 1 : 0) + ":" + inside
    property var cannot: ({})
    property var doubts: ({})
    function askCan(ids) { for (const i of ids) doubts[i] = true; doubting.restart() }
    Timer {
        id: doubting
        interval: 60
        onTriggered: {
            if (win.filter !== null) return;
            const ids = Object.keys(win.doubts);
            win.doubts = {};
            if (ids.length) win.office.ask("can", { ids: ids }, (v, e) => { if (e.length) return; const k = Object.assign({}, win.cannot); for (const i of ids) delete k[i]; win.cannot = Object.assign(k, v) });
        }
    }
    function useFound(c) { const at = c.id.indexOf(":"); settleFilter(); if (c.set.length) tryOut(c, {}); else if (at < 0) run(c.id); else ask(c.id.slice(0, at), { id: c.id.slice(at + 1), params: {} }) }
    function tuneFilter(k, v, last) { const n = Object.assign({}, filterValues); n[k] = v; filterValues = n; if (pull) pullNow(last); else live(filter.id, n, last, true) }
    function dropFilter() { filter = null; office.ask("untry") }
    function settleFilter() { if (filter) { filter = null; office.ask("still") } }
    onFilterChanged: { if (filter === null) { learning.restart(); if (Object.keys(doubts).length) doubting.restart() } if (!filter || filter.id !== (pull ? pull.id : "")) pull = null }

    // ── a layer pulled into shape by its points: tried like a filter, until it is kept.
    // { id, kind, cols, rows, points, src }
    property var pull: null
    function startPull(kind, cols, rows) {
        settleFilter();
        const b = layer && layer.box[2] > 0 ? layer.box : [0, 0, doc.w, doc.h], inset = kind === "warp" ? 0 : 0.2;
        const pts = [];
        for (let r = 0; r <= rows; r++) for (let c = 0; c <= cols; c++) pts.push([b[0] + b[2] * (inset + (1 - 2 * inset) * c / cols), b[1] + b[3] * (inset + (1 - 2 * inset) * r / rows)]);
        const id = ({ warp: "edit.transform.warp", lean: "edit.perspectiveWarp", lay: "filter.vanishingPoint" })[kind];
        pull = { id: id, kind: kind, cols: cols, rows: rows, points: pts, box: b, src: null };
        filter = { id: id, text: ({ warp: "Warp", lean: "Perspective Warp", lay: "Vanishing Point" })[kind], pull: true,
                   set: kind === "lay" ? [{ key: "width", name: "Size", from: 1, to: 300, rest: 100, unit: "%" }, { key: "across", name: "Horizontal", from: -100, to: 100, rest: 0, unit: "%" }, { key: "down", name: "Vertical", from: -100, to: 100, rest: 0, unit: "%" }] : [] };
        filterValues = rests(filter.set);
        filterSays = ({ warp: "Drag the control points to reshape the layer.", lean: "Place the four points on a plane of the image, then click Warp.", lay: "Drag the four points to the corners of the target plane." })[kind];
        showPanel = true;
        upper = true;
        back(true);
        if (kind === "lay") pullTo(pts, false);
    }
    function pullStage() { pull = Object.assign({}, pull, { src: pull.src ? null : pull.points }); filterSays = pull.src ? "Drag the points to adjust the perspective." : "Place the four points on a plane of the image."; if (!pull.src) office.ask("untry") }
    function pullTo(points, last) { pull = Object.assign({}, pull, { points: points }); pullNow(last) }
    function pullNow(last) {
        const p = pull, q = p.points, w = p.cols + 1;
        if (p.kind === "warp") {
            // the net's curves go softly through the points: a third of the way to the next, along both directions
            const bend = (l) => { const o = []; for (let i = 0; i < l.length; i++) { const t = (k) => { const a = l[Math.max(0, k - 1)], b = l[Math.min(l.length - 1, k + 1)], d = k > 0 && k < l.length - 1 ? 6 : 3; return [(b[0] - a[0]) / d, (b[1] - a[1]) / d] }; o.push(l[i]); if (i + 1 < l.length) { const a = t(i), b = t(i + 1); o.push([l[i][0] + a[0], l[i][1] + a[1]], [l[i + 1][0] - b[0], l[i + 1][1] - b[1]]) } } return o };
            const lines = []; for (let r = 0; r <= p.rows; r++) lines.push(bend(q.slice(r * w, r * w + w)));
            const down = lines[0].map((_, c) => bend(lines.map(l => l[c])));
            const all = []; for (let r = 0; r < down[0].length; r++) for (let c = 0; c < down.length; c++) all.push(down[c][r]);
            live(p.id, { style: "custom", rect: [p.box[0], p.box[1], p.box[0] + p.box[2], p.box[1] + p.box[3]], mesh: { us: Array.from({ length: w }, (_, i) => i / p.cols), vs: Array.from({ length: p.rows + 1 }, (_, i) => i / p.rows), points: all } }, last, true);
            return;
        }
        const four = (l) => [l[0], l[1], l[3], l[2]];
        if (p.kind === "lean") { if (p.src) live(p.id, { planes: [{ src: four(p.src), dst: four(q) }] }, last, true); return }
        const v = filterValues;
        live(p.id, { planes: [{ corners: four(q) }], paste: [{ plane: 0, at: [(v.across || 0) / 100, (v.down || 0) / 100], width: (v.width || 100) / 100 }], newLayer: true }, last, true);
    }
    property var patterns: []
    property var tips: []
    function lookUp() {
        office.ask("run", { id: "pattern.list" }, (v, e) => { if (!e.length) patterns = v });
        office.ask("run", { id: "brush.presets.list" }, (v, e) => { if (!e.length) tips = v.presets });
    }
    onDocOpenedChanged: if (doc.open) lookUp()
    readonly property bool docOpened: doc.open === true
    function loadBrushes() { choose("open", ["--title", "Import Brushes", "--accept", "load", "--filters", JSON.stringify([{ name: "Brushes", globs: ["*.abr"] }]), here], (p) => win.run("brush.presets.importAbr", { path: p }, (r) => { lookUp(); win.setTool("brush"); say(r.imported + " brushes imported", "done") })) }
    function loadLook() { choose("open", ["--title", "Load 3D LUT", "--accept", "load", "--filters", JSON.stringify([{ name: "3D LUTs", globs: ["*.cube", "*.3dl", "*.look"] }]), here], (p) => { win.run(kind === "adjustment" && layer.adjustment.kind === "colorLookup" ? "layer.setAdjustment" : "layer.newAdjustmentLayer.colorLookup", { file: p }, () => openPage("adjust")) }) }
    function findSome(words) { find.show(words) }
    readonly property var marks: ({ red: String(Theme.red), orange: String(Theme.orange), yellow: String(Theme.yellow), green: String(Theme.green), blue: "#61afef", violet: "#c678dd", gray: "#7f848e" })
    function offerFills(item) {
        const l = [["solidColor", "Solid Color…", "paint-bucket", { color: colors.front }], ["gradient", "Gradient…", "gradient", { from: colors.front, to: colors.back }], ["pattern", "Pattern…", "checkerboard", {}]].map(a => ({ text: a[1], icon: a[2], run: () => { openPage("edit"); run("layer.newFillLayer." + a[0], a[3]) } }))
            .concat([null], (offers.adjustments || []).filter(x => x.id.indexOf("rawDevelop") < 0).map(x => ({ text: x.text + "…", icon: "circle-half-tilt", run: () => { openPage("adjust"); run(x.id, x.start) } })));
        menu.show(item, 0, -(l.length - 1) * Theme.px(28) - Theme.px(24), l);
    }
    function showExport() { exportCard.open() }

    // ── what the panels and the bars share
    readonly property bool busy: slow.done
    function percent(z) { return (z < 0.1 ? (z * 100).toFixed(1) : +(z * 100).toFixed(z < 1 ? 1 : 0)) + "%" }
    readonly property string modeName: (({ Rgb: "RGB", Cmyk: "CMYK", Lab: "Lab", Grayscale: "Gray", Gray: "Gray", Bitmap: "Bitmap" })[doc.mode] || String(doc.mode || "RGB")) + "/" + (doc.bits || 8)
    function unitName(u) { return ({ px: "Pixels", mm: "Millimeters", cm: "Centimeters", "in": "Inches", pt: "Points" })[u] }
    function preferences() { prefs.open() }
    property string picking: ""             // what a new selection does with the old one: "" (takes its place), add, subtract, intersect
    function refine() { const m = { text: "Select and Mask…", tip: "Refines hair, fur and soft edges", id: "select.refineEdge", set: [{ key: "radius", name: "Radius", from: 0, to: 250, rest: 8, unit: " px" }, { key: "smartRadius", name: "Smart Radius", kind: "switch", rest: true }, { key: "smooth", name: "Smooth", from: 0, to: 100, rest: 0 }, { key: "feather", name: "Feather", from: 0, to: 100, rest: 0, unit: " px" }, { key: "contrast", name: "Contrast", from: 0, to: 100, rest: 0, unit: "%" }, { key: "shiftEdge", name: "Shift Edge", from: -100, to: 100, rest: 0, unit: "%" }] }; tryOut(m, rests(m.set)) }
    // where chosen objects lie and how large they are: x, y, width, height by number
    function placeArt(i, t) { const v = meant(t), b = art.box; vec(i < 2 ? "object.move" : "object.setBounds", i === 0 ? { dx: v - b[0], dy: 0 } : i === 1 ? { dx: 0, dy: v - b[1] } : i === 2 ? { width: v, reference: 0 } : { height: v, reference: 0 }) }
    function chooseBoard(id) { ask("choose", { id: id }) }
    function goBoard(b) { chooseBoard(b.id); goTo_(b.box) }
    function sizeBoard(m, i, v) { const b = m.box.slice(); b[i] = Math.round(meant(v)); ask("board", { op: "set", id: m.id, box: b, stay: i > 1 }) }
    function dropBoard(id) { ask("choose", { id: id }, () => run("layer.delete")) }
    function offerBoards(item, list) { menu.show(item, 0, -Math.min(list.length, 12) * Theme.px(28) - Theme.px(16), list.slice(0, 12).map(b => ({ text: b.name, raw: true, icon: "file", run: () => win.goBoard(b) }))) }
    function offerStyles(item) { const l = offers.effects || []; menu.show(item, 0, -l.length * Theme.px(28) - Theme.px(16), l.map(x => ({ text: x.text + "…", icon: "sparkle", run: () => { win.openPage("effect"); win.run(x.id, win.rests(x.set)) } }))) }

    // ── the crop, in the canvas' pixels
    property var crop: ({ x: 0, y: 0, w: 1, h: 1 })
    property real cropRatio: 0
    property bool cropDeletes: false
    function setCrop(r) { crop = r }
    function setCropRatio(q) {
        cropRatio = q;
        if (!q) return;
        const c = crop, w = Math.min(c.w, c.h * q), h = w / q;
        crop = { x: c.x + (c.w - w) / 2, y: c.y + (c.h - h) / 2, w: w, h: h };
    }
    function keepCrop() {
        const c = crop;
        run("image.crop", { x: Math.round(c.x), y: Math.round(c.y), width: Math.max(1, Math.round(c.w)), height: Math.max(1, Math.round(c.h)), deleteCroppedPixels: cropDeletes }, () => win.setTool("move"));
    }

    // ── layers
    property bool styleCopied: false
    function group() { if (art.count > 1) vec("object.group"); else run("layer.groupLayers") }
    function ungroup() { if (art.count > 0) vec("object.ungroup"); else run("layer.ungroupLayers") }
    function duplicate() { if (art.count > 0) vec("edit.duplicate", { dx: 10, dy: 10 }); else run("layer.duplicate") }
    function arrange(way) { if (art.count > 0) vec("object.arrange." + way); else run("layer.arrange." + way) }
    // (a new one is what the brush paints on next)
    function toggleMask() { if (!layer) return; if (layer.mask) run("layer.layerMask.delete"); else run("layer.layerMask." + (picked ? "revealSelection" : "revealAll"), {}, () => office.ask("mask", { on: true })) }
    function layerMenu(item, x, y, m, rename) {
        menu.show(item, x, y, [
            { text: "Rename Layer", icon: "pencil-simple", run: rename },
            { text: "Duplicate Layer", icon: "copy", key: "Ctrl+J", run: () => win.run("layer.duplicate") },
            { text: "Group Layers", icon: "=newgroup", key: "Ctrl+G", run: () => win.run("layer.groupLayers") },
            m.kind === "group" ? { text: "Ungroup", icon: "folder-dashed", key: "Ctrl+Shift+G", run: () => win.run("layer.ungroupLayers") } : undefined,
            null,
            { text: m.clipped ? "Release Clipping Mask" : "Create Clipping Mask", icon: "arrow-elbow-left", run: () => win.run("layer.setProps", { layer: m.id, clipped: !m.clipped }) },
            m.kind === "smart" || m.kind === "vector" ? { text: "Edit Contents", icon: "arrow-elbow-down-right", run: () => win.ask("dive", { layer: m.id }) } : undefined,
            { text: m.mask ? "Delete Layer Mask" : "Add Layer Mask", icon: "=addlayermask", run: () => win.toggleMask() },
            { text: "Copy Layer Style", icon: "copy", enabled: m.effects > 0, run: () => { win.run("layer.layerStyle.copyLayerStyle"); win.styleCopied = true } },
            win.styleCopied ? { text: "Paste Layer Style", icon: "sparkle", run: () => win.run("layer.layerStyle.pasteLayerStyle") } : undefined,
            m.kind !== "vector" && m.kind !== "smart" ? { text: "Convert to Smart Object", icon: "cube", run: () => win.run("layer.smartObjects.convertToSmartObject") } : undefined,
            { text: m.locked ? "Unlock" : "Lock Layer", icon: m.locked ? "lock-open" : "lock-simple", run: () => win.run("layer.setProps", { layer: m.id, locked: !m.locked }) },
            null,
            { text: "Label Color…", icon: "tag", run: () => Qt.callLater(() => menu.show(item, x, y, [{ text: "None", run: () => win.run("layer.setLabelColor", { layer: m.id, color: "none" }) }].concat(Object.keys(marks).map(k => ({ text: k, icon: "circle-half", run: () => win.run("layer.setLabelColor", { layer: m.id, color: k }) }))))) },
            { text: "Blending Options…", icon: "=blendingoptions", run: () => { Store.setValue("office/open/studio-blending", true); win.openPage("effect") } },
            m.kind === "group" ? { text: "Merge Group", icon: "=merge", run: () => win.run("layer.mergeGroup") } : { text: "Merge Down", icon: "=merge", run: () => win.run("layer.mergeDown") },
            { text: "Merge Visible", icon: "stack-simple", key: "Ctrl+Shift+E", run: () => win.run("layer.mergeVisible") },
            { text: "Stamp Visible", icon: "=stampvisible", key: "Ctrl+Alt+Shift+E", run: () => win.run("layer.stampVisible") },
            { text: "Copy CSS", icon: "code", run: () => win.copyCode("css") },
            { text: "Copy SVG", icon: "code", run: () => win.copyCode("svg") },
            { text: "delete", icon: "trash", run: () => win.run("layer.delete") }
        ]);
    }
    function offerHere(item, x, y, p) {
        if (!doc.open) return;
        const has = art.count > 0 || layer !== null;
        menu.show(item, x, y, [
            { text: "Cut", icon: "scissors", key: "Ctrl+X", enabled: has, run: () => win.copy(true) },
            { text: "copy", icon: "copy", key: "Ctrl+C", enabled: has, run: () => win.copy(false) },
            { text: "Paste", icon: "clipboard-text", key: "Ctrl+V", run: () => win.paste() },
            { text: "Paste in Place", icon: "clipboard", key: "Ctrl+Shift+V", enabled: drawing, run: () => win.vec("edit.pasteInPlace") },
            { text: "Paste Into Selection", icon: "=addlayermask", enabled: picked !== null, run: () => win.run("edit.pasteSpecial.pasteInto") },
            { text: "Copy Merged", icon: "copy", key: "Ctrl+Shift+C", run: () => win.copyMerged() },
            { text: "Paste in Back", icon: "clipboard", enabled: art.count > 0, run: () => win.vec("edit.pasteInBack") },
            { text: "Duplicate", icon: "copy-simple", key: "Ctrl+J", enabled: has, run: () => win.duplicate() },
            null,
            { text: "Bring to Front", icon: "arrow-line-up", enabled: has, run: () => win.arrange("bringToFront") },
            { text: "Bring Forward", icon: "arrow-up", key: "Ctrl+]", enabled: has, run: () => win.arrange("bringForward") },
            { text: "Send Backward", icon: "arrow-down", key: "Ctrl+[", enabled: has, run: () => win.arrange("sendBackward") },
            { text: "Send to Back", icon: "arrow-line-down", enabled: has, run: () => win.arrange("sendToBack") },
            null,
            { text: "Place Embedded…", icon: "image", run: () => win.choosePicture() },
            { text: "Add Note", icon: "note", run: () => win.addNote(p) },
            { text: "delete", icon: "trash", enabled: has, run: () => win.ask("delete") }
        ]);
    }
    function adjust(kind) { const x = (offers.adjustments || []).find(x => x.id.endsWith("." + kind)); if (x) { openPage("adjust"); run(x.id, x.start) } }
    function setOpacity(v) { if (Tools.all[tool].ink && options.opacity !== undefined) office.ask("opt", { key: "opacity", value: v }); else if (art.count) vec("transparency.set", { opacity: v }); else if (layer) run("layer.setProps", { opacity: v / 100 }) }
    function goTo(by) { settleFilter(); for (let i = Math.abs(by); i > 0; i--) office.ask(by < 0 ? "undo" : "redo") }

    // ── the clipboard. What is copied goes to other programs too, as a picture and as a drawing; the
    // mark on it says whether it is still ours, and which document it is from
    onActiveChanged: if (active && doc.open) {
        if (layers.some(l => l.linked)) run("layer.smartObjects.updateChanged", {}, (v) => { const n = (v && v.updated || []).length; if (n) say(n === 1 ? "A linked file changed. The Smart Object was updated." : n + " linked Smart Objects were updated", "done") });
    }
    // (the engine tells a change from what it saw before: it looks as soon as there is a link)
    readonly property string links: layers.filter(l => l.linked).map(l => l.id).join() + (layer && layer.source && layer.source.linked ? layer.source.name : "")
    onLinksChanged: if (links.length) office.ask("run", { id: "layer.smartObjects.updateChanged", params: {} })
    property string copied: ""
    function copy(cut) {
        const from = office;
        ask("copy", { cut: cut === true }, () => from.ask("clip", {}, (v, e) => {
            if (e.length) { copied = ""; return }
            copied = Date.now() + ":" + win.tab;
            native.copyOut(v.png, v.svg || "", copied);
            docs.forEach(d => d.clip = d.engine === from);
        }));
    }
    function paste() {
        if (copied.length && native.mark() === copied && docs[tab].clip) { ask("paste"); return }
        const svg = native.drawing(), png = svg.length ? "" : native.picture() || office.clipboard().image || "";
        if (svg.length) ask("place", { svg: svg }); else if (png.length) ask("place", { data: png }); else ask("paste");
    }

    // ── files
    property bool home: false               // the first page, over an open document
    readonly property bool starting: home || !doc.open
    property var recent: Store.list("studio/recent")
    property var lost: []
    property string opening: ""
    property bool leaving: false
    readonly property var globs: ["pcraft", "psd", "psb", "png", "jpg", "jpeg", "webp", "avif", "heic", "heif", "jxl", "tif", "tiff", "gif", "bmp", "tga", "exr", "hdr", "svg", "svgz", "ai", "eps", "pdf"].concat(raws).map(e => "*." + e)
    readonly property var raws: ["dng", "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "pef", "orf", "rw2", "raf", "3fr", "fff"]
    readonly property string path: doc.path || ""
    function fileName(p) { return p.slice(p.lastIndexOf("/") + 1) }
    function folderOf(p) { return p.slice(0, p.lastIndexOf("/")) }
    function short(p) { return p.indexOf(Os.home) === 0 ? "~" + p.slice(Os.home.length) : p }
    readonly property string here: Store.value("studio/folder", Os.home + "/Pictures")
    function baseName() { return (doc.name || "Untitled").replace(/\.[A-Za-z0-9]{2,6}$/, "").replace(/\//g, "-") }
    function choose(mode, args, then) {
        Os.run(["shade-files", "--choose", mode].concat(args), function (code, out) {
            if (code === -1) { say("The file dialog needs shade-files, which is not installed", "warn"); return }
            let r = {};
            try { r = JSON.parse(out) } catch (e) { return }
            if (r.paths && r.paths.length) { Store.setValue("studio/folder", win.folderOf(r.paths[0])); then(args.indexOf("--multiple") >= 0 ? r.paths : r.paths[0]) }
        }, "", 0);
    }
    function chooseFolder(title, then) { choose("folder", ["--title", title, "--accept", "use", here], then) }
    // before another document takes this one's place
    function leaveDoc(then) {
        if (!doc.open || !doc.dirty) { then(); return }
        card.ask("Save “" + (doc.name || "Untitled") + "” before closing?", "Your changes will be lost if you don't save them.",
                 [{ text: "Don't Save", kind: "danger", run: () => office.ask("forget", {}, () => then()) }, { text: "Save", kind: "primary", run: () => win.save(then) }]);
    }
    function began() { home = false; page = "edit"; lower = "layers"; filter = null; lookForLost(); Qt.callLater(lookForFonts); back(true) }
    function create(arg) { room((undo) => office.ask("new", arg, (v, e) => { if (e.length) { undo(); say(plain(e), "warn") } else began() })) }
    // several photos into one, or a video's pictures into layers: a document of its own
    function merge(id, params, name) { room((undo) => { opening = name; office.ask("merge", { id: id, params: params, name: name }, (v, e) => { opening = ""; if (e.length) { undo(); say(plain(e), "warn"); return } began(); if (v.failed.length) say("Could not be aligned and was skipped: " + v.failed.join(", "), "warn") }) }) }
    function keepTemplate() { office.ask("keepTemplate", { path: shelf + "/" + baseName() + ".pcraft" }, answer(() => say("“" + baseName() + "” was saved to Templates", "done"))) }
    function fromTemplate(p) { room((undo) => office.ask("template", { path: p, name: fileName(p).replace(/\.pcraft$/, "") }, (v, e) => { if (e.length) { undo(); say(plain(e), "warn") } else began() })) }
    readonly property string shelf: Os.dataDir("shade-studio") + "/templates"
    function openPath(p) {
        if (!Os.exists(p)) { say(fileName(p) + " could not be found", "warn"); return }
        const there = docs.findIndex(d => d.engine.state.doc && d.engine.state.doc.open && d.engine.state.doc.path === p);
        if (there >= 0) { goTab(there); home = false; return }
        room((undo) => {
            opening = fileName(p);
            office.ask("open", { path: p }, (v, e) => {
                opening = "";
                if (e.length) { undo(); say(fileName(p) + " could not be opened: " + e, "warn"); return }
                recent = Store.pushRecent("studio/recent", p, 24);
                began();
                snapSoon.take(p);
                if (v && v.warnings && v.warnings.length) say(plain(v.warnings[0]) + (v.warnings.length > 1 ? " (and " + (v.warnings.length - 1) + " more)" : ""), "warn");
            });
        });
    }
    function chooseOpen() { choose("open", ["--title", "Open", "--accept", "open", "--filters", JSON.stringify([{ name: "All Formats", globs: globs }]), here], openPath) }
    function choosePicture(linked) { choose("open", ["--title", "Place Embedded", "--accept", "Place", "--filters", JSON.stringify([{ name: "All Formats", globs: globs }]), here], (p) => win.ask("place", { path: p, linked: linked === true }, () => win.setTool("move"))) }
    function offerPicture(item) { menu.show(item, 0, item.height, [{ text: "Place Embedded…", icon: "image", run: () => win.choosePicture() }, { text: "Place Linked…", icon: "link", run: () => win.choosePicture(true) }]) }
    function dropped(paths) { if (starting) paths.forEach(openPath); else for (const p of paths) ask("place", { path: p }, () => win.setTool("move")) }
    function save(then) {
        settleFilter();
        if (!path.length) { saveCopy(then); return }
        office.ask("save", {}, (v, e) => {
            if (!e.length) { saved(path, then); return }
            if (e === "changed-on-disk")
                card.ask("File Changed on Disk", fileName(path) + " was modified by another application. Saving will overwrite those changes.",
                         [{ text: "Save As", run: () => saveCopy(then) }, { text: "Overwrite", kind: "danger", run: () => office.ask("save", { force: true }, (v, e) => e.length ? say("Could not save: " + e, "warn") : saved(path, then)) }]);
            else say("Could not save: " + e, "warn");
        });
    }
    function saveCopy(then) {
        settleFilter();
        choose("save", ["--title", "Save As", "--accept", "save", "--name", baseName() + ".pcraft", "--filters", JSON.stringify([{ name: "Layered documents", globs: ["*.pcraft", "*.psd"] }]), here], (p) => {
            if (!/\.(pcraft|psd|psb)$/i.test(p)) p += ".pcraft";
            office.ask("save", { path: p }, (v, e) => e.length ? say("Could not save: " + e, "warn") : saved(p, then));
        });
    }
    function saved(p, then) { snapSoon.take(p); recent = Store.pushRecent("studio/recent", p, 24); if (then) then(); else say("saved as " + fileName(p), "done") }
    property var exporting: Object.assign({ format: "png", quality: 90, scale: 100 }, savedExport())
    function savedExport() { try { return JSON.parse(Store.value("studio/export", "{}")) } catch (e) { return {} } }
    onExportingChanged: Store.setValue("studio/export", JSON.stringify(exporting))
    function exportCopy() {
        const o = exporting, end = "." + o.format;
        settleFilter();
        choose("save", ["--title", "Export As", "--accept", "export", "--name", baseName() + end, "--filters", JSON.stringify([{ name: o.format.toUpperCase(), globs: ["*" + end] }]), here], (p) => {
            if (p.toLowerCase().slice(-end.length) !== end) p += end;
            if (o.apart && ["png", "jpg", "tif", "psd"].indexOf(o.format) >= 0) { run("file.export.layersToFiles", { dir: folderOf(p), format: o.format === "tif" ? "tiff" : o.format, prefix: fileName(p).slice(0, -end.length) }, (v) => say((v.files || []).length + " files exported to " + short(folderOf(p)), "done")); return }
            const fixed = ["svg", "psd", "ai", "eps", "dxf"].indexOf(o.format) >= 0;
            office.ask("export", { path: p, quality: Math.round(o.quality), scale: fixed ? 1 : o.scale / 100 }, answer((v) => { const w = (v && v.warnings || []).join("; "); say("exported as " + fileName(p) + (w.length ? ": " + w : ""), w.length ? "warn" : "done") }));
        });
    }
    // ── several files at once: every page or slice, in every size that was asked for
    readonly property string pictures: JSON.stringify([{ name: "All Formats", globs: globs }])
    function wantedSizes() { const o = exporting, l = ["svg", "psd", "ai", "eps", "dxf"].indexOf(o.format) >= 0 ? [100] : o.sizes && o.sizes.length ? o.sizes : [o.scale]; return l.map(z => ({ format: o.format, scale: z / 100, quality: Math.round(o.quality), suffix: l.length > 1 && z !== 100 ? "@" + +(z / 100).toFixed(2) + "x" : "" })) }
    function wrote(v, dir) { const w = v.warnings || [], n = v.files.length; say(n + (n === 1 ? " file" : " files") + " in " + short(dir) + (w.length ? ": " + w[0] : ""), w.length ? "warn" : "done") }
    function exportParts(of) { settleFilter(); chooseFolder("Export To Folder", (dir) => office.ask("exports", { dir: dir, of: of, sizes: wantedSizes() }, answer((v) => wrote(v, dir)))) }
    function exportRows() { settleFilter(); chooseFolder("Export To Folder", (dir) => office.ask("rows", { dir: dir, format: exporting.format, scale: exporting.scale / 100 }, answer((v) => wrote({ files: v.files, warnings: v.warnings || [] }, dir)))) }
    function saveAs(title, name, end, then) { settleFilter(); choose("save", ["--title", title, "--accept", "save", "--name", name + end, here], (p) => then(p.toLowerCase().slice(-end.length) === end ? p : p + end)) }
    function exportMotion(scale) { saveAs("Export Animated GIF", baseName(), ".gif", (p) => office.ask("animate", { path: p, scale: scale }, answer(() => say("exported as " + fileName(p), "done")))) }
    function printTo(params) { saveAs("Export Print PDF", baseName() + " print", ".pdf", (p) => office.ask("run", { id: "file.print", params: Object.assign({ output: p }, params) }, answer(() => say("saved as " + fileName(p), "done")))) }
    function printOut(params) { settleFilter(); const p = Os.cacheDir("shade-print") + "/" + Date.now() + ".pdf", name = baseName(); office.ask("run", { id: "file.print", params: Object.assign({ output: p }, params) }, answer(() => Os.print(p, name, true))) }
    // ── out of several files
    function choosePhotos(title, then) { choose("open", ["--multiple", "--title", title, "--accept", "Open", "--filters", pictures, here], (l) => { if (l.length < 2) say("Select at least two images", "warn"); else then(l) }) }
    function merges(which) {
        const to = (id, more, name) => (l) => win.merge(id, Object.assign({ paths: l }, more), name);
        if (which === "panorama") choosePhotos("Photomerge", to("file.automate.photomerge", {}, "Panorama"));
        else if (which === "hdr") choosePhotos("Merge to HDR: Select Bracketed Exposures", to("file.automate.mergeToHdrPro", {}, "HDR"));
        else choosePhotos("Load Files into Stack", (l) => card.ask("Align Images?", "Auto-Align matches the content of handheld shots of one scene.", [{ text: "Don't Align", run: () => to("file.scripts.loadFilesIntoStack", {}, "Stack")(l) }, { text: "Auto-Align", kind: "primary", run: () => to("file.scripts.loadFilesIntoStack", { align: true }, "Stack")(l) }]));
    }
    function dropRecent(p) { recent = recent.filter(x => x !== p); Store.setValue("studio/recent", recent) }
    function mergeVideo() { choose("open", ["--title", "Video Frames to Layers", "--accept", "Import", "--filters", JSON.stringify([{ name: "Videos", globs: ["*.mp4", "*.mov", "*.mkv", "*.webm", "*.avi", "*.gif"] }]), here], (p) => merge("file.import.videoFramesToLayers", { path: p }, fileName(p))) }
    function goTo_(b) { const z = Math.min((board.width - 80) / Math.max(1, b[2]), (board.height - 120) / Math.max(1, b[3])); board.zoom = board.clampZoom(z); board.lookAt(b[0] + b[2] / 2, b[1] + b[3] / 2) }
    property bool recording: false
    property var missing: []                // fonts the drawings use that aren't here
    function lookForFonts() { missing = []; if (layers.some(l => l.kind === "vector")) office.ask("missing", {}, (v, e) => { if (!e.length) missing = v; if (missing.length) say("Some fonts are missing and were substituted. See the Type panel.") }) }
    function lookForLost() { office.ask("recovered", {}, (v, e) => { if (!e.length) lost = v || [] }) }
    function recover(r) { room((undo) => office.ask("recover", { id: r.id }, (v, e) => { if (e.length) { undo(); say(plain(e), "warn") } else began() })) }

    onClosing: (e) => {
        const more = docs.findIndex(d => d.engine.state.doc && d.engine.state.doc.dirty && !d.left);
        if (more >= 0 && !leaving) { e.accepted = false; if (more !== tab) goTab(more); home = false; leaveDoc(() => { docs[tab].left = true; win.close() }); return }
        if (visibility === Window.Windowed) { Store.setValue("studio/width", width); Store.setValue("studio/height", height) }
        Store.setValue("studio/panel", showPanel);
    }
    Component.onCompleted: {
        Tools.keys = ownKeys;
        office.ask("aids", aids);
        office.ask("offers", {}, (v) => offers = v || {});
        lookForLost();
        if (startPath.length) openPath(startPath);
        back(true);
    }
    Connections { target: office; function onFailed(m, what) { win.say(win.plain(m), "warn") } }

    // ── keys. Out of the panels' fields, back to the picture:
    function back(all) { if (all || !activeFocusItem || !activeFocusItem.keyTarget) { if (typing) board.typing.forceActiveFocus(); else keys.forceActiveFocus() } }
    readonly property bool typing: office.state.typing === true
    onTypingChanged: if (!typing) back(true)
    readonly property bool can: doc.open && !starting
    Item {
        id: keys
        focus: true
        Keys.onPressed: (e) => {
            if (!win.can) { if (win.starting && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && start.item && start.item.view === "new") { start.item.begin(); e.accepted = true } return }
            const far = e.modifiers & Qt.ShiftModifier ? 10 : 1, by = { [Qt.Key_Left]: [-far, 0], [Qt.Key_Right]: [far, 0], [Qt.Key_Up]: [0, -far], [Qt.Key_Down]: [0, far] }[e.key];
            if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return;
            if (e.key === Qt.Key_Space) board.space = true;
            else if (by) { win.settleFilter(); office.ask("nudge", { dx: by[0], dy: by[1] }) }
            // (the digits set the opacity: 5 is 50 %, 0 is 100 %)
            else if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9 && !(e.modifiers & Qt.ShiftModifier)) win.setOpacity((e.key - Qt.Key_0) * 10 || 100);
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (win.tool === "crop") win.keepCrop(); else office.ask("key", { key: "return" }) }
            else return;
            e.accepted = true;
        }
        Keys.onReleased: (e) => { if (e.key === Qt.Key_Space && !e.isAutoRepeat) board.space = false }
        onActiveFocusChanged: if (!activeFocus) board.space = false
    }
    Shortcut {
        sequences: Keymap.back
        onActivated: {
            if (win.home && win.doc.open) win.home = false;
            else if (win.typing) office.ask("key", { key: "escape" });
            else if (board.busy) office.ask("drop");
            else if (win.filter) win.dropFilter();
            else if (win.can && win.inside.length && !win.picked && !win.art.count) win.leaveInside(true);
            else if (win.can && (win.tool === "crop" || Tools.all[win.tool].art)) win.setTool("move");
            else if (win.can && (win.picked || win.art.count > 0)) office.ask("none");
            else if (win.full) win.visibility = Window.Windowed;
            win.back(true);
        }
    }
    readonly property bool letters: can && !typing      // single keys are the tools', not a text's
    Instantiator {
        model: Object.keys(Tools.all).filter(n => Tools.keyOf(n).length)
        delegate: Shortcut { required property var modelData; sequence: Tools.keyOf(modelData); enabled: win.letters; onActivated: win.setTool(modelData) }
    }
    // (Shift and a tool's letter: the next one of its group, as in Photoshop)
    Instantiator {
        model: Tools.groups.filter(g => g.length > 1 && /^[A-Z]$/.test(Tools.keyOf(g[0])) && g[0] !== "move" && g[0] !== "hand")
        delegate: Shortcut { required property var modelData; sequence: "Shift+" + Tools.keyOf(modelData[0]); enabled: win.letters; onActivated: win.setTool(modelData[(modelData.indexOf(Tools.main(win.tool)) + 1) % modelData.length]) }
    }
    Shortcut { sequence: win.key("swap", "X"); enabled: win.can && !win.typing; onActivated: win.swapColors() }
    Shortcut { sequence: win.key("smaller", "["); enabled: win.can && !win.typing; onActivated: win.sizeBrush(1 / 1.15) }
    Shortcut { sequence: win.key("larger", "]"); enabled: win.can && !win.typing; onActivated: win.sizeBrush(1.15) }
    Shortcut { sequence: win.key("find", "Ctrl+K"); enabled: win.can; onActivated: find.show() }
    Shortcut { sequence: win.key("plain", "D"); enabled: win.letters; onActivated: win.plainColors() }
    Shortcut { sequence: win.key("rulers", Keymap.rulers[0]); enabled: win.can; onActivated: win.rulers = !win.rulers }
    Shortcut { sequence: win.key("grid", "Ctrl+'"); enabled: win.can; onActivated: win.mesh = !win.mesh }
    Shortcut { sequence: win.key("guides", "Ctrl+;"); enabled: win.can; onActivated: win.guidesShown = !win.guidesShown }
    Shortcut { sequence: win.key("lockguides", "Ctrl+Alt+;"); enabled: win.can; onActivated: win.guidesLocked = !win.guidesLocked }
    Shortcut { sequence: win.key("view", "F7"); enabled: win.can; onActivated: win.outline = !win.outline }
    Shortcut { sequence: win.key("before", "F8"); enabled: win.can; onActivated: board.before = !board.before }
    Shortcut { sequence: win.key("prefs", "Ctrl+,"); onActivated: prefs.open() }
    Shortcut { sequences: Keymap.nextView; enabled: win.docs.length > 1; onActivated: win.stepTab(1) }
    Shortcut { sequences: Keymap.previousView; enabled: win.docs.length > 1; onActivated: win.stepTab(-1) }
    Shortcut { sequence: "Ctrl+W"; enabled: win.can; onActivated: win.closeTab(win.tab) }
    Shortcut { sequences: Keymap.create; onActivated: win.home = true }
    Shortcut { sequences: Keymap.open; onActivated: win.chooseOpen() }
    Shortcut { sequences: Keymap.save; enabled: win.can; onActivated: win.save() }
    Shortcut { sequences: Keymap.saveCopy; enabled: win.can; onActivated: win.saveCopy() }
    Shortcut { sequences: Keymap.exportAs; enabled: win.can; onActivated: exportCard.open() }
    Shortcut { sequences: Keymap.undo; enabled: win.can; onActivated: win.goTo(-1) }
    Shortcut { sequences: Keymap.redo; enabled: win.can; onActivated: win.goTo(1) }
    Shortcut { sequences: Keymap.cut; enabled: win.can; onActivated: win.copy(true) }
    Shortcut { sequences: Keymap.copy; enabled: win.can; onActivated: win.copy(false) }
    Shortcut { sequences: Keymap.paste; enabled: win.can; onActivated: win.paste() }
    Shortcut { sequence: "Ctrl+Shift+V"; enabled: win.can && win.drawing; onActivated: win.vec("edit.pasteInPlace") }
    Shortcut { sequences: Keymap.selectAll; enabled: win.can; onActivated: win.ask("all", { shapes: win.drawing }) }
    Shortcut { sequence: "Ctrl+Shift+A"; enabled: win.can; onActivated: win.ask("none") }
    Shortcut { sequence: "Ctrl+Shift+I"; enabled: win.can && win.picked !== null; onActivated: win.run("select.inverse") }
    Shortcut { sequences: [...Keymap.remove, "Backspace"]; enabled: win.can && !win.typing; onActivated: win.ask("delete") }
    // (Deselect in Photoshop, Transform Again in Illustrator; Duplicate, as everywhere, when neither fits)
    Shortcut { sequences: Keymap.again; enabled: win.can; onActivated: if (win.picked) win.ask("none"); else win.duplicate() }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: win.can; onActivated: if (win.drawing && win.art.count) win.vec("object.transformAgain"); else win.run("select.reselect") }
    Shortcut { sequence: "Ctrl+T"; enabled: win.can; onActivated: if (win.art.text) win.openPage("type"); else win.setTool("move") }
    Shortcut { sequences: Keymap.find; enabled: win.can; onActivated: find.show() }
    Shortcut { sequences: Keymap.levels; enabled: win.can; onActivated: win.adjust("levels") }
    Shortcut { sequence: "Ctrl+M"; enabled: win.can; onActivated: win.adjust("curves") }
    Shortcut { sequence: "Ctrl+U"; enabled: win.can && !win.typing; onActivated: win.adjust("hueSaturation") }
    Shortcut { sequence: "Ctrl+Alt+I"; enabled: win.can; onActivated: win.openPage("canvas") }
    Shortcut { sequence: "Ctrl+Alt+R"; enabled: win.can && win.picked !== null; onActivated: win.refine() }
    Shortcut { sequence: "Ctrl+Alt+G"; enabled: win.can && win.layer !== null; onActivated: win.run("layer.setProps", { layer: win.layer.id, clipped: !win.layer.clipped }) }
    Shortcut { sequence: "Ctrl+Shift+E"; enabled: win.can; onActivated: win.run("layer.mergeVisible") }
    Shortcut { sequence: "Alt+Backspace"; enabled: win.letters && !win.drawing; onActivated: win.run("edit.fill", { contents: "color", color: win.colors.front }) }
    Shortcut { sequence: "Ctrl+Backspace"; enabled: win.letters && !win.drawing; onActivated: win.run("edit.fill", { contents: "color", color: win.colors.back }) }
    Shortcut { sequences: Keymap.view(7); enabled: win.can && win.art.count > 1; onActivated: win.vec("object.clippingMask.make") }
    Shortcut { sequences: Keymap.view(8); enabled: win.can && win.art.count > 1; onActivated: win.vec("object.compoundPath.make") }
    Shortcut { sequence: "Ctrl+J"; enabled: win.can; onActivated: if (win.art.count) win.duplicate(); else win.run("layer.new.layerViaCopy") }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.can; onActivated: win.run("layer.new.layer") }
    Shortcut { sequence: "Ctrl+G"; enabled: win.can; onActivated: win.group() }
    Shortcut { sequence: "Ctrl+Shift+G"; enabled: win.can; onActivated: win.ungroup() }
    Shortcut { sequences: [...Keymap.raise, "Ctrl+Up"]; enabled: win.can; onActivated: win.arrange("bringForward") }
    Shortcut { sequences: [...Keymap.lower, "Ctrl+Down"]; enabled: win.can; onActivated: win.arrange("sendBackward") }
    Shortcut { sequences: Keymap.toFront; enabled: win.can; onActivated: win.arrange("bringToFront") }
    Shortcut { sequences: Keymap.toBack; enabled: win.can; onActivated: win.arrange("sendToBack") }
    Shortcut { sequences: Keymap.zoomIn; enabled: win.can; onActivated: board.zoomTo(board.zoom * 1.25) }
    Shortcut { sequences: Keymap.zoomOut; enabled: win.can; onActivated: board.zoomTo(board.zoom / 1.25) }
    Shortcut { sequences: Keymap.zoomFit; enabled: win.can; onActivated: board.fit(true) }
    Shortcut { sequences: Keymap.zoomPage; enabled: win.can; onActivated: board.fit() }
    Shortcut { sequence: "Shift+Q"; enabled: win.letters; onActivated: win.quickMask() }
    Shortcut { sequence: "Ctrl+Shift+C"; enabled: win.can; onActivated: win.copyMerged() }
    Shortcut { sequence: "Ctrl+Shift+J"; enabled: win.can && win.picked !== null; onActivated: win.run("layer.new.layerViaCut") }
    Shortcut { sequence: "Ctrl+Alt+Shift+E"; enabled: win.can; onActivated: win.run("layer.stampVisible") }
    Shortcut { sequence: "Ctrl+Alt+F"; enabled: win.can; onActivated: win.run("filter.lastFilter") }
    Shortcut { sequence: "Ctrl+Shift+F"; enabled: win.can && !win.drawing; onActivated: win.fade() }
    Shortcut { sequence: "Ctrl+Shift+O"; enabled: win.can && !!win.art.text; onActivated: win.vec("type.createOutlines") }
    Shortcut { sequences: Keymap.view(2); enabled: win.can && win.art.count > 0; onActivated: win.vec("object.lock") }
    Shortcut { sequence: "Ctrl+Alt+2"; enabled: win.can && win.drawing; onActivated: win.vec("object.unlockAll") }
    Shortcut { sequences: Keymap.view(3); enabled: win.can && win.art.count > 0; onActivated: win.vec("object.hide") }
    Shortcut { sequence: "Ctrl+Alt+3"; enabled: win.can && win.drawing; onActivated: win.vec("object.showAll") }
    Shortcut { sequence: "Ctrl+Alt+7"; enabled: win.can && win.art.count > 0; onActivated: win.vec("object.clippingMask.release") }
    Shortcut { sequence: "Ctrl+Alt+8"; enabled: win.can && win.art.count > 0; onActivated: win.vec("object.compoundPath.release") }
    Shortcut { sequences: Keymap.view(1); enabled: win.can; onActivated: board.zoomTo(1) }
    Shortcut { sequences: Keymap.details; onActivated: win.togglePanels() }
    Shortcut { sequences: Keymap.fullScreen; enabled: !win.typing; onActivated: win.visibility = win.full ? Window.Windowed : Window.FullScreen }
    AppKeys { anchors.fill: parent }

    // ── the window: title bar, options bar, then tools, canvas, panels and the dock
    Item {
        id: root
        anchors.fill: parent
        anchors.rightMargin: win.full ? 0 : Theme.s2
        anchors.bottomMargin: win.full ? 0 : Theme.padY

        Item {
            id: bar
            visible: !win.full
            anchors.top: parent.top; anchors.topMargin: Theme.s2
            anchors.left: parent.left; anchors.leftMargin: Theme.px(7)
            anchors.right: parent.right; anchors.rightMargin: Theme.s2
            height: visible ? Theme.controlSm + Theme.px(4) : 0
            Row {
                id: lead
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(8)
                IconButton { visible: win.doc.open; compact: true; icon: win.home ? "arrow-left" : "house"; tip: win.home ? "Back to Document (Esc)" : "Home (Ctrl+N)"; onClicked: win.home = !win.home }
                // the open documents, and another one
                Tabs { visible: win.can; anchors.verticalCenter: parent.verticalCenter; app: win; most: Math.max(Theme.px(120), bar.width - acts.width - Theme.px(100)) }
                IconButton { visible: win.can; compact: true; icon: "plus"; tip: "New Document (Ctrl+N)"; onClicked: win.home = true }
                Txt { visible: win.starting; anchors.verticalCenter: parent.verticalCenter; text: "Studio"; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
            }
            Row {
                id: acts
                visible: win.can
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                // Quick Access
                Repeater {
                    model: Math.min(win.pinned.length, Math.max(0, Math.floor((bar.width - Theme.px(700)) / Theme.px(45))))
                    delegate: IconButton {
                        id: kept
                        required property int index
                        readonly property var p: win.pinned[index] || ({ id: "", text: "", icon: "" })
                        compact: true
                        icon: p.icon; tip: p.text; checked: win.pinOn(p)
                        enabled: win.cannot[p.id] === undefined
                        onClicked: win.usePinned(p)
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.offerPin(kept, kept.index) }
                    }
                }
                IconButton { compact: true; visible: bar.width > Theme.px(700); icon: "push-pin"; tip: "Customize Quick Access"; onClicked: find.show() }
                Rectangle { visible: bar.width > Theme.px(700); anchors.verticalCenter: parent.verticalCenter; width: 1; height: Theme.px(18); color: Theme.line }
                IconButton { compact: true; icon: "magnifying-glass"; tip: "Search (Ctrl+K)"; onClicked: find.show() }
                IconButton { compact: true; icon: "arrow-u-up-left"; enabled: !!win.history.undo; tip: win.history.undo ? "Undo " + win.history.undo + " (Ctrl+Z)" : "Undo (Ctrl+Z)"; onClicked: win.goTo(-1) }
                IconButton { compact: true; icon: "arrow-u-up-right"; enabled: !!win.history.redo; tip: win.history.redo ? "Redo " + win.history.redo + " (Ctrl+Shift+Z)" : "Redo (Ctrl+Shift+Z)"; onClicked: win.goTo(1) }
                Item { width: Theme.s1; height: 1 }
                IconButton { id: put; compact: true; icon: "image"; tip: "Place Image"; onClicked: win.offerPicture(put) }
                IconButton { compact: true; icon: "floppy-disk"; enabled: win.doc.dirty === true; tip: "Save (Ctrl+S)"; onClicked: win.save() }
                IconButton { compact: true; icon: "sidebar-simple"; rotation: 180; checked: win.panelShown; tip: "Panels (Ctrl+I)"; onClicked: win.togglePanels() }
                IconButton { compact: true; icon: "gear-six"; tip: "Preferences (Ctrl+,)"; onClicked: prefs.open() }
                Item { width: Theme.s1; height: 1 }
                Button {
                    id: exportBtn
                    compact: true; kind: "primary"; icon: "export"; text: "Export"
                    tip: exportCard.visible ? "" : "Export As (Ctrl+E)"
                    onClicked: exportCard.open()
                    ExportCard { id: exportCard; app: win; y: exportBtn.height + Theme.px(6); x: exportBtn.width - width; onClosed: win.back(true) }
                }
            }
        }
        OptionsBar {
            id: opts
            visible: win.can && !win.full
            anchors.top: bar.bottom; anchors.topMargin: Theme.px(4)
            anchors.left: parent.left; anchors.right: parent.right; anchors.rightMargin: -Theme.s2
            app: win
        }
        readonly property Item over: opts.visible ? opts : bar

        ToolRail {
            id: rail
            visible: win.can && !win.full
            anchors.top: root.over.bottom; anchors.topMargin: Theme.px(6)
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            app: win
        }

        Rectangle {
            id: stage
            anchors.top: root.over.bottom; anchors.topMargin: win.full ? 0 : Theme.s2
            anchors.left: rail.visible ? rail.right : parent.left; anchors.leftMargin: win.full || win.starting ? 0 : rail.visible ? Theme.px(2) : Theme.s2
            anchors.bottom: parent.bottom
            anchors.right: side.active ? side.left : pages.visible ? pages.left : parent.right
            anchors.rightMargin: win.full || win.starting ? 0 : Theme.s2
            radius: win.full ? 0 : Theme.rounding
            color: win.full ? "black" : win.starting && !win.opening.length ? "transparent" : Qt.rgba(0, 0, 0, 0.2)
            border.width: win.full || win.starting && !win.opening.length ? 0 : 1
            border.color: Theme.hair
            clip: true
            Board { id: board; anchors.top: parent.top; anchors.topMargin: win.full ? 0 : 1; anchors.bottom: foot.visible ? foot.top : parent.bottom; anchors.left: parent.left; anchors.right: beside.active ? beside.left : parent.right; anchors.leftMargin: win.full ? 0 : 1; anchors.rightMargin: win.full || beside.active ? 0 : 1; visible: !win.starting; app: win }
            Loader {
                id: beside
                active: win.second && win.can && stage.width > Theme.px(420)
                anchors.top: board.top; anchors.bottom: board.bottom; anchors.right: parent.right; anchors.rightMargin: 1
                width: active ? Math.round(stage.width * 0.4) : 0
                sourceComponent: Item { Rectangle { width: 1; height: parent.height; color: Theme.line; z: 1 } Second { anchors.fill: parent; app: win } }
            }
            StatusBar { id: foot; visible: win.can && !win.full; anchors.bottom: parent.bottom; x: 1; width: parent.width - 2; app: win; board: board }
            Loader { id: start; anchors.fill: parent; active: win.starting && !win.opening.length; sourceComponent: Start { app: win } }
            DropArea { anchors.fill: parent; enabled: win.starting; keys: ["text/uri-list"]; onDropped: (d) => { for (const u of d.urls) win.openPath(decodeURIComponent(u.toString().replace(/^file:\/\//, ""))) } }
            Timer { id: late; property bool done: false; interval: 250; running: win.opening.length > 0; onRunningChanged: if (running) done = false; onTriggered: done = true }
            Txt { visible: win.opening.length > 0 && late.done; anchors.centerIn: parent; text: "Opening " + win.opening + "…"; textFormat: Text.PlainText; font.weight: Theme.wStrong }
        }

        Loader {
            id: side
            active: win.can && win.panelShown && !win.changing
            visible: active
            anchors.top: root.over.bottom; anchors.topMargin: Theme.px(4)
            anchors.bottom: parent.bottom
            anchors.right: pages.left; anchors.rightMargin: Theme.px(2)
            width: Theme.px(312)
            sourceComponent: Side { app: win }
        }
        PanelRail {
            id: pages
            visible: win.can && !win.full
            anchors.top: root.over.bottom; anchors.topMargin: Theme.px(4)
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            app: win
        }
    }
    // a small picture of each document for the start screen, made once it is open or saved
    function thumbOf(p) { return Os.cacheDir("shade-studio") + "/" + Qt.md5(p) + ".png" }
    Timer { id: snapSoon; property string of: ""; interval: 700; function take(p) { of = p; restart() } onTriggered: { snap.active = false; snap.active = win.doc.open === true } }
    Loader {
        id: snap
        active: false
        // (as large as the artwork in it: no edge around it)
        readonly property real k: Math.min(1, 640 / Math.max(1, board.all[2]), 440 / Math.max(1, board.all[3]))
        x: -width - 10; width: Math.max(1, Math.floor(board.all[2] * k)); height: Math.max(1, Math.floor(board.all[3] * k))
        sourceComponent: Easel {
            readonly property string to: win.thumbOf(snapSoon.of)
            readonly property var r: board.all
            readonly property real k: snap.k
            what: "whole"
            office: win.engine
            zoom: k
            origin: Qt.point(r[0] + r[2] / 2 - width / 2 / k, r[1] + r[3] / 2 - height / 2 / k)
            corner: board.corner
            onReadyChanged: if (ready) { keep(to); snapSoon.stop(); Qt.callLater(() => snap.active = false) }
        }
    }
    Timer { id: slow; property bool done: false; interval: 400; onTriggered: done = true }
    Toast { id: toast; x: stage.x + (stage.width - width) / 2; y: win.height - height - Theme.px(74) }
    ColorCard { id: colorCard; onClosed: win.back(true) }
    Find { id: find; app: win; parent: win.contentItem; onClosed: win.back(true) }
    AskCard { id: card }
    PrefsCard { id: prefs; app: win; onClosed: win.back(true) }
    MenuCard { id: menu; onGone: win.back() }
}
