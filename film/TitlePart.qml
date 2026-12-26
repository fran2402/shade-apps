import QtQuick
import Shade
import ShadeOffice

// What is written and drawn in a title: its layers, and how the chosen one looks. A design shows
// only what it wants to be told, until its layers are asked for.
Column {
    id: t
    required property var app
    property var layers: []
    property int chosen: -1                // which of them: the engine counts them by themselves, but its settings by effect (`i`)
    property bool apart: false              // lined up with each other, not with the picture
    readonly property var many: app.sel.layers.length ? Array.from(app.sel.layers) : [chosen]
    property var design: null               // the fields of a design
    property bool inside: false
    readonly property var e: layers[chosen] || null
    readonly property var v: { const o = {}; if (e) for (const p of e.params) o[p.id] = p.value; return o }
    readonly property bool written: e !== null && v.text !== undefined
    function put(id, value, last) { app.setParam(e.i, id, value, last !== false) }
    function read() { const id = app.clip.id; app.look("graphics.template.controls", { clip: id }, (r) => { t.design = r && r.controls && r.controls.length ? r.controls : null }) }
    readonly property string which: app.hasClip ? app.clip.id + "/" + app.doc.undo + "/" + app.doc.epoch : ""
    readonly property var it: app.clip
    onItChanged: if (app.hasClip) read()
    Component.onCompleted: read()
    width: parent ? parent.width : 0
    spacing: Theme.s2
    Part {
        visible: t.design !== null
        icon: "text-t"; text: "template controls"
        Repeater {
            model: t.design ? t.design.length : 0
            delegate: Loader {
                id: ctl
                required property int index
                readonly property var c: t.design && t.design[index] || ({ id: "", name: "", kind: "", value: null })
                function tell(v, last) { t.app.live("graphics.template.set", { clip: t.app.clip.id, control: c.id, value: v }, last !== false) }
                width: parent.width
                sourceComponent: ({ text: words, color: color, checkbox: onOff, font: font, slider: number, number: number })[c.kind] || words
                Component { id: words; Column { spacing: Theme.px(3); Label { name: ctl.c.name } Writing { width: parent.width; text: String(ctl.c.value || ""); onDone: (s) => ctl.tell(s) } } }
                Component { id: color; ColorLine { app: t.app; name: ctl.c.name; current: String(ctl.c.value || "").slice(0, 7); onPicked: (v, last) => ctl.tell(v, last) } }
                Component { id: onOff; SwitchLine { name: ctl.c.name; on: ctl.c.value === true; onToggled: (v) => ctl.tell(v) } }
                Component { id: font; Column { spacing: Theme.px(3); Label { name: ctl.c.name } FontField { app: t.app; current: ctl.c.value ? ctl.c.value.family || "" : ""; rows: 3; onUse: (f) => ctl.tell({ family: f }) } } }
                Component { id: number; SlideLine { name: ctl.c.name; from: ctl.c.min !== null ? ctl.c.min : 0; to: ctl.c.max !== null ? ctl.c.max : 100; value: Number(ctl.c.value) || 0; onMoved: (v) => ctl.tell(v, false); onDone: (v) => ctl.tell(v) } }
            }
        }
        ListRow { icon: "stack"; text: t.inside ? "Template controls" : "All layers"; onClicked: t.inside = !t.inside }
    }
    Part {
        visible: t.design === null || t.inside
        icon: "stack"; text: "layers"
        tools: SmallButton { id: add; icon: "plus"; tip: "add layer"; onClicked: { const o = { clip: t.app.clip.id }; t.app.menuAt(add, 0, height, [{ text: "text", icon: "text-t", run: () => t.app.run("graphics.newText", o) }, { text: "rectangle", icon: "rectangle", run: () => t.app.run("graphics.newRectangle", o) }, { text: "ellipse", icon: "circle", run: () => t.app.run("graphics.newEllipse", o) }, { text: "polygon", icon: "polygon", run: () => t.app.run("graphics.newPolygon", o) }, { text: "vertical text", icon: "=verticaltype", run: () => t.app.run("graphics.newVerticalText", o) }]) } }
        Repeater {
            model: t.layers.length
            delegate: ListRow {
                id: lr
                required property int index
                readonly property int n: t.layers.length - 1 - index
                readonly property var l: t.layers[n] || ({ i: -1, title: "", params: [] })
                icon: l.id === "graphic_text" ? "text-t" : "=basicshape"
                text: l.title || l.name || ""
                on: t.many.indexOf(n) >= 0
                opacity: l.on ? 1 : 0.5
                tip: "Ctrl-click to select several"
                onClicked: (m) => { const l = m && m.modifiers & Qt.ControlModifier ? (t.many.indexOf(n) >= 0 ? t.many.filter(x => x !== n) : t.many.concat([n])) : [n]; t.app.run("graphics.selectLayer", { clip: t.app.clip.id, layers: l.length ? l : [n] }) }
                tools: Row {
                    SmallButton { icon: "arrow-up"; tip: "forward"; enabled: lr.index > 0; onClicked: t.app.run("graphics.arrangeLayer", { clip: t.app.clip.id, layer: lr.n, to: "forward" }) }
                    SmallButton { icon: lr.l.on ? "eye" : "eye-slash"; tip: lr.l.on ? "hide" : "show"; onClicked: t.app.run("effects.toggleEnabled", { clip: t.app.clip.id, index: lr.l.i }) }
                    SmallButton { id: lm; icon: "dots-three"; tip: "more"; onClicked: { const a = t.app, o = { clip: a.clip.id, layer: lr.n }, to = (w) => () => a.run("graphics.arrangeLayer", Object.assign({ to: w }, o)); a.menuAt(lm, 0, height, [{ text: "bring to front", icon: "arrow-line-up", run: to("front") }, { text: "send to back", icon: "arrow-line-down", run: to("back") }, null, { text: "reset", icon: "arrow-counter-clockwise", run: () => a.run("graphics.resetAllParameters", { clip: o.clip, layers: [lr.n] }) }]) } }
                    SmallButton { icon: "trash"; tip: "delete"; onClicked: t.app.run("graphics.deleteLayer", { clip: t.app.clip.id, layer: lr.n }) }
                }
            }
        }
    }
    Part {
        visible: t.e !== null && (t.design === null || t.inside)
        icon: t.written ? "text-aa" : "=basicshape"; text: t.written ? "text" : "shape"
        Writing { visible: t.written; width: parent.width; text: t.v.text || ""; onDone: (s) => t.app.run("graphics.setText", { clip: t.app.clip.id, layer: t.chosen, text: s }) }
        Loader { active: t.written; visible: active; width: parent.width; sourceComponent: FontField { app: t.app; current: t.v.font || ""; rows: 4; onUse: (f) => t.app.run("graphics.set", { clip: t.app.clip.id, layer: t.chosen, props: { font: f } }) } }
        SlideLine { visible: t.written; name: "size"; from: 6; to: 400; resetTo: 100; value: t.v.size || 100; onMoved: (n) => t.put("size", n, false); onDone: (n) => t.put("size", n) }
        Choices { visible: t.written; columns: 4; model: ["align-left", "align-center", "align-right", "align-justify"].map((n, i) => ({ icon: "text-" + n, tip: ["left", "center", "right", "justify"][i], on: t.v.align === i })); onPicked: (i) => t.put("align", i) }
        ColorLine { app: t.app; name: "color"; current: t.app.hexOf(t.v.fill_color); onPicked: (c, last) => t.put("fill_color", c, last) }
        Seg { visible: t.many.length > 1; width: parent.width; fill: true; implicitHeight: Theme.controlSm; model: [{ text: "align to frame" }, { text: "align to selection" }]; currentIndex: 0; onActivated: (i) => t.apart = i === 1 }
        Choices {
            columns: 6; flat: true
            model: [["left", "align-left", "left"], ["hcenter", "align-center-horizontal", "center"], ["right", "align-right", "right"], ["top", "align-top", "top"], ["vcenter", "align-center-vertical", "middle"], ["bottom", "align-bottom", "bottom"]].map(x => ({ icon: x[1], id: x[0], tip: x[2] }))
            onPicked: (i, m) => t.app.run("graphics.align", { clip: t.app.clip.id, layers: t.many, align: m.id, to: t.apart && t.many.length > 1 ? "selection" : "frame" })
        }
        Row { visible: t.many.length > 2; spacing: Theme.px(6)
            Button { compact: true; icon: "=horizontaldistributespace"; text: "distribute horizontally"; onClicked: t.app.run("graphics.distribute", { clip: t.app.clip.id, layers: t.many, axis: "horizontal", space: true }) }
            Button { compact: true; icon: "=verticaldistributespace"; text: "distribute vertically"; onClicked: t.app.run("graphics.distribute", { clip: t.app.clip.id, layers: t.many, axis: "vertical", space: true }) } }
        SwitchLine { visible: t.written; name: "paragraph text"; on: (t.v.box_width || 0) > 0; onToggled: (v) => t.app.run("graphics.setTextType", { clip: t.app.clip.id, layer: t.chosen, type: v ? "paragraph" : "point" }) }
        Item { visible: t.layers.length > 1; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Pin to"; font.pixelSize: Theme.fsSmall }
            Drop { anchors.right: parent.right; width: Theme.px(180); implicitHeight: Theme.px(26); placeholder: "Select"; options: [{ text: "Nothing", value: "none" }, { text: "Video frame", value: "frame" }].concat(t.layers.map((l, i) => ({ text: l.title || l.name, value: i })).filter(o => o.value !== t.chosen)); onPicked: (i, v) => t.app.run("graphics.pin", { clip: t.app.clip.id, layer: t.chosen, to: v }, () => t.app.say("layer pinned", "done")) } }
    }
    Part { visible: t.written && (t.design === null || t.inside); icon: "=characterstyles"; text: "character styles"; fold: true; key: "film/letters"; Loader { active: t.written; width: parent.width; sourceComponent: Letters { app: t.app; which: t.chosen; words: t.v.text || "" } } }
    Loader { active: t.e !== null && (t.design === null || t.inside); visible: active; width: parent.width; sourceComponent: EffectCard { app: t.app; e: t.e || ({ i: 0, id: "", name: "", params: [], masks: [], on: true }); title: "Text style"; hide: ["name", "text", "font", "size", "align", "fill_color"] } }
    Part {
        icon: "film-slate"; text: "responsive timing"; fold: true; key: "film/roll"
        Repeater { model: [["introFrames", "protected intro"], ["outroFrames", "protected outro"]]; delegate: SlideLine { required property var modelData; readonly property var r: t.app.clip.graphic || ({}); name: modelData[1]; nameW: Theme.px(150); from: 0; to: Math.max(1, Math.floor(t.app.clip.d / t.app.fd / 2)); step: 1; resetTo: 0; value: ((modelData[0] === "introFrames" ? r.intro : r.outro) || 0) / t.app.fd; format: (v) => t.app.long(v * t.app.fd); onDone: (v) => t.app.run("graphics.setResponsiveTime", { clip: t.app.clip.id, [modelData[0]]: Math.round(v) }) } }
        ListRow { icon: "timer"; text: "Set to default duration"; onClicked: t.app.run("graphics.resetDuration", { clip: t.app.clip.id }) }
        ListRow { icon: "link"; text: "Convert to linked title"; tip: "edits apply everywhere it's used"; onClicked: t.app.run("graphics.upgradeToSourceGraphic", { clip: t.app.clip.id }, () => t.app.say("added to media", "done")) }
        Choices { columns: 4; model: [["off", "square", "no motion"], ["roll", "arrow-up", "roll"], ["crawlLeft", "arrow-left", "crawl left"], ["crawlRight", "arrow-right", "crawl right"]].map(x => ({ icon: x[1], tip: x[2], id: x[0], on: String(t.app.clip.graphic && t.app.clip.graphic.roll && t.app.clip.graphic.roll.mode || "off").toLowerCase() === x[0].toLowerCase() })); onPicked: (i, m) => t.app.run("graphics.setRoll", { clip: t.app.clip.id, mode: m.id, startOffScreen: true, endOffScreen: true }) }
    }
}
