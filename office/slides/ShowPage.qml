import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    Part {
        icon: "presentation"
        text: "slide show"
        context: page.app.deck.seconds > 0 ? "about " + page.app.clock(page.app.deck.seconds) : page.app.slides.length + (page.app.slides.length === 1 ? " slide" : " slides")
        Button { width: parent.width; kind: "primary"; text: "start from beginning"; icon: "play"; tip: "F5"; onClicked: page.app.present(false) }
        Button { width: parent.width; text: "start from slide " + (page.app.slide.index + 1); tip: "Shift+F5"; onClicked: page.app.present(true) }
        SwitchLine { name: "hide this slide"; on: page.app.slide.hidden === true; onToggled: (v) => page.app.run("slide.hide", { hidden: v }) }
    }
    Part {
        id: how
        icon: "sliders-horizontal"
        text: "playback"
        readonly property var v: office.state.setup || ({ shows: [] })
        readonly property int n: page.app.slides.length
        SwitchLine { name: "loop"; on: how.v.loop === true; onToggled: (v) => page.app.run("show.setup", { loop: v }) }
        SwitchLine { name: "advance automatically"; on: how.v.timed === true; onToggled: (v) => page.app.run("show.setup", { useTimings: v }) }
        SwitchLine { name: "play animations"; on: how.v.still !== true; onToggled: (v) => page.app.run("show.setup", { noAnimation: !v }) }
        SlideLine { visible: how.n > 1; name: "first slide"; from: 1; to: how.n; step: 1; value: how.v.range ? how.v.range[0] : 1; format: (v) => String(Math.round(v)); onDone: (v) => page.app.run("show.setup", { from: Math.round(v), to: Math.max(Math.round(v), how.v.range ? how.v.range[1] : how.n) }) }
        SlideLine { visible: how.n > 1; name: "last slide"; from: 1; to: how.n; step: 1; value: how.v.range ? how.v.range[1] : how.n; format: (v) => String(Math.round(v)); onDone: (v) => page.app.run("show.setup", { from: Math.min(Math.round(v), how.v.range ? how.v.range[0] : 1), to: Math.round(v) }) }
    }
    Part {
        fold: true
        icon: "cards"
        text: "custom shows"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Select slides on the right, then name the show."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Repeater {
            model: how.v.shows
            delegate: ListRow { required property var modelData; text: modelData.name; sub: modelData.slides.length + (modelData.slides.length === 1 ? " slide" : " slides"); on: how.v.custom === modelData.name; tip: on ? "show all slides" : "show only these slides"
                                onClicked: page.app.run("show.setup", { custom: on ? null : modelData.name })
                                tools: SmallButton { icon: "trash"; tip: "delete custom show"; onClicked: page.app.run("show.customShow", { name: modelData.name, "delete": true }) } }
        }
        Field { id: cs; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Custom show name"; onEscaped: page.app.back()
                onAccepted: { const n = text.trim(), l = (page.app.slide.chosen || []).slice().sort((a, b) => a - b); if (n.length) page.app.go("show.customShow", { name: n, slides: l.length ? l : [page.app.slide.index] }, () => cs.text = "") } }
    }
    Part {
        icon: "keyboard"
        text: "show shortcuts"
        Repeater {
            model: [["Next", "Space, →, click"], ["Back", "←, right click"], ["Go to slide", "number, Enter"], ["Black screen", "B"], ["Exit", "Esc"]]
            delegate: ListRow { required property var modelData; still: true; text: modelData[0]; sub: modelData[1] }
        }
    }
}
