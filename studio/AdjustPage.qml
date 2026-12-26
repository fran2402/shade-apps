import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Light and color, as layers over the picture: nothing under them is changed. The chosen one's
// controls on top, the others to add under them, each shown on this very picture.
PanelPage {
    id: page
    required property var app
    readonly property var now: app.layer && app.layer.adjustment ? app.layer.adjustment : null
    readonly property var all: app.offers.adjustments || []
    readonly property var offer: now ? all.find(a => a.id.slice(a.id.lastIndexOf(".") + 1) === now.kind) || null : null
    Part {
        visible: page.now !== null
        icon: "sliders-horizontal"
        text: page.offer ? page.offer.text : page.app.layer ? page.app.layer.name : ""
        tools: SmallButton { icon: "arrow-counter-clockwise"; tip: "Reset"; enabled: page.offer !== null && page.offer.set.length > 0; onClicked: page.reset() }
        Offer { visible: set.length > 0; app: page.app; set: page.offer ? page.offer.set : []; values: page.now ? page.now.params : ({}); onChanged: (k, v, last) => page.app.live("layer.setAdjustment", { [k]: v }, last) }
        Loader { width: parent.width; active: !!page.now && page.now.kind === "curves"; visible: active; sourceComponent: CurveBox { params: page.now ? page.now.params : ({}); onChanged: (k, v, last) => page.app.live("layer.setAdjustment", { [k]: v }, last) } }
        Loader { width: parent.width; active: !!page.now && page.now.kind === "gradientMap"; visible: active; sourceComponent: twoColors }
        Loader { width: parent.width; active: !!page.now && page.now.kind === "colorLookup"; visible: active; sourceComponent: looks }
        Txt { visible: !!page.now && page.now.kind === "invert"; width: parent.width; wrapMode: Text.Wrap; text: "Inverts all colors. Use the layer's opacity to control the strength."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Txt { visible: !!page.now && !page.offer; width: parent.width; wrapMode: Text.Wrap; text: "This adjustment came with the file. It is preserved and rendered, but can't be edited here."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    function reset() { app.run("layer.setAdjustment", app.rests(offer.set)) }
    Component {
        id: looks
        Column {
            spacing: Theme.px(6)
            Choices {
                columns: 3
                faceH: Theme.px(58)
                face: Component { Glimpse { app: page.app } }
                model: page.lookNames.map(o => ({ text: o.text, id: "layer.newAdjustmentLayer.colorLookup", show: { lut: o.value }, value: o.value }))
                onPicked: (i, m) => page.app.run("layer.setAdjustment", { lut: m.value })
            }
            Choices { list: true; columns: 1; model: [{ text: "Load 3D LUT…", icon: "folder-open" }]; onPicked: page.app.loadLook() }
        }
    }
    readonly property var lookNames: [["warm", "Warm"], ["cool", "Cool"], ["tealOrange", "Teal & Orange"], ["bleachBypass", "Bleach Bypass"], ["fadedFilm", "Faded Film"], ["dayForNight", "Day for Night"], ["monoContrast", "High-Contrast B&W"], ["crossProcess", "Cross Process"], ["none", "none"]].map(o => ({ value: o[0], text: o[1] }))
    Component {
        id: twoColors
        Column {
            readonly property var stops: page.now ? page.now.params.stops || [] : []
            spacing: Theme.px(5)
            Ramp { app: page.app; stops: parent.stops; onChanged: (st, last) => page.app.live("layer.setAdjustment", { stops: st.map(x => [x[0], x[1]]) }, last) }
            SwitchLine { name: "Reverse"; on: page.now ? page.now.params.reverse === true : false; onToggled: (v) => page.app.run("layer.setAdjustment", { reverse: v }) }
        }
    }
    Part {
        icon: "=panelhistogram"
        text: "Light"
        fold: true
        key: "studio-light"
        Loader { width: parent.width; active: parent.visible; sourceComponent: Histogram { app: page.app } }
    }
    Part {
        icon: "=paneladjustments"
        text: "Add Adjustment"
        Choices {
            columns: 3
            faceH: Theme.px(58)
            face: Component { Glimpse { app: page.app } }
            model: page.all.map(a => ({ text: a.text, id: a.id, show: a.show, start: a.start }))
            onPicked: (i, m) => page.app.run(m.id, m.start)
        }
    }
    Part {
        visible: page.app.kind === "pixels" || page.app.kind === "smart"
        icon: "images"
        text: "Match Color"
        Choices { list: true; columns: 1; model: [{ text: "Choose Source Image…", icon: "folder-open", tip: "Matches this layer's luminance and color to the source" }]; onPicked: page.app.choose("open", ["--title", "Choose Source Image", "--accept", "Use as Source", "--filters", page.app.pictures, page.app.here], (p) => page.app.ask("match", { path: p, params: {} })) }
    }
}
