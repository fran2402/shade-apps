import QtQuick
import Shade
import ShadeOffice

// The picture or shape that is chosen: how large, how the text goes around it, what it says to who can't see it.
PanelPage {
    id: page
    required property var app
    readonly property var o: app.object
    function go(id, p) { app.run(id, p || {}) }
    readonly property var engine: office
    readonly property var it: (o && o.it) || ({})
    readonly property var done: it.done || ({})      // to a picture's light, color and look
    readonly property bool shaped: it.kind === "shape"
    readonly property var chart: it.chart || null
    readonly property var diagram: it.diagram || null
    readonly property var fx: it.effects || ({})
    function rgb(c) { return !c ? "" : Array.isArray(c) || c.length === 3 && c[0] !== undefined && typeof c !== "string" ? "#" + Array.from(c).map(n => n.toString(16).padStart(2, "0")).join("") : "#" + String(c).replace("#", "").toLowerCase() }
    // (WordCraft tells a solid fill as [r, g, b], or with its transparency as { type, color, transparency })
    readonly property var fill: { const f = it.fill; return !f ? null : f.color ? f : f.length === 3 ? { color: f, transparency: 0 } : null }
    readonly property bool mixed: !!it.fill && !fill      // a gradient: none of the colors
    readonly property string at: {      // which of the nine places on the page it has
        const s = office.state.section, r = o && o.rect;
        if (!s || !r || o.wrap === "inline") return "";
        const place = (a, w, lo, hi) => Math.abs(a - lo) < 1.5 ? 0 : Math.abs(a + w - hi) < 1.5 ? 2 : Math.abs(a + w / 2 - (lo + hi) / 2) < 1.5 ? 1 : -1;
        const x = place(r[1], r[3], s.marginLeft, s.pageW - s.marginRight), y = place(r[2], r[4], Math.abs(s.marginTop), s.pageH - Math.abs(s.marginBottom));
        return x < 0 || y < 0 ? "" : ["top", "middle", "bottom"][y] + ["Left", "Center", "Right"][x];
    }
    Part {
        icon: "image"
        text: page.o ? (page.o.picture ? "picture" : page.chart ? "chart" : page.diagram ? "diagram" : page.o.textBox ? "text box" : page.it.kind === "group" ? "group" : "shape") : "pictures"
        Txt { visible: !page.o; width: parent.width; wrapMode: Text.Wrap; text: "Select a picture in the document to edit it, or insert a new one."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { list: true; columns: 1; model: [{ text: "insert picture…", icon: "image" }]; onPicked: page.app.choosePicture() }
        Column {
            visible: page.o !== null
            width: parent.width
            spacing: Theme.px(4)
            readonly property real w: page.o ? page.o.w || page.o.rect[3] : 100
            readonly property real h: page.o ? page.o.h || page.o.rect[4] : 100
            readonly property real wide: (office.state.section || { pageW: 612 }).pageW
            id: size
            readonly property real ratio: w / Math.max(1, h)     // a picture keeps its shape
            SlideLine { name: "width"; app: page.app; from: 12; to: size.wide; step: 1; value: size.w; format: (v) => String(Math.round(v)); act: (v) => ["arrange.bounds", page.o.picture ? { width: v, height: v / size.ratio } : { width: v }] }
            SlideLine { name: "height"; app: page.app; from: 12; to: size.wide; step: 1; value: size.h; format: (v) => String(Math.round(v)); act: (v) => ["arrange.bounds", page.o.picture ? { width: v * size.ratio, height: v } : { height: v }] }
            SlideLine { visible: !page.chart && !page.diagram; name: "rotation"; looks: "turn"; app: page.app; from: -180; to: 180; step: 5; resetTo: 0; value: { const a = page.o ? page.o.angle || 0 : 0; return a > 180 ? a - 360 : a } format: (v) => Math.round(v) + "°"; act: (v) => ["arrange.rotation", { degrees: Math.round(v) }] }
        }
    }
    Part {
        visible: page.shaped
        icon: "paint-bucket"
        text: "fill"
        Inks { none: "none"; current: page.mixed ? "?" : page.fill ? page.rgb(page.fill.color) : ""; onPicked: (c) => page.go("shape.fill", c.length ? { color: c.slice(1), transparency: page.fill ? page.fill.transparency || 0 : 0 } : { color: null }) }
        SlideLine { visible: page.fill !== null; name: "transparency"; app: page.app; from: 0; to: 100; step: 1; value: page.fill ? page.fill.transparency || 0 : 0; format: (v) => Math.round(v) + "%"; act: (v) => ["shape.fill", { color: page.rgb(page.fill.color).slice(1), transparency: Math.round(v) }] }
    }
    Part {
        visible: page.shaped
        icon: "square"
        text: "outline"
        Inks { none: "none"; current: page.it.stroke ? page.rgb(page.it.stroke) : ""; onPicked: (c) => page.go("shape.outline", { color: c.length ? c.slice(1) : null }) }
        SlideLine { visible: !!page.it.stroke; name: "thickness"; looks: "thick"; app: page.app; from: 0.25; to: 12; step: 0.25; value: page.it.strokeWidth || 1; format: (v) => +v.toFixed(2) + " pt"; act: (v) => ["shape.outline", { width: v }] }
        Choices { visible: !!page.it.stroke; columns: 3; faceH: Theme.px(26); model: [["solid", "solid"], ["dashed", "dash"], ["dotted", "dot"]].map(k => ({ tip: k[0], k: k[1], draw: ["dash", k[1]], on: String(page.it.dash || "solid").replace("system", "").toLowerCase() === k[1] })); onPicked: (i, m) => page.go("shape.outline", { dash: m.k }) }
    }
    Part {
        visible: page.shaped
        fold: true
        icon: "=fx"
        text: "effects"
        Choices {
            columns: 3
            faceH: Theme.px(46)
            model: [["shadow", "shadow", "offsetBottomRight", null], ["glow", "glow", { color: "4F5A12", size: 8 }, null], ["soft edges", "softEdge", 6, null]].map(k => ({ text: k[0], k: k[1], on: !!page.fx[k[1]] || k[1] === "softEdge" && !!page.fx.soft_edge, set: k[2], arg: { put: true, aspect: 1.7, run: [["insert.shape", { kind: "roundedRectangle", width: 60, height: 34, fill: "808080", stroke: "808080" }], ["shape.effects", { [k[1]]: k[2] }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("shape.effects", { [m.k]: m.on ? null : m.set })
        }
        Label { name: "change shape" }
        Choices { flat: true; columns: 7; model: [["rectangle", "rectangle"], ["roundedRectangle", "square"], ["ellipse", "circle"], ["triangle", "triangle"], ["diamond", "diamond"], ["star", "star"], ["heart", "heart"]].map(k => ({ icon: k[1], tip: k[0] === "roundedRectangle" ? "rounded rectangle" : k[0], k: k[0], on: page.it.shape === k[0] })); onPicked: (i, m) => page.go("shape.change", { kind: m.k }) }
        Label { visible: page.o !== null && page.o.textBox === true; name: "text in shape" }
        Choices { visible: page.o !== null && page.o.textBox === true; columns: 3; faceH: Theme.px(36); model: [["top", "t"], ["middle", "ctr"], ["bottom", "b"]].map(k => ({ tip: k[0], k: k[1], draw: ["anchor", k[0]], on: String((page.it.body || {}).anchor || "top").toLowerCase().replace("center", "middle") === k[0] })); onPicked: (i, m) => page.go("shape.alignText", { anchor: m.k }) }
        Choices { visible: page.o !== null && page.o.textBox === true; columns: 3; model: [["horizontal", "horz"], ["90°", "vert"], ["270°", "vert270"]].map(k => ({ text: k[0], k: k[1], on: String((page.it.body || {}).vert || "horz").toLowerCase() === k[1] })); onPicked: (i, m) => page.go("shape.textDirection", { dir: m.k }) }
    }
    Part {
        visible: page.chart !== null
        icon: "chart-line"
        text: "chart type"
        Choices { columns: 3; faceH: Theme.px(48); model: [["column", "column"], ["stacked", "columnStacked"], ["bar", "bar"], ["stacked bar", "barStacked"], ["line", "line"], ["area", "area"], ["pie", "pie"], ["doughnut", "doughnut"], ["scatter", "scatter"]].map(k => ({ text: k[0], k: k[1], on: page.chart !== null && page.chart.type === k[1], draw: ["chart", k[1].replace("Stacked", ""), k[1].indexOf("Stacked") > 0 ? "stacked" : "clustered"] })); onPicked: (i, m) => page.go("chart.type", { type: m.k }) }
        Field { id: ct; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Title"; onAccepted: { page.go("chart.title", { text: text.trim() || null }); page.app.back() } onEscaped: page.app.back() }
        Binding { target: ct; property: "text"; value: page.chart ? page.chart.title || "" : ""; when: !ct.input.activeFocus }
        SwitchLine { name: "legend"; on: page.chart !== null && !!page.chart.legend; onToggled: (v) => page.go("chart.legend", { pos: v ? "bottom" : "none" }) }
        SwitchLine { name: "data labels"; on: page.chart !== null && (page.chart.dataLabels || page.chart.data_labels) === true; onToggled: (v) => page.go("chart.dataLabels", { on: v }) }
    }
    Part {
        id: nums
        visible: page.chart !== null
        icon: "table"
        text: "chart data"
        property int row: 0
        readonly property var all: page.chart ? page.chart.series : []
        readonly property var s: all.length ? all[Math.min(row, all.length - 1)] : null
        function put(categories, series) { page.app.run("chart.editData", { data: { categories: categories, series: series } }) }
        function copy() { return all.map(s => ({ name: s.name, values: Array.from(s.values) })) }
        Choices { raw: true; columns: 3; model: nums.all.map((s, i) => ({ text: s.name || String(i + 1), on: i === nums.row })); onPicked: (i) => nums.row = i }
        Repeater {
            model: page.chart ? Math.min(40, page.chart.categories.length) : 0
            delegate: NumBox { required property int index; name: page.chart ? page.chart.categories[index] || String(index + 1) : ""; value: nums.s && nums.s.values[index] !== null && nums.s.values[index] !== undefined ? String(+Number(nums.s.values[index]).toFixed(6)) : "–"; onTyped: (n) => { const a = nums.copy(); a[Math.min(nums.row, a.length - 1)].values[index] = n; nums.put(page.chart.categories, a) } }
        }
        Choices {
            list: true
            columns: 1
            model: [{ text: "add row", icon: "plus" }, { text: "remove last row", icon: "minus", enabled: page.chart !== null && page.chart.categories.length > 1 }, { text: "use copied cells", icon: "clipboard", tip: "copy them in Sheets, with names in the first row and column" }]
            onPicked: (i) => {
                const c = Array.from(page.chart.categories);
                if (i === 0) nums.put(c.concat([String(c.length + 1)]), nums.copy().map(s => ({ name: s.name, values: s.values.concat([0]) })));
                else if (i === 1) nums.put(c.slice(0, -1), nums.copy().map(s => ({ name: s.name, values: s.values.slice(0, c.length - 1) })));
                else { const t = page.app.copiedTable(); if (t) nums.put(t.categories, t.series) }
            }
        }
    }
    Part {
        id: dia
        visible: page.diagram !== null
        icon: "tree-structure"
        text: "diagram text"
        readonly property var items: page.diagram ? page.diagram.items : []
        function put(l) { page.app.run("smartArt.items", { items: l }) }
        function copy() { return items.map(x => ({ text: x.text, level: x.level || 0 })) }
        Repeater {
            model: dia.items.length
            delegate: Item {
                id: node
                required property int index
                readonly property var m: dia.items[index] || ({ text: "", level: 0 })
                width: parent.width; height: Theme.px(28)
                Field { id: say; x: Math.min(3, node.m.level || 0) * Theme.px(12); width: parent.width - x - tl.width; implicitHeight: Theme.px(28); onAccepted: { const l = dia.copy(); l[node.index].text = text; dia.put(l) } onEscaped: page.app.back() }
                Binding { target: say; property: "text"; value: node.m.text; when: !say.input.activeFocus }
                Row { id: tl; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    SmallButton { icon: "caret-right"; tip: "move down a level"; enabled: node.index > 0; onClicked: page.app.run("smartArt.demote", { index: node.index }) }
                    SmallButton { icon: "trash"; tip: "delete"; enabled: dia.items.length > 1; onClicked: { const l = dia.copy(); l.splice(node.index, 1); dia.put(l) } } }
            }
        }
        Choices { list: true; columns: 1; model: [{ text: "add item", icon: "plus" }]; onPicked: page.app.run("smartArt.addShape", { text: "Text" }) }
        Label { name: "diagram type" }
        Choices {
            columns: 2
            faceH: Theme.px(60)
            model: [["list", "basicList"], ["process", "process"], ["cycle", "cycle"], ["hierarchy", "hierarchy"], ["pyramid", "pyramid"], ["radial", "radial"], ["matrix", "matrix"], ["Venn", "venn"]].map(k => ({ text: k[0], k: k[1], on: page.diagram !== null && page.diagram.layout === k[1], arg: { put: true, aspect: 1.8, run: [["insert.smartArt", { layout: k[1] }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.go("smartArt.layout", { layout: m.k })
        }
        Label { name: "colors" }
        Choices { columns: 4; raw: true; model: ["colorful", "accent1", "accent2", "accent3", "accent4", "accent5", "accent6"].map((k, i) => ({ text: i ? String(i) : Theme.cap("all"), tip: i ? "theme color " + i : "all theme colors", k: k, on: page.diagram !== null && page.diagram.colors === k })); onPicked: (i, m) => page.go("smartArt.colors", { variant: m.k }) }
    }
    Part {
        // (WordCraft leaves charts and diagrams where they are)
        visible: page.o !== null && !page.chart && !page.diagram
        icon: "=textwrap"
        text: "text wrapping"
        Choices {
            columns: 3
            faceH: Theme.px(52)
            model: [["in line", "inline"], ["square", "square"], ["tight", "tight"], ["top & bottom", "topAndBottom"], ["behind text", "behindText"], ["in front", "inFrontOfText"]].map(k => ({ text: k[0], draw: ["wrap", k[1]], on: page.o !== null && page.o.wrap === k[1], k: k[1] }))
            onPicked: (i, m) => page.go("arrange.wrap", { wrap: m.k })
        }
        Choices { list: true; columns: 2; model: [{ text: "bring forward", icon: "arrow-up", id: "arrange.bringForward" }, { text: "send back", icon: "arrow-down", id: "arrange.sendBackward" }, { text: "flip horizontal", icon: "flip-horizontal", id: "arrange.rotate", p: { direction: "flipHorizontal" } }, { text: "flip vertical", icon: "flip-vertical", id: "arrange.rotate", p: { direction: "flipVertical" } }]; onPicked: (i, m) => page.go(m.id, m.p) }
        Label { name: "position on page" }
        Choices { columns: 3; faceH: Theme.px(44); model: [["top", 0], ["middle", 1], ["bottom", 2]].reduce((l, v) => l.concat([["Left", 0], ["Center", 1], ["Right", 2]].map(h => ({ tip: v[0] + ", " + h[0].toLowerCase(), k: v[0] + h[0], draw: ["place", h[1], v[1]], on: page.at === v[0] + h[0] }))), []); onPicked: (i, m) => page.go("arrange.position", { preset: m.k }) }
    }
    Part {
        visible: page.o !== null && page.o.picture === true
        icon: "sliders-horizontal"
        text: "picture style"
        Choices { columns: 3; faceH: Theme.px(52); model: [["none", ""], ["thin frame", "simpleFrame"], ["frame", "thickFrame"], ["rounded", "rounded"], ["soft edges", "softEdge"], ["shadow", "shadow"]].map(k => ({ text: k[0], k: k[1], on: (page.done.style || "") === k[1], draw: ["photo", k[1]] })); onPicked: (i, m) => { if (m.k.length) page.go("picture.style", { style: m.k }); else page.go("picture.reset") } }
        Label { name: "crop" }
        Repeater {
            model: ["left", "top", "right", "bottom"]
            delegate: SlideLine {
                required property string modelData
                required property int index
                readonly property var c: page.it.crop || [0, 0, 0, 0]
                name: modelData; app: page.app; from: 0; to: 90; step: 1; value: (c[index] || 0) * 100; format: (v) => Math.round(v) + "%"
                act: (v) => ["picture.crop", { left: c[0], top: c[1], right: c[2], bottom: c[3], [modelData]: v / 100 }]
            }
        }
    }
    Part {
        id: light
        visible: page.o !== null && page.o.picture === true
        fold: true
        icon: "sun-dim"
        text: "adjustments"
        readonly property var v: Object.assign({ brightness: 0, contrast: 0, sharpen: 0 }, page.done.light || {})
        readonly property string tone: { const c = page.done.color; return !c ? "saturation100" : c.mode + (c.saturation || "") }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Brightness, contrast and sharpness can't be combined with transparency or color. Changing one resets the others."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Repeater { model: [["brightness", "brightness"], ["contrast", "contrast"], ["sharpness", "sharpen"]]; delegate: SlideLine { required property var modelData; name: modelData[0]; from: -100; to: 100; step: 1; bipolar: true; value: light.v[modelData[1]]; format: (v) => String(Math.round(v)); onDone: (x) => page.go("picture.corrections", Object.assign({}, light.v, { [modelData[1]]: Math.round(x) })) } }
        SlideLine { name: "transparency"; from: 0; to: 100; step: 1; value: page.done.clear || 0; format: (v) => Math.round(v) + "%"; onDone: (x) => page.go("picture.transparency", { percent: Math.round(x) }) }
        Label { name: "color" }
        Choices { columns: 2; model: [["original", "saturation", 100], ["grayscale", "grayscale"], ["sepia", "sepia"], ["washout", "washout"], ["black & white", "blackAndWhite"], ["vivid", "saturation", 180]].map(k => ({ text: k[0], on: light.tone === k[1] + (k[2] || ""), p: k[2] ? { mode: k[1], saturation: k[2] } : { mode: k[1] } })); onPicked: (i, m) => page.go("picture.color", m.p) }
        Label { name: "artistic effects" }
        Choices { columns: 2; model: [["none", "none"], ["blur", "blur"], ["invert", "invert"], ["posterize", "posterize"], ["pixelate", "pixelate"]].map(k => ({ text: k[0], k: k[1], on: (page.done.effect || "none") === k[1] })); onPicked: (i, m) => page.go("picture.effects", { effect: m.k }) }
        Choices { list: true; columns: 1; model: [{ text: "remove background", icon: "=removebackground", id: "picture.removeBackground" }, { text: "compress picture", icon: "arrows-in-simple", id: "picture.compress" }, { text: "replace picture…", icon: "swap", id: "" }]
                  onPicked: (i, m) => { if (m.id.length) page.go(m.id); else page.app.choose("open", ["--title", "replace picture", "--accept", "replace", "--filters", JSON.stringify([{ name: "Pictures", globs: ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.bmp"] }]), Os.home + "/Pictures"], (p) => page.go("picture.change", { path: p })) } }
        Label { name: "border" }
        Inks { current: page.done.border ? page.rgb(page.done.border) : "?"; onPicked: (c) => page.go("picture.border", { color: c.slice(1), width: 6 }) }
    }
    Part {
        visible: page.o !== null
        icon: "tag"
        text: "caption"
        Field { id: cap; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Caption text"; onAccepted: page.app.run("references.caption", { label: "Figure", text: text }, () => { cap.text = ""; page.app.back() }); onEscaped: page.app.back() }
        Field { id: alt; width: parent.width; implicitHeight: Theme.px(28); icon: "eye"; placeholder: "Alt text"; onAccepted: page.app.run("object.altText", { text: text }, () => { alt.text = ""; page.app.say("Alt text saved", "done"); page.app.back() }); onEscaped: page.app.back() }
    }
}
