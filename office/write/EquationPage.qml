import QtQuick
import Shade
import ShadeOffice

// An equation: typed in the page itself, or here as LaTeX; signs and structures go in at the caret.
PanelPage {
    id: page
    required property var app
    readonly property var engine: office
    readonly property var c: office.state.caret || ({})
    readonly property bool within: app.inEquation
    function put(linear) { if (within) app.run("equation.insertStructure", { linear: linear }); else app.run("insert.equation", { linear: linear }); app.back() }
    function sign(ch) { if (within) { app.run("equation.insertSymbol", { char: ch }); app.back() } else app.run("insert.equation", { linear: ch }, () => app.back()) }
    property var gallery: ({ builtins: [], structures: [] })
    Component.onCompleted: office.run("equation.gallery", {}, (v) => { if (v && page) page.gallery = v })
    Part {
        icon: "function"
        text: "equation"
        context: page.within ? (page.c.display ? "own line" : "inline") : ""
        Choices { visible: !page.within; list: true; columns: 1; model: [{ text: "new equation", icon: "plus", tip: "Alt+=" }]; onPicked: { page.app.run("insert.equation", {}); page.app.back() } }
        Label { name: "LaTeX" }
        Field {
            id: tex
            width: parent.width
            placeholder: "\\frac{a}{b}"
            text: page.c.latex || ""
            input.font.family: "monospace"
            onAccepted: { const t = text.trim(); if (!t.length) return; if (page.within) page.app.run("equation.set", { latex: t }, () => page.app.back()); else page.app.run("insert.equation", { latex: t }, () => page.app.back()) }
            onEscaped: page.app.back()
            Connections { target: page; function onCChanged() { if (!tex.input.activeFocus) tex.text = page.c.latex || "" } }
        }
        SwitchLine { visible: page.within; name: "on its own line"; on: page.c.display === true; onToggled: (v) => page.app.run("equation.display", { value: v }) }
        Choices { visible: page.within; columns: 2; model: [{ text: "add number", id: "equation.number" }, { text: "delete", id: "" }]; onPicked: (i, m) => { if (i === 0) page.app.run(m.id, {}); else { page.app.run("equation.exit", {}); page.app.run("edit.undo") } page.app.back() } }
    }
    Part {
        icon: "math-operations"
        text: "structures"
        Choices {
            columns: 4
            raw: true
            model: [["a⁄b", "⬚/⬚", "fraction"], ["xⁿ", "⬚^⬚", "superscript"], ["xₙ", "⬚_⬚", "subscript"], ["xₙᵐ", "⬚_⬚^⬚", "subscript and superscript"], ["√x", "√⬚", "root"], ["ⁿ√x", "√(⬚&⬚)", "nth root"], ["∑", "∑_⬚^⬚▒⬚", "sum"], ["∏", "∏_⬚^⬚▒⬚", "product"],
                    ["∫", "∫⬚▒⬚", "integral"], ["∫ₐᵇ", "∫_⬚^⬚▒⬚", "integral with limits"], ["∮", "∮⬚▒⬚", "contour integral"], ["lim", "lim┬⬚ ⬚", "limit"], ["( )", "(⬚)", "parentheses"], ["[ ]", "[⬚]", "brackets"], ["{ }", "{⬚}", "braces"], ["| |", "|⬚|", "absolute value"]].map(k => ({ text: k[0], tip: k[2], l: k[1] }))
            onPicked: (i, m) => page.put(m.l)
        }
    }
    Part {
        icon: "pi"
        text: "symbols"
        Choices {
            columns: 8
            raw: true
            model: "αβγδεζηθικλμνξπρστυφχψωΓΔΘΛΞΠΣΦΨΩ∂∇∞ℏℓ±∓×⋅÷≠≈≡∼∝≤≥≪≫∈∉⊂⊆∪∩∅∀∃→⇒⇔↦⟨⟩".split("").map(c => ({ text: c }))
            onPicked: (i, m) => page.sign(m.text)
        }
    }
    Part {
        icon: "books"
        text: "common equations"
        Choices {
            columns: 1
            raw: true
            faceH: Theme.px(56)
            model: (page.gallery.builtins || []).map(b => ({ text: b.label, l: b.linear, arg: { equation: b.linear, aspect: 4.5, width: Theme.px(252) * 2 } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } }
            onPicked: (i, m) => page.put(m.l)
        }
    }
}
