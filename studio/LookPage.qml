import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// How the chosen shapes look: their fills and outlines one over another, and what is done to them.
PanelPage {
    id: page
    required property var app
    readonly property var art: app.art
    readonly property bool some: art.count > 0
    readonly property var all: app.offers.looks || []
    readonly property var stack: some && art.stack ? art.stack : []
    readonly property var fx: some && Array.isArray(art.fx) ? art.fx : []
    readonly property var kinds: [["soft", "Stylize", "=dropshadow"], ["depth", "3D", "cube"], ["shape", "Distort & Transform", "=tooltwirl"], ["bend", "Warp", "=warp"], ["drawn", "Artistic", "=panelbrushes"]]
    Trial { app: page.app }
    Txt {
        visible: !page.some
        width: parent.width; wrapMode: Text.Wrap
        text: "Select an object to edit its fills, strokes and live effects."
        color: Theme.textMuted; font.pixelSize: Theme.fsSmall
    }
    Part {
        visible: page.some && page.app.filter === null
        icon: "=appearance"
        text: "Appearance"
        tools: [
            SmallButton { icon: "=addnewstroke"; tip: "Add New Stroke"; onClicked: rows.add("stroke") },
            SmallButton { icon: "=addnewfill"; tip: "Add New Fill"; onClicked: rows.add("fill") },
            SmallButton { icon: "copy"; tip: "Duplicate Selected Item"; enabled: rows.at >= 0; onClicked: rows.copy() },
            SmallButton { icon: "trash"; tip: "Delete Selected Item"; enabled: rows.at >= 0; onClicked: rows.remove(rows.at) }
        ]
        StackList { id: rows; app: page.app }
        Txt { visible: !page.stack.length; width: parent.width; wrapMode: Text.Wrap; text: page.art.text || page.art.group ? "Add a stroke or fill to paint it over or behind the contents." : "No fill or stroke."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        // what the chosen row is made of
        Offer {
            visible: rows.it !== null
            enabled: rows.it !== null && rows.it.visible !== false
            opacity: enabled ? 1 : 0.4
            app: page.app
            set: (rows.it && rows.it.kind === "stroke" ? [{ key: "weight", name: "Weight", from: 0, to: 200, step: 0.5, rest: 1, unit: " px" }] : []).concat([{ key: "opacity", name: "Opacity", from: 0, to: 100, rest: 100, unit: "%" }, { key: "blend", name: "Blending Mode", kind: "list", rest: "normal", options: Tools.blends }])
            values: rows.it ? ({ weight: rows.it.width, opacity: rows.it.opacity, blend: rows.it.blend }) : ({})
            onChanged: (k, v, last) => rows.put(rows.at, { [k]: v }, last)
        }
        Choices { visible: rows.it !== null && rows.it.kind === "stroke"; list: true; columns: 1; model: [{ text: "Stroke Panel", icon: "caret-right" }]; onPicked: { rows.choose(rows.at); page.app.openPage("stroke") } }
    }
    Repeater {
        model: page.app.filter === null ? page.fx.length : 0
        delegate: Part {
            id: part
            required property int index
            readonly property var e: page.fx[index] || ({ id: "", params: {} })
            readonly property bool seen: e.visible !== false
            readonly property var offer: page.all.find(o => o.id === "fx:" + e.id) || null
            icon: "=addlayerstyle"
            text: offer ? offer.text : String(e.id).split(".").pop().replace(/[A-Z]/g, c => " " + c.toLowerCase())
            tools: [
                SmallButton { icon: part.seen ? "eye" : "eye-slash"; tip: part.seen ? "Hide Effect" : "Show Effect"; onClicked: page.app.vec("effect.setParams", { index: part.index, visible: !part.seen }) },
                SmallButton { icon: "trash"; tip: "Delete"; onClicked: page.app.vec("effect.remove", { index: part.index }) }
            ]
            Offer {
                enabled: part.seen
                opacity: enabled ? 1 : 0.4
                app: page.app
                set: part.offer ? part.offer.set : []
                values: part.e.params
                onChanged: (k, v, last) => page.app.live("vec:effect.setParams", { index: part.index, params: { [k]: v } }, last)
            }
        }
    }
    Repeater {
        model: page.kinds.length
        delegate: Part {
            id: kind
            required property int index
            readonly property var k: page.kinds[index]
            icon: k[2]
            text: k[1]
            fold: index > 0
            key: "studio-look-" + k[0]
            enabled: page.some
            opacity: enabled ? 1 : 0.4
            Choices {
                columns: 3
                face: Component { Sample { app: page.app } }
                faceH: Theme.px(58)
                model: kind.open ? page.all.filter(o => o.group === kind.k[0]).map(o => ({ text: o.text, kind: "fx", name: o.id.slice(3), params: Object.assign(page.app.rests(o.set), o.show), offer: o, on: page.app.filter !== null && page.app.filter.id === o.id })) : []
                onPicked: (i, m) => { page.app.settleFilter(); page.app.tryOut(m.offer, m.params) }
            }
        }
    }
    Part {
        visible: page.some
        icon: "=expandappearance"
        text: "Expand & Clear"
        Acts {
            of: [{ text: "Expand Appearance", tip: "Expands fills, strokes and effects into objects", id: "effect.expandAppearance" }, { text: "Reduce to Basic Appearance", tip: "Keeps a single fill and stroke", id: "appearance.reduceToBasic" }, { text: "Clear Appearance", id: "appearance.clear" }]
            onPicked: (i, m) => page.app.vec(m.id)
        }
    }
}
