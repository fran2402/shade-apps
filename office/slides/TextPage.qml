import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var f: app.fmt
    readonly property var engine: office
    function pts(s) { return !s ? 0 : typeof s === "number" ? s : s.kind === "pts" ? s.v : 0 }
    readonly property bool has: !!app.sel.text || (app.sel.boxes || []).length > 0
    Part {
        icon: "text-aa"
        text: "font"
        context: page.f.font || ""
        Txt { visible: !page.has; width: parent.width; wrapMode: Text.Wrap; text: "Select some text or a text box."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices {
            flat: true
            columns: 7
            enabled: page.has
            model: [
                { icon: "text-b", tip: "bold (Ctrl+B)", on: page.f.bold === true, id: "format.bold" }, { icon: "text-italic", tip: "italic (Ctrl+I)", on: page.f.italic === true, id: "format.italic" }, { icon: "text-underline", tip: "underline (Ctrl+U)", on: !!page.f.underline, id: "format.underline" },
                { icon: "text-strikethrough", tip: "strikethrough (Ctrl+Shift+X)", on: !!page.f.strike, id: "format.strikethrough" }, { icon: "text-superscript", tip: "superscript", on: page.f.superscript === true, id: "format.superscript" }, { icon: "text-subscript", tip: "subscript", on: page.f.subscript === true, id: "format.subscript" }, { icon: "eraser", tip: "clear formatting", id: "format.clear" }
            ]
            onPicked: (i, m) => page.app.go(m.id)
        }
        FontField { app: page.app; current: page.f.font || ""; onUse: (f) => page.app.go("format.font", { family: f }) }
        SizeLine { enabled: page.has; app: page.app; size: page.f.size || null; face: page.f.font || Theme.font; sizes: [8, 10, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 44, 54, 60, 72, 80, 96, 115, 138, 166, 200]; set: (pt) => ["format.size", { size: pt }] }
        SlideLine { enabled: page.has; name: "line spacing"; looks: "lines"; app: page.app; from: 0.7; to: 3; step: 0.05; value: page.f.lineSpacing && page.f.lineSpacing.kind === "pct" ? page.f.lineSpacing.v : 1; format: (v) => page.f.lineSpacing && page.f.lineSpacing.kind !== "pct" && !slide.pressed ? +page.f.lineSpacing.v.toFixed(1) + " pt" : +v.toFixed(2) + " ×"; act: (v) => ["format.lineSpacing", { lines: +v.toFixed(2) }] }
    }
    Part {
        fold: true
        icon: "text-underline"
        text: "font options"
        Label { name: "underline" }
        Choices { enabled: page.has; columns: 6; faceH: Theme.px(34); model: [["single", "sng"], ["double", "dbl"], ["thick", "heavy"], ["dotted", "dotted"], ["dash", "dash"], ["wave", "wavy"]].map(k => ({ tip: k[0], k: k[1], draw: ["under", k[0]], on: page.f.kind === k[1] })); onPicked: (i, m) => page.app.go("format.fontDialog", { underline: m.on ? "none" : m.k }) }
        SlideLine { enabled: page.has; name: "spacing"; app: page.app; from: -3; to: 20; step: 0.5; resetTo: 0; value: page.f.spacing || 0; format: (v) => +v.toFixed(1) + " pt"; act: (v) => ["format.spacing", { pt: v }] }
        SwitchLine { enabled: page.has; name: "shadow"; on: page.f.shadow === true; onToggled: (v) => page.app.run("format.textShadow", { on: v }) }
        SwitchLine { enabled: page.has; name: "outline"; on: page.f.outline === true; onToggled: (v) => page.app.run("format.textOutline", v ? { color: page.f.color || "#000000", width: 1 } : {}) }
        Label { name: "highlight" }
        Inks { enabled: page.has; none: "none"; current: page.app.inkOf(page.f.highlight); colors: page.app.hues; onPicked: (c) => page.app.go("format.highlight", c.length ? { color: c } : {}) }
        Label { name: "change case" }
        Choices { enabled: page.has; columns: 2; raw: true; model: [["Sentence case", "sentence"], ["lowercase", "lower"], ["UPPERCASE", "upper"], ["Title Case", "title"]].map(k => ({ text: k[0], k: k[1] })); onPicked: (i, m) => page.app.go("format.case", { mode: m.k }) }
    }
    Part {
        fold: true
        icon: "=warp"
        text: "text shape"
        Choices {
            enabled: page.has
            columns: 3
            faceH: Theme.px(46)
            model: [["none", "none"], ["arch up", "textArchUp"], ["arch down", "textArchDown"], ["circle", "textCircle"], ["wave", "textWave1"], ["double wave", "textDoubleWave1"], ["inflate", "textInflate"], ["deflate", "textDeflate"], ["slant up", "textSlantUp"], ["slant down", "textSlantDown"], ["chevron", "textChevron"], ["fade up", "textFadeUp"]].map(k => ({ text: k[0], k: k[1], on: (page.f.warp || "none") === k[1], arg: { close: true, room: 1.5, run: [["insert.textBox", { text: "Words", rect: [330, 200, 300, 140] }], ["format.size", { size: 90 }], ["format.textWarp", { preset: k[1] }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
            onPicked: (i, m) => page.app.go("format.textWarp", { preset: m.k })
        }
    }
    Part {
        icon: "=textfillcolor"
        text: "color"
        Inks { enabled: page.has; colors: page.app.hues; current: page.f.color || "-"; onPicked: (c) => page.app.go("format.color", { color: c }) }
    }
    Part {
        icon: "paragraph"
        text: "paragraph"
        Choices {
            flat: true
            columns: 8
            enabled: page.has
            model: [
                { icon: "text-align-left", tip: "left", on: page.f.align === "l", a: "left" }, { icon: "text-align-center", tip: "center", on: page.f.align === "ctr", a: "center" }, { icon: "text-align-right", tip: "right", on: page.f.align === "r", a: "right" }, { icon: "text-align-justify", tip: "justify", on: page.f.align === "just", a: "justify" },
                { icon: "list-bullets", tip: "bullets", on: page.f.bullets === true, id: "format.bullets" }, { icon: "list-numbers", tip: "numbering", on: page.f.numbering === true, id: "format.numbering" }, { icon: "text-outdent", tip: "decrease indent", id: "format.outdent" }, { icon: "text-indent", tip: "increase indent", id: "format.indent" }
            ]
            onPicked: (i, m) => m.a ? page.app.go("format.align", { align: m.a }) : page.app.go(m.id)
        }
        Label { name: "vertical alignment" }
        Choices { columns: 3; faceH: Theme.px(40); enabled: page.has; model: ["top", "middle", "bottom"].map(t => ({ text: t, draw: ["anchor", t], on: page.f.anchor === t })); onPicked: (i, m) => page.app.go("format.anchor", { anchor: m.text }) }
        Choices { columns: 3; faceH: Theme.px(40); enabled: page.has; model: [["no autofit", "none"], ["shrink text", "shrink"], ["resize box", "resize"]].map(k => ({ text: k[0], draw: ["fit", k[1]], k: k[1], on: page.f.autofit === k[1] })); onPicked: (i, m) => page.app.go("format.autofit", { mode: m.k }) }
    }
    Part {
        fold: true
        icon: "text-columns"
        text: "text box options"
        SlideLine { enabled: page.has; name: "space before"; app: page.app; from: 0; to: 60; step: 1; value: page.pts(page.f.before); format: (v) => Math.round(v) + " pt"; act: (v) => ["format.paragraph", { spaceBefore: Math.round(v) }] }
        SlideLine { enabled: page.has; name: "space after"; app: page.app; from: 0; to: 60; step: 1; value: page.pts(page.f.after); format: (v) => Math.round(v) + " pt"; act: (v) => ["format.paragraph", { spaceAfter: Math.round(v) }] }
        SlideLine { enabled: page.has; name: "columns"; app: page.app; from: 1; to: 6; step: 1; value: page.f.columns || 1; format: (v) => String(Math.round(v)); act: (v) => ["format.columns", Math.round(v) > 1 && !page.f.gap ? { count: Math.round(v), spacing: 18 } : { count: Math.round(v) }] }
        SlideLine { visible: (page.f.columns || 1) > 1; name: "spacing"; app: page.app; from: 0; to: 72; step: 1; value: page.f.gap || 0; format: (v) => Math.round(v) + " pt"; act: (v) => ["format.columns", { spacing: Math.round(v) }] }
        Label { name: "margins" }
        Repeater { model: ["left", "top", "right", "bottom"]; delegate: SlideLine { required property string modelData; required property int index; enabled: page.has; name: modelData; app: page.app; from: 0; to: 72; step: 1; value: (page.f.margins || [0, 0, 0, 0])[index]; format: (v) => +v.toFixed(1) + " pt"; act: (v) => ["format.margins", { [modelData]: v }] } }
        Label { name: "text direction" }
        Choices { enabled: page.has; columns: 2; model: [["horizontal", "horizontal"], ["90°", "rotate90"], ["270°", "rotate270"], ["stacked", "stacked"]].map(k => ({ text: k[0], k: k[1], on: page.has && ({ rotate90: "vertical", rotate270: "vertical270" }[k[1]] || k[1]) === (page.f.dir || "horizontal") })); onPicked: (i, m) => page.app.go("format.direction", { dir: m.k }) }
        SwitchLine { enabled: page.has; name: "wrap text"; on: page.f.wrap !== false; onToggled: (v) => page.app.run("format.wrap", { on: v }) }
        SwitchLine { enabled: page.has; name: "right-to-left text"; on: page.f.rtl === true; onToggled: (v) => page.app.run("format.rtl", { on: v }) }
    }
    Part {
        icon: "link"
        text: "link"
        Field { id: url; width: parent.width; implicitHeight: Theme.px(28); icon: "link"; placeholder: "Web or email address"; enabled: page.has; onEscaped: page.app.back()
                onAccepted: { let u = text.trim(); if (!u.length) return; if (!/^[a-z][a-z0-9+.-]*:/i.test(u)) u = (u.indexOf("@") > 0 ? "mailto:" : "https://") + u; page.app.go("insert.hyperlink", { url: u }) } }
    }
    Part {
        icon: "paint-roller"
        text: "formatting"
        Choices { list: true; columns: 1; model: [{ text: "format painter", icon: "paint-roller", on: page.f.painter === true, enabled: page.has }]; onPicked: page.app.go("format.painter", { on: page.f.painter !== true }) }
    }
}
