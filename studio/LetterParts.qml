import QtQuick
import Shade
import ShadeOffice

// The font, the size and how the lines lie: what is wanted of any text. While letters are marked it is
// about them alone. `whole`: with everything else a font can do.
Part {
    id: l
    required property var app
    property bool whole: false
    readonly property var art: app.art
    readonly property var s: art.text || ({})
    readonly property bool some: !!art.text
    readonly property string family: String(s.font_family || "")
    readonly property string style: String(s.font_style || "Regular")
    property var styles: []
    property var axes: []                   // of a variable font: [{ tag, name, min, max, value }]
    readonly property string face: family + "\n" + style
    onFaceChanged: look()
    Component.onCompleted: look()
    function look() {
        if (!family.length) { styles = []; axes = []; return }
        const asked = face;
        app.engine.ask("peek", { id: "text.fontList", params: { family: family, style: style } }, (v, e) => { if (asked !== l.face) return; styles = e.length ? [] : v.styles || []; axes = e.length ? [] : (v.axes || []).filter(a => !a.hidden) });
    }
    readonly property var marked: art.type ? art.type.marked : null
    icon: "=paneltype"
    text: "Character"
    context: marked && marked[1] > marked[0] ? "Selected characters" : ""
    SizeLine { app: l.app; size: l.s.size || l.app.options.size || null; set: (v) => ["vec:text.setStyle", { size: v }] }
    FontField { app: l.app; rows: l.whole ? 7 : 5; current: l.family || String(l.app.options.font || ""); onUse: (f) => l.app.vec("text.setStyle", { font: f }) }
    Drop {
        visible: l.some && l.styles.length > 1
        width: parent.width; implicitHeight: Theme.px(28)
        anchors.verticalCenter: undefined
        searchable: false
        options: l.styles
        current: l.style
        onPicked: (i, v) => l.app.vec("text.setStyle", { style: v })
    }
    Offer {
        visible: l.whole && l.some && l.axes.length > 0
        app: l.app
        set: l.axes.map(a => ({ key: a.tag, name: String(a.name).toLowerCase(), from: a.min, to: a.max, rest: a.value, step: a.max - a.min > 20 ? 1 : 0.01 }))
        values: l.s.fontAxes || ({})
        onChanged: (k, v, last) => l.app.live("vec:text.setFormat", { fontAxes: { [k]: v } }, last)
    }
    Choices {
        visible: l.some
        flat: true
        columns: 7
        readonly property string how: String(l.art.para ? l.art.para.justify : "").toLowerCase()
        model: [["left", "text-align-left", "Align Left"], ["center", "text-align-center", "Align Center"], ["right", "text-align-right", "Align Right"], ["justifyLeft", "=justifylastleft", "Justify with Last Line Aligned Left"], ["justifyCenter", "=justifylastcenter", "Justify with Last Line Aligned Center"], ["justifyRight", "=justifylastright", "Justify with Last Line Aligned Right"], ["justifyAll", "=justifyall", "Justify All Lines"]]
            .slice(0, l.whole ? 7 : 4).map(a => ({ icon: a[1], tip: a[2], value: a[0], on: how === a[0].toLowerCase() }))
        onPicked: (i, m) => l.app.vec("text.setStyle", { justify: m.value })
    }
    Acts {
        visible: l.some
        readonly property string place: l.s.position ? String(l.s.position.kind || l.s.position) : "normal"
        of: [["allCaps", "All Caps", l.s.all_caps === true], ["smallCaps", "Small Caps", !!l.s.small_caps], ["superscript", "Superscript", place === "superscript"], ["subscript", "Subscript", place === "subscript"], ["underline", "Underline", l.s.underline === true], ["strikethrough", "Strikethrough", l.s.strikethrough === true]].map(a => ({ key: a[0], text: a[1], on: a[2] }))
        onPicked: (i, m) => l.app.vec("text.setFormat", i === 2 || i === 3 ? { position: m.on ? "normal" : m.key } : { [m.key]: !m.on })
    }
    Label { visible: l.some; name: "Change Case" }
    Acts {
        visible: l.some
        columns: 4
        of: [["upper", "UPPERCASE"], ["lower", "lowercase"], ["title", "Title Case"], ["sentence", "Sentence case"]].map(a => ({ c: a[0], text: a[1], tip: "Rewrites the text in this case" }))
        onPicked: (i, m) => l.app.vec("type.changeCase", { case: m.c })
    }
    Choices { visible: l.some && !l.whole; list: true; columns: 1; model: [{ text: "More Type Options", icon: "caret-right" }]; onPicked: l.app.showPage("type") }
}
