import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var engine: office
    readonly property real shape: app.deck.size ? app.deck.size[1] / app.deck.size[0] : 0.5625
    // drawn on the panel's ground; each theme's own paper and ink are the two dots in the corner
    readonly property var paper: ({ ground: String(Theme.solidRaised), ink: String(Theme.textPrimary), after: true })
    property var t: ({ themes: [], fontSchemes: [], colorSchemes: [] })
    Component.onCompleted: office.ask("themes", {}, (v) => { if (v) t = v })
    Part {
        icon: "palette"
        text: "theme"
        // this slide, as each of them would have it
        Choices {
            columns: 2
            raw: true
            faceH: Math.round((width - Theme.px(4)) / 2 * page.shape)
            model: page.t.themes.map(t => ({ text: t.name, tip: t.major === t.minor ? t.major : t.major + ", " + t.minor, on: page.app.deck.theme === t.name, k: t.name, colors: t.colors, arg: { here: true, prompts: true, shade: page.paper, run: [["design.theme", { name: t.name }]] } }))
            face: Component { Film { shade: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot
                Row {
                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(5); spacing: Theme.px(3)
                    Repeater { model: { const c = it.m.colors || {}; return [c.lt1 || c.bg1, c.dk1 || c.tx1].filter(x => !!x) } Rectangle { required property var modelData; width: Theme.px(9); height: width; radius: width / 2; color: modelData; border.width: 1; border.color: Theme.line } }
                }
            } }
            onPicked: (i, m) => page.app.go("design.theme", { name: m.k })
        }
    }
    Part {
        icon: "drop-half"
        text: "colors"
        Choices { columns: 3; raw: true; faceH: Theme.px(46); model: page.t.colorSchemes.map(c => ({ text: c, on: page.app.deck.scheme === c, arg: { close: true, ground: String(Theme.solidRaised), run: [["design.colors", { name: c }], ["insert.smartArt", { kind: "pyramid" }]] } })); face: Component { Film { shade: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("design.colors", { name: m.text }) }
    }
    Part {
        icon: "text-aa"
        text: "fonts"
        context: page.app.deck.fonts ? page.app.deck.fonts.major : ""
        Repeater { model: page.t.fontSchemes.filter((f, i, l) => l.findIndex(x => x.major === f.major && x.minor === f.minor) === i); delegate: ListRow { required property var modelData; on: !!page.app.deck.fonts && page.app.deck.fonts.major === modelData.major && page.app.deck.fonts.minor === modelData.minor; text: modelData.major; readonly property bool here: Qt.fontFamilies().indexOf(modelData.major) >= 0; face: here ? modelData.major : ""; faceSize: Theme.fs(13); sub: here ? (modelData.minor === modelData.major ? "" : modelData.minor) : "not installed"; onClicked: page.app.go("design.fonts", { major: modelData.major, minor: modelData.minor }) } }
    }
    Part {
        icon: "frame-corners"
        text: "slide size"
        context: page.app.deck.size ? Math.round(page.app.deck.size[0]) + " × " + Math.round(page.app.deck.size[1]) : ""
        Choices { columns: 2; faceH: Theme.px(56); model: [{ text: "widescreen 16:9", k: "widescreen", draw: ["slide", 16 / 9], on: page.shape < 0.65 }, { text: "standard 4:3", k: "standard", draw: ["slide", 4 / 3], on: page.shape >= 0.65 }]; onPicked: (i, m) => page.app.go("design.slideSize", { preset: m.k, scale: "ensureFit" }) }
    }
    Part {
        fold: true
        icon: "swatches"
        text: "variants"
        id: kinds
        property var v: ({ variants: [], current: -1 })
        function load() { if (open) office.run("design.variants", {}, (r) => { if (r) v = r }) }
        onOpenChanged: load()
        Component.onCompleted: load()
        Connections { target: page.app; function onDeckChanged() { kinds.load() } }
        Choices { columns: 2; faceH: Theme.px(34); model: kinds.v.variants.map((x, i) => ({ tip: x.name, colors: x.colors, on: i === kinds.v.current }))
                  face: Component { Item { id: dots; readonly property var it: parent; anchors.fill: parent; Row { anchors.centerIn: parent; spacing: Theme.px(3); Repeater { model: dots.it.m.colors.slice(0, 2).concat(dots.it.m.colors.slice(4, 8)); Rectangle { required property var modelData; width: Theme.px(14); height: width; radius: width / 2; color: modelData; border.width: 1; border.color: Theme.line } } } } }
                  onPicked: (i) => page.app.go("design.variant", { index: i }) }
        Choices { list: true; columns: 1; model: [{ text: "theme from file…", icon: "folder-open" }]; onPicked: page.app.choose("open", ["--title", "theme from file", "--accept", "use", "--filters", JSON.stringify([{ name: "Themes & presentations", globs: ["*.thmx", "*.pptx", "*.potx"] }]), page.app.here], (p) => page.app.go("design.browseTheme", { path: p })) }
    }
    Part {
        id: used
        fold: true
        icon: "swap"
        text: "replace fonts"
        property var all: []
        property string from: ""
        function load() { if (open) office.run("font.used", {}, (r) => { all = r || []; if (all.indexOf(from) < 0) from = all.length ? all[0] : "" }) }
        onOpenChanged: load()
        Component.onCompleted: load()
        Connections { target: page.app; function onDeckChanged() { used.load() } }
        Choices { columns: 2; raw: true; model: used.all.map(f => ({ text: f, on: f === used.from })); onPicked: (i, m) => used.from = m.text }
        FontField { app: page.app; current: ""; onUse: (f) => page.app.go("font.replace", { from: used.from, to: f }) }
    }
}
