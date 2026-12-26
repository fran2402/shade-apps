import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var engine: office
    readonly property var foot: office.state.footer || ({})
    readonly property var shorter: ({ "Title and Vertical Text": "Vertical Text", "Vertical Title and Text": "Vertical Title", "Picture with Caption": "Picture, Caption", "Content with Caption": "Content, Caption", "Title and Content": "Title, Content" })
    readonly property real shape: app.deck.size ? app.deck.size[1] / app.deck.size[0] : 0.5625
    Part {
        icon: "layout"
        text: "layout"
        Choices {
            id: lays
            columns: 2
            raw: true
            faceH: Math.round((width - Theme.px(4)) / 2 * page.shape)
            model: (page.app.deck.layouts || []).map(l => ({ text: page.shorter[l.name] || l.name, tip: page.shorter[l.name] ? l.name : "", on: page.app.slide.layout === l.name, k: l.name, arg: { prompts: true, run: [["slide.new", { layout: l.name }]] } }))
            face: Component { Film { readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } }
            onPicked: (i, m) => fresh.on ? page.app.go("slide.new", { layout: m.k }) : page.app.go("slide.layout", { layout: m.k })
        }
        SwitchLine { id: fresh; name: "add as new slide"; onToggled: (v) => fresh.on = v }
        Choices { list: true; columns: 1; model: [{ text: "reset slide", icon: "arrow-counter-clockwise" }]; onPicked: page.app.go("slide.reset") }
    }
    Part {
        icon: "drop-half"
        text: "background"
        context: every.on ? "every slide" : "this slide"
        Inks { colors: ["#ffffff"].concat(page.app.hues.filter(c => c !== "#ffffff")).concat(["#1f1f1b", "#f5f4ee"]).filter((c, i, a) => a.indexOf(c) === i); current: String(page.app.slide.background || "").toLowerCase(); onPicked: (c) => page.app.go("design.background", { color: c, all: every.on }) }
        SwitchLine { id: every; name: "apply to all slides"; onToggled: (v) => every.on = v }
        SwitchLine { name: "hide background graphics"; on: page.app.slide.bare === true; onToggled: (v) => page.app.run("design.hideBackgroundGraphics", { hide: v }) }
        Choices { list: true; columns: 1; model: [{ text: "reset to theme", icon: "arrow-counter-clockwise" }]; onPicked: page.app.go("design.background", { reset: true, all: every.on }) }
    }
    Part {
        icon: "hash"
        text: "footer"
        Binding { target: foot; property: "text"; value: page.foot.footer ? page.foot.footerText || "" : ""; when: !foot.input.activeFocus }
        Field { id: foot; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Footer text"; onAccepted: page.app.go("design.headerFooter", { footer: text.trim().length > 0, footerText: text.trim() }); onEscaped: page.app.back() }
        SwitchLine { name: "slide numbers"; on: page.foot.slideNumber === true; onToggled: (v) => page.app.run("design.headerFooter", { slideNumber: v }) }
    }
    Part {
        fold: true
        icon: "magic-wand"
        text: "design ideas"
        property var all: []
        id: ideas
        function load() { if (open) office.run("design.ideas", {}, (v) => all = v || []) }
        onOpenChanged: load()
        Component.onCompleted: load()
        Connections { target: page.app; function onSlideChanged() { soon.restart() } }
        Timer { id: soon; interval: 300; onTriggered: ideas.load() }
        Txt { visible: !ideas.all.length; width: parent.width; wrapMode: Text.Wrap; text: "No ideas for this slide"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { columns: 1; raw: true; faceH: Math.round(width * page.shape); model: ideas.all.map(x => ({ text: x.label.replace("Centred", "Centered"), k: x.id, arg: { here: true, run: [["design.applyIdea", { id: x.id }]] } })); face: Component { Film { shade: false; readonly property var it: parent; anchors.fill: parent; office: page.engine; arg: it.m.arg; play: it.hot } } onPicked: (i, m) => page.app.go("design.applyIdea", { id: m.k }) }
    }
    Part {
        id: parts
        fold: true
        icon: "rows"
        text: "sections"
        readonly property var all: office.state.sections || []
        Repeater {
            model: parts.all
            delegate: ListRow {
                id: sec
                required property var modelData
                required property int index
                text: modelData.name; sub: String(modelData.slides.length)
                onClicked: if (modelData.slides.length) page.app.toSlide(modelData.slides[0])
                tools: [ SmallButton { icon: "arrow-up"; tip: "move up"; enabled: sec.index > 0; onClicked: page.app.run("section.move", { index: sec.index, to: sec.index - 1 }) }, SmallButton { icon: "trash"; tip: "remove section, keep slides"; onClicked: page.app.run("section.remove", { index: sec.index }) } ]
            }
        }
        Field { id: secName; width: parent.width; implicitHeight: Theme.px(28); placeholder: "New section from this slide"; onAccepted: if (text.trim().length) page.app.go("section.add", { name: text.trim(), at: page.app.slide.index }, () => secName.text = ""); onEscaped: page.app.back() }
    }
    Part {
        fold: true
        icon: "files"
        text: "import slides"
        Choices { list: true; columns: 1; model: [{ text: "use this theme…", icon: "presentation", tip: "slides from another presentation, in this presentation's theme" }, { text: "keep original theme…", icon: "palette" }, { text: "from copied outline", icon: "list-bullets", tip: "one slide per top-level line, with the indented lines as its text" }]
                  onPicked: (i) => { if (i === 2) { const t = String(office.clipboard().text || ""); if (t.trim().length) page.app.go("slide.fromOutline", { text: t }); else page.app.say("Copy an outline first", "warn") } else page.app.choose("open", ["--title", "import slides", "--accept", "import", "--filters", JSON.stringify([{ name: "Presentations", globs: page.app.openGlobs }]), page.app.here], (p) => page.app.go("slide.reuse", { path: p, keepFormatting: i === 1 })) } }
    }
}
