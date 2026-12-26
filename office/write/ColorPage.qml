import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var engine: office
    readonly property var marks: ({ yellow: "#ffff00", brightGreen: "#00ff00", turquoise: "#00ffff", pink: "#ff00ff", blue: "#0000ff", red: "#ff0000", teal: "#008080", violet: "#800080", darkYellow: "#808000", gray25: "#c0c0c0" })
    Part {
        icon: "=textfillcolor"
        text: "text color"
        Inks { none: "automatic"; current: page.app.hex(page.app.fmt.color); onPicked: (c) => { page.app.run("format.color", { color: c.length ? c.slice(1) : "auto" }); page.app.back() } }
    }
    Part {
        icon: "highlighter"
        text: "highlight"
        Inks {
            none: "none"
            // soft ones, as a marker leaves on paper; one of Word's ten is shown where the text has it
            readonly property string neon: page.app.fmt.highlight ? page.marks[page.app.fmt.highlight] || "" : ""
            colors: ["#e3ecb8", "#c5e6d8", "#c6e2ec", "#d3d9f5", "#edd0e2", "#f6cdbd", "#f7e3a6", "#dcdcd6"].concat(neon.length ? [neon] : [])
            current: neon.length ? neon : page.app.hex((office.state.letters || {}).shading || "")
            onPicked: (c) => { const k = Object.keys(page.marks).find(k => page.marks[k] === c); if (!c.length || k) page.app.run("format.highlight", { color: k || "none" }); else page.app.run("format.shading", { color: c.slice(1) }); page.app.back() }
        }
    }
    Part {
        icon: "file"
        text: "paper color"
        context: "on screen only"
        Choices {
            columns: 3
            faceH: Theme.px(40)
            model: [["cream", "#f5f4ee", "#1f1f1b"], ["white", "#ffffff", "#1f1f1b"], ["dark", "#1d1d1b", "#f0efe9"]].map(k => ({ text: k[0], on: page.app.doc.paper === k[0], k: k[0], ground: k[1], ink: k[2] }))
            face: Component { Rectangle { readonly property var it: parent; anchors.fill: parent; radius: Theme.rControl; color: it.m.ground; Text { anchors.centerIn: parent; text: "Aa"; color: parent.it.m.ink; font.family: page.app.fmt.font || Theme.font; font.pixelSize: Theme.px(18) } } }
            onPicked: (i, m) => { office.ask("paper", { color: m.k }); Store.setValue("write/paper", m.k) }
        }
    }
    Part {
        icon: "eye"
        text: "editing aids"
        SwitchLine { name: "show formatting marks"; on: page.app.doc.marks === true; onToggled: (v) => page.app.run("view.marks", { value: v }) }
        SwitchLine { name: "underline spelling errors"; on: page.app.doc.spelling === true; onToggled: (v) => page.app.run("review.proofing", { value: v }) }
    }
    Part {
        icon: "paint-bucket"
        text: "page color"
        context: "printed"
        Inks { none: "none"; current: page.app.doc.pageColor ? "#" + String(page.app.doc.pageColor).replace("#", "").toLowerCase() : ""; colors: ["#ffffff", "#f5f4ee", "#eef2e2", "#e7f0f2", "#f3e9ee", "#f6ece1", "#e9e9e6"]; onPicked: (c) => page.app.run("design.pageColor", { color: c.length ? c.slice(1) : null }) }
    }
    Part {
        icon: "swatches"
        text: "theme"
        property var names: []
        id: themes
        Component.onCompleted: office.run("design.themes", {}, (v) => { if (v) themes.names = v })
        Choices { columns: 2; faceH: Theme.px(95); model: themes.names.map(n => ({ text: n, on: page.app.doc.theme === n, arg: { run: [["design.theme", { name: n }]] } })); face: Component { Film { accent: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg } } onPicked: (i, m) => page.app.run("design.theme", { name: m.text }) }
    }
}
