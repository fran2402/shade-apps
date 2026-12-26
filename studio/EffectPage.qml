import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Shadows, glows and outlines of the layer: they follow whatever is on it and can always be changed.
PanelPage {
    id: page
    required property var app
    readonly property var all: app.offers.effects || []
    readonly property var have: app.layer ? app.layer.effects : []
    readonly property var icons: ({ dropShadow: "=dropshadow", outerGlow: "=outerglow", stroke: "=strokeeffect", innerShadow: "=innershadow", innerGlow: "=innerglow", bevelEmboss: "=bevelemboss", colorOverlay: "=coloroverlay", satin: "=satin", gradientOverlay: "=gradientoverlay", patternOverlay: "=patternoverlay" })
    Repeater {
        model: page.have.length
        delegate: Part {
            id: part
            required property int index
            readonly property var e: page.have[index] || ({ key: "", on: false, params: {} })
            readonly property var offer: page.all.find(o => o.key === e.key) || null
            icon: page.icons[e.key] || "=addlayerstyle"
            text: offer ? offer.text : e.kind || ""
            tools: [
                SmallButton { icon: part.e.on ? "eye" : "eye-slash"; tip: part.e.on ? "Hide Effect" : "Show Effect"; onClicked: page.app.ask("effect", { index: part.index, params: { enabled: !part.e.on } }) },
                SmallButton { icon: "trash"; tip: "Delete"; onClicked: page.app.ask("effect", { index: part.index, remove: true }) }
            ]
            Offer {
                enabled: part.e.on
                opacity: enabled ? 1 : 0.4
                app: page.app
                set: part.offer ? part.offer.set : [{ key: "opacity", name: "Opacity", from: 0, to: 100, unit: "%" }]
                values: part.e.params
                onChanged: (k, v, last) => page.app.live("effect:" + part.index, { [k]: v }, last)
            }
        }
    }
    Part {
        id: mixing
        readonly property var a: page.app.layer ? page.app.layer.advanced || null : null
        property int channel: 0
        readonly property var pair: a ? a.blendIf[channel] : [[0, 0, 255, 255], [0, 0, 255, 255]]
        readonly property string id: "layer.layerStyle.blendingOptions"
        visible: a !== null
        icon: "=blendingoptions"
        text: "Blending Options"
        fold: true
        key: "studio-blending"
        // (the four points stay in their order: moving one takes the others with it)
        function range(which, i, v, last) {
            const r = pair[which].slice(); r[i] = v;
            for (let k = i + 1; k < 4; k++) r[k] = Math.max(r[k], r[k - 1]);
            for (let k = i - 1; k >= 0; k--) r[k] = Math.min(r[k], r[k + 1]);
            page.app.live(id, { blendIf: { channel: channel, thisLayer: which ? pair[0] : r, underlying: which ? r : pair[1] } }, last);
        }
        Offer {
            app: page.app
            set: [{ key: "knockout", name: "Knockout", kind: "list", rest: "none", options: [{ text: "None", value: "none" }, { text: "Shallow", value: "shallow" }, { text: "Deep", value: "deep" }] },
                  { key: "blendInteriorEffectsAsGroup", name: "Blend Interior Effects as Group", kind: "switch" }, { key: "blendClippedLayersAsGroup", name: "Blend Clipped Layers as Group", kind: "switch" },
                  { key: "transparencyShapesLayer", name: "Transparency Shapes Layer", kind: "switch" }, { key: "layerMaskHidesEffects", name: "Layer Mask Hides Effects", kind: "switch" }]
            values: mixing.a || ({})
            onChanged: (k, v, last) => page.app.live(mixing.id, { [k]: v }, last)
        }
        Label { name: "Blend If" }
        Drop { width: parent.width; anchors.verticalCenter: undefined; implicitHeight: Theme.px(28); searchable: false; options: ["Gray", "Red", "Green", "Blue"]; current: options[mixing.channel]; Accessible.name: "Blend If channel"; onPicked: (i) => mixing.channel = i }
        Repeater {
            model: 2
            delegate: Column {
                id: side
                required property int index
                width: parent.width
                Label { name: side.index ? "Underlying Layer" : "This Layer" }
                Repeater {
                    model: ["Black", "Black Split", "White Split", "White"]
                    delegate: SlideLine { required property int index; required property string modelData; name: modelData; from: 0; to: 255; step: 1; resetTo: index < 2 ? 0 : 255; value: mixing.pair[side.index][index]; onMoved: (v) => mixing.range(side.index, index, v, false); onDone: (v) => mixing.range(side.index, index, v, true) }
                }
            }
        }
    }
    Part {
        icon: "=addlayerstyle"
        text: "Add Layer Style"
        enabled: page.app.layer !== null
        opacity: enabled ? 1 : 0.4
        Choices {
            columns: 2
            list: true
            model: page.all.map(e => ({ text: e.text, icon: page.icons[e.key], offer: e }))
            onPicked: (i, m) => page.app.run(m.offer.id, page.app.rests(m.offer.set))
        }
        Acts {
            of: [{ text: "Copy Style", enabled: page.have.length > 0, run: () => { page.app.run("layer.layerStyle.copyLayerStyle"); page.app.styleCopied = true } }, { text: "Paste Style", enabled: page.app.styleCopied, run: () => page.app.run("layer.layerStyle.pasteLayerStyle") }, { text: "Clear Style", enabled: page.have.length > 0, run: () => page.app.run("layer.layerStyle.clear") }]
            onPicked: (i, m) => m.run()
        }
    }
    Commands { app: page.app; group: "style"; fold: true }
}
