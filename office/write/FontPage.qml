import QtQuick
import Shade
import ShadeOffice

// The letters: face, size, how they are set, the styles, and the clipboard under them.
PanelPage {
    id: page
    required property var app
    readonly property var fmt: app.fmt
    readonly property var letters: office.state.letters || ({})
    readonly property var engine: office
    Part {
        icon: "text-aa"
        text: "font"
        context: page.fmt.font || "several"
        Choices {
            flat: true
            columns: 9
            model: [
                { icon: "text-b", tip: "bold (Ctrl+B)", on: page.fmt.bold === true, id: "format.bold" },
                { icon: "text-italic", tip: "italic (Ctrl+I)", on: page.fmt.italic === true, id: "format.italic" },
                { icon: "text-underline", tip: "underline (Ctrl+U)", on: !!page.fmt.underline, id: "format.underline" },
                { icon: "text-strikethrough", tip: "strikethrough (Ctrl+Shift+X)", on: page.fmt.strike === true, id: "format.strikethrough" },
                { icon: "text-superscript", tip: "superscript", on: page.fmt.superscript === true, id: "format.superscript" },
                { icon: "text-subscript", tip: "subscript", on: page.fmt.subscript === true, id: "format.subscript" },
                { icon: "=titlecase", tip: "change case", id: "format.changeCase", p: { mode: "toggle" } },
                { icon: "highlighter", tip: "highlight", on: !!page.fmt.highlight, id: "format.highlight" },
                { icon: "eraser", tip: "clear formatting", id: "format.clear" }
            ]
            onPicked: (i, m) => { page.app.run(m.id, m.p || {}); page.app.back() }
        }
        FontField { app: page.app; rows: 6; current: page.fmt.font || ""; onUse: (f) => { page.app.run("format.font", { name: f }); page.app.back() } }
        SizeLine { app: page.app; size: page.fmt.size; face: page.fmt.font || Theme.font; set: (pt) => ["format.size", { size: pt }] }
        Choices {
            columns: 3
            model: [
                { text: "ligatures", show: "fi", caps: Font.MixedCase, on: page.letters.ligatures === true, set: { ligatures: { standard: page.letters.ligatures !== true, contextual: true, historical: false, discretional: false } } },
                { text: "small caps", show: "Aa", caps: Font.SmallCaps, on: page.fmt.smallCaps === true, set: { smallCaps: page.fmt.smallCaps !== true } },
                { text: "all caps", show: "Aa", caps: Font.AllUppercase, on: page.fmt.caps === true, set: { caps: page.fmt.caps !== true } }
            ]
            faceH: Theme.px(36)
            face: Component { Item { readonly property var it: parent; Text { anchors.centerIn: parent; text: parent.it.m.show; color: parent.it.on ? Theme.primary : Theme.textPrimary; font.family: page.fmt.font || Theme.font; font.pixelSize: Theme.px(19); font.capitalization: parent.it.m.caps } } }
            onPicked: (i, m) => { page.app.set(m.set); page.app.back() }
        }
        SlideLine { name: "spacing"; app: page.app; from: -3; to: 9; step: 0.1; bipolar: true; value: page.fmt.spacing || 0; format: (v) => +v.toFixed(1) + " pt"; act: (v) => ["format.spacing", { points: +v.toFixed(2) }] }
        SlideLine { name: "width"; app: page.app; from: 50; to: 200; step: 1; resetTo: 100; value: page.letters.scale || 100; format: (v) => Math.round(v) + "%"; act: (v) => ["format.scale", { percent: Math.round(v) }] }
        SlideLine { name: "baseline"; app: page.app; from: -12; to: 12; step: 0.5; bipolar: true; value: page.letters.position || 0; format: (v) => +v.toFixed(1) + " pt"; act: (v) => ["format.position", { points: +v.toFixed(1) }] }
    }
    Part {
        fold: true
        icon: "text-underline"
        text: "font options"
        Label { name: "underline" }
        Choices {
            columns: 4
            faceH: Theme.px(34)
            model: ["single", "double", "thick", "dotted", "dash", "wave", "words"].map(k => ({ tip: k === "words" ? "words only" : k, k: k, draw: ["under", k], on: String(page.letters.underline || "").toLowerCase() === k }))
            onPicked: (i, m) => { page.app.run("format.underline", { style: m.k, value: !m.on }); page.app.back() }
        }
        Label { name: "underline color" }
        Inks { none: "same as text"; current: { const c = page.fmt.underlineColor; return c && c !== "auto" ? page.app.hex(c) : "" } onPicked: (c) => { page.app.run("format.underlineColor", { color: c.length ? c.slice(1) : "auto" }); page.app.back() } }
        Label { name: "font effects" }
        Choices {
            columns: 3
            faceH: Theme.px(36)
            model: [["double strike", "doubleStrike", "format.doubleStrikethrough"], ["outline", "outline", "format.outline"], ["shadow", "shadow", "format.shadow"], ["emboss", "emboss", "format.emboss"], ["engrave", "engrave", "format.engrave"], ["hidden", "hidden", "format.hidden"]].map(k => ({ text: k[0], k: k[1], id: k[2], on: page.letters[k[1]] === true }))
            face: Component { Item {
                readonly property var it: parent
                Text { id: aa; anchors.centerIn: parent; text: "Aa"; opacity: parent.it.m.k === "hidden" ? 0.3 : 1; color: parent.it.m.k === "outline" ? Theme.solidRaised : parent.it.on ? Theme.primary : Theme.textPrimary; font.family: page.fmt.font || Theme.font; font.pixelSize: Theme.px(19); style: ({ outline: Text.Outline, shadow: Text.Raised, emboss: Text.Raised, engrave: Text.Sunken })[parent.it.m.k] || Text.Normal; styleColor: parent.it.m.k === "outline" ? Theme.textPrimary : parent.it.m.k === "shadow" ? "black" : Theme.soft(Theme.primary, 0.6) }
                Column { visible: parent.it.m.k === "doubleStrike"; anchors.centerIn: parent; spacing: 2; Repeater { model: 2; Rectangle { width: aa.width + 6; height: 1; color: Theme.textPrimary } } }
            } }
            onPicked: (i, m) => { page.app.run(m.id, {}); page.app.back() }
        }
        Label { name: "change case" }
        Choices { columns: 2; raw: true; model: [["Sentence case", "sentence"], ["lowercase", "lower"], ["UPPERCASE", "upper"], ["Title Case", "title"], ["tOGGLE cASE", "toggle"]].map(k => ({ text: k[0], k: k[1] })); onPicked: (i, m) => { page.app.run("format.changeCase", { mode: m.k }); page.app.back() } }
    }
    Part {
        fold: true
        icon: "=fx"
        text: "text effects"
        Choices {
            columns: 3
            faceH: Theme.px(46)
            model: ["solid", "outlined", "hollow", "gradient", "shadowed", "glowing", "reflected", "sunset"].map(k => ({ text: k, k: k, on: page.letters.art === k, arg: { word: "Aa", aspect: 1.8, run: [["format.textEffects", { style: k }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => { page.app.run("format.textEffects", { style: m.k }); page.app.back() }
        }
        Choices { list: true; columns: 1; model: [{ text: "remove effect", icon: "eraser", enabled: !!page.letters.effects }]; onPicked: { page.app.run("format.textEffects", { clear: true }); page.app.back() } }
    }
    Part {
        icon: "=paragraphstyles"
        text: "styles"
        StyleList { app: page.app; most: 9; onUse: (id) => { page.app.run("styles.apply", { style: id }); page.app.back() } }
    }
    Part {
        icon: "clipboard"
        text: "clipboard"
        Choices {
            flat: true
            columns: 5
            model: [
                { icon: "clipboard", tip: "paste (Ctrl+V)" }, { icon: "scissors", tip: "cut (Ctrl+X)" }, { icon: "copy", tip: "copy (Ctrl+C)" },
                { icon: "paint-roller", tip: "format painter", on: page.app.doc.painter === true }, { icon: "clipboard-text", tip: "paste as plain text (Ctrl+Shift+V)" }
            ]
            onPicked: (i) => {
                if (i === 0) page.app.paste(); else if (i === 1) page.app.copy(true); else if (i === 2) page.app.copy(false);
                else if (i === 3) page.app.run("edit.formatPainter", {}); else page.app.paste(true);
                page.app.back();
            }
        }
    }
}
