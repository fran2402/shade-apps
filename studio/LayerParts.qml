import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// What belongs to the chosen layer besides what is on it: what fills it, its mask, its live filters,
// where it lies.
Column {
    id: s
    required property var app
    readonly property var l: app.layer || ({ paint: null, mask: false, filters: [], locks: {} })
    readonly property var paint: l.paint || null
    readonly property var own: l.filterLayer || null
    readonly property var live: { const f = l.filters; return Array.isArray(f) ? f : f && f.length ? Array.from(f) : [] }
    function offerOf(id) { return (app.offers.filters || []).find(f => f.id === id) || null }
    spacing: Theme.s3

    HeldParts { width: parent.width; app: s.app }
    Part {
        nested: true
        visible: s.paint !== null
        icon: "=addnewfill"
        text: "Fill Layer"
        context: s.paint ? s.paint.kind === "solid" ? "Solid Color" : s.paint.kind : ""
        ColorLine { visible: !!s.paint && s.paint.kind === "solid"; app: s.app; name: "color"; current: s.paint && s.paint.color ? s.paint.color : ""; onPicked: (v, last) => s.app.live("layer.fill.solidColor.set", { color: v }, last) }
        Ramp { visible: !!s.paint && s.paint.kind === "gradient"; app: s.app; stops: visible ? s.paint.stops : []; onChanged: (st, last) => s.app.live("gradient.fill.set", { stops: st.map(x => [x[0], x[1]]) }, last) }
        Offer {
            readonly property string kind: s.paint ? s.paint.kind : ""
            visible: set.length > 0
            app: s.app
            set: kind === "gradient" ? [{ key: "style", name: "shape", kind: "list", options: ["linear", "radial", "angle", "reflected", "diamond"].map(v => ({ value: v, text: v })) },
                                        { key: "angle", name: "angle", from: -180, to: 180, unit: "°" }, { key: "scale", name: "scale", from: 10, to: 300, unit: "%" }, { key: "reverse", name: "Reverse", kind: "switch" }]
               : kind === "pattern" ? [{ key: "pattern", name: "pattern", kind: "pattern" }, { key: "scale", name: "scale", from: 10, to: 1000, unit: "%" }, { key: "angle", name: "angle", from: -180, to: 180, unit: "°" }] : []
            values: { const p = s.paint; return !p ? {} : p.kind === "gradient" ? p : p }
            onChanged: (k, v, last) => {
                if (kind === "pattern") { s.app.live("layer.fill.pattern.set", { [k]: v }, last); return }
                s.app.live("gradient.fill.set", { [k]: v }, last);
            }
        }
    }
    Part {
        nested: true
        readonly property var offer: s.own ? s.offerOf(s.own.command) : null
        id: filterLayer
        visible: s.own !== null
        icon: "=panelfilters"
        text: offer ? offer.text : "filter"
        Offer { visible: set.length > 0; app: s.app; set: filterLayer.offer ? filterLayer.offer.set : []; values: s.own ? s.own.params : ({}); onChanged: (k, v, last) => s.app.live("layer.setFilterLayer", { params: Object.assign({}, s.own.params, { [k]: v }) }, last) }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Applies non-destructively to all layers below."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        nested: true
        visible: s.live.length > 0
        icon: "=panelfilters"
        text: "Smart Filters"
        Repeater {
            model: s.live.length
            delegate: Column {
                id: lf
                required property int index
                readonly property var f: s.live[index] || ({})
                readonly property string cmd: String(f.command || f.id || f.filter || "")
                readonly property var offer: s.offerOf(cmd)
                property bool open: false
                width: parent.width
                spacing: Theme.px(5)
                ListRow {
                    text: Theme.cap(lf.offer ? lf.offer.text : lf.f.name || lf.cmd.slice(lf.cmd.lastIndexOf(".") + 1))
                    icon: lf.open ? "caret-down" : "caret-right"
                    onClicked: lf.open = !lf.open
                    tools: Row {
                        SmallButton { icon: lf.f.visible === false ? "eye-slash" : "eye"; tip: lf.f.visible === false ? "Show" : "Hide"; onClicked: s.app.run("layer.smartFilter.setVisible", { index: lf.index }) }
                        SmallButton { icon: "trash"; tip: "Delete"; onClicked: s.app.run("layer.smartFilter.delete", { index: lf.index }) }
                    }
                }
                Offer { visible: lf.open && set.length > 0; app: s.app; set: lf.offer && lf.open ? lf.offer.set : []; values: lf.f.params || ({}); onChanged: (k, v, last) => s.app.live("layer.smartFilter.setParams", { index: lf.index, params: { [k]: v } }, last) }
            }
        }
    }
    Part {
        nested: true
        visible: s.l.mask === true
        icon: "=addlayermask"
        text: "Masks"
        tools: SmallButton { icon: s.l.maskOn ? "eye" : "eye-slash"; tip: s.l.maskOn ? "Disable Layer Mask" : "Enable Layer Mask"; onClicked: s.app.run("layer.layerMask.enabled") }
        Offer {
            app: s.app
            set: [{ key: "density", name: "Density", from: 0, to: 100, rest: 100, unit: "%" }, { key: "feather", name: "Feather", from: 0, to: 250, rest: 0, unit: " px" }]
            values: ({ density: s.l.maskDensity, feather: s.l.maskFeather })
            onChanged: (k, v, last) => s.app.live("layer.layerMask.edit", { [k]: v }, last)
        }
        Acts {
            of: [{ text: "invert", run: () => s.app.run("image.adjustments.invert", { target: "mask" }) }, { text: "Load Selection", tip: "Loads the mask as a selection", run: () => s.app.run("select.loadSelection", { channel: "mask" }) }, { text: "apply", tip: "Permanently deletes hidden pixels", run: () => s.app.run("layer.layerMask.apply") }]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        nested: true
        visible: s.app.layer !== null && s.app.kind !== "adjustment" && s.app.kind !== "filter"
        icon: "=panelalign"
        text: "Align & Transform"
        Choices {
            flat: true
            columns: 6
            model: [["horizontal", "left", "align-left", "Align Left Edges"], ["horizontal", "center", "align-center-horizontal", "Align Horizontal Centers"], ["horizontal", "right", "align-right", "Align Right Edges"], ["vertical", "top", "align-top", "Align Top Edges"], ["vertical", "center", "align-center-vertical", "Align Vertical Centers"], ["vertical", "bottom", "align-bottom", "Align Bottom Edges"]].map(m => ({ axis: m[0], way: m[1], icon: m[2], tip: m[3] }))
            onPicked: (i, m) => s.app.align(m.axis, m.way)
        }
        Acts {
            visible: s.app.kind === "pixels" || s.app.kind === "smart"
            of: [{ text: "Free Transform", id: "edit.transform", set: [{ key: "scaleX", name: "W", from: 1, to: 400, rest: 100, unit: "%" }, { key: "scaleY", name: "H", from: 1, to: 400, rest: 100, unit: "%" }, { key: "rotate", name: "Rotate", from: -180, to: 180, rest: 0, step: 0.1, unit: "°" }] },
                    { text: "Warp Presets", id: "edit.transform.warp", set: [{ key: "style", name: "shape", kind: "list", rest: "arc", options: ["arc", "arcLower", "arcUpper", "arch", "bulge", "shellLower", "shellUpper", "flag", "wave", "fish", "rise", "fisheye", "inflate", "squeeze", "twist"].map(v => ({ value: v, text: v.replace(/[A-Z]/g, c => " " + c.toLowerCase()) })) }, { key: "bend", name: "Bend", from: -100, to: 100, rest: 50, unit: "%" }] },
                    { text: "Content-Aware Scale", tip: "Protects important image content", id: "edit.contentAwareScale", set: [{ key: "scaleX", name: "W", from: 20, to: 200, rest: 100, unit: "%" }, { key: "scaleY", name: "H", from: 20, to: 200, rest: 100, unit: "%" }] },
                    { text: "Auto-Align Layers", tip: "Aligns overlapping content of the selected layers", id: "edit.autoAlignLayers", set: [] }]
            onPicked: (i, m) => { if (m.set.length) s.app.tryOut(m, s.app.rests(m.set)); else s.app.run(m.id) }
        }
    }
}
