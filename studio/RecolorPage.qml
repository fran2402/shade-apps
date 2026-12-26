import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The colors of the whole drawing, or of what is chosen: one changed here is changed wherever it is used.
PanelPage {
    id: page
    required property var app
    property var list: []                   // [{ key, hex, count }], the most used first
    property var goes: []                   // the harmonies of the first: [{ rule, text, colors }]
    readonly property var rules: [["complementary", "Complementary"], ["analogous", "Analogous"], ["triad", "Triadic"], ["splitComplementary", "Split Complementary"], ["tetrad", "Tetradic"], ["pentagram", "Pentagram"], ["monochromatic", "Monochromatic"], ["shades", "Shades"], ["highContrast", "High Contrast"]]
    // read again when the drawing or what is chosen in it is another, but not while a color is dragged
    readonly property string now: app.doc.step + ":" + app.art.count + JSON.stringify(app.art.box || 0) + ":" + (app.layer ? app.layer.id : "")
    property bool held: false
    onNowChanged: later.restart()
    Timer { id: later; interval: 120; onTriggered: if (!page.held) page.look() }
    Component.onCompleted: look()
    function look() {
        app.engine.ask("peek", { id: "recolor.colors" }, (v, e) => {
            const was = list.length ? list[0].hex : "";
            list = e.length ? [] : v.colors.slice().sort((a, b) => b.count - a.count);
            if (list.length && (list[0].hex !== was || !goes.length)) match(list[0].hex);
        });
    }
    function match(hex) {
        const got = [];
        rules.forEach((r, i) => app.engine.ask("peek", { id: "color.harmony", params: { color: hex, rule: r[0] } }, (v, e) => { if (!e.length) got.push({ at: i, text: r[1], colors: v.colors }); if (i === rules.length - 1) goes = got.sort((a, b) => a.at - b.at) }));
    }
    // without a choice it is all of the layer, which has to be said
    function mine(p) { return app.art.count > 0 ? p : Object.assign({ ids: (app.engine.state.objects || []).filter(o => !o.deep).map(o => o.id) }, p) }
    function give(colors) { app.vec("recolor.apply", { map: list.map((c, i) => ({ from: [c.key], to: colors[i % colors.length] })) }) }
    function fewer(n) { app.peek("recolor.reduce", { colors: n }, (v) => app.vec("recolor.apply", { map: v.map })) }
    Trial { app: page.app }
    Part {
        icon: "=panelcolorguide"
        text: page.app.art.count > 0 ? "Selection Colors" : "Layer Colors"
        Txt { visible: !page.list.length; width: parent.width; wrapMode: Text.Wrap; text: "No colors in use."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Grid {
            columns: 6
            spacing: Theme.px(5)
            Repeater {
                model: page.list.length
                delegate: Ink {
                    id: well
                    required property int index
                    readonly property var c: page.list[index] || ({ hex: "", key: "", count: 0 })
                    width: (page.width - Theme.px(25)) / 6 - Theme.px(4); height: Theme.px(30)
                    ink: c.hex
                    tip: c.hex.toUpperCase() + ", used " + c.count + (c.count === 1 ? " time" : " times")
                    Accessible.name: tip
                    onClicked: {
                        const from = c.key;
                        page.app.pickColor(well, c.hex, false, (v, last) => { page.held = !last; page.app.live("vec:recolor.apply", { map: [{ from: [from], to: v }] }, last); if (last) later.restart() });
                    }
                }
            }
        }
        Txt { visible: page.list.length > 0; width: parent.width; wrapMode: Text.Wrap; text: "Click a color to replace it throughout."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        visible: page.list.length > 0
        icon: "=panelcolorguide"
        text: "Color Guide"
        Choices {
            columns: 3
            faceH: Theme.px(26)
            face: Component { Row { readonly property var m: parent && parent.m ? parent.m : ({}); anchors.fill: parent; anchors.margins: 1; Repeater { model: parent.m.colors || []; delegate: Rectangle { required property var modelData; width: parent.width / (parent.m.colors.length || 1); height: parent.height; color: modelData } } } }
            model: page.goes.map(g => ({ text: g.text, colors: g.colors }))
            onPicked: (i, m) => page.give(m.colors)
        }
    }
    // ── sets of colors of one's own, for every drawing
    property var themes: Store.list("studio/themes").map(t => { try { return JSON.parse(t) } catch (e) { return null } }).filter(t => t)
    function keepThemes(l) { themes = l; Store.setValue("studio/themes", l.map(t => JSON.stringify(t))) }
    Part {
        icon: "=panelswatches"
        text: "Color Themes"
        tools: SmallButton { icon: "plus"; tip: "Save Current Colors as Theme"; enabled: page.list.length > 0; onClicked: page.keepThemes(page.themes.concat([{ name: (page.app.doc.name || "Theme").replace(/\.[a-z]+$/i, "") + " " + (page.themes.length + 1), colors: page.list.slice(0, 8).map(c => c.hex) }])) }
        Txt { visible: !page.themes.length; width: parent.width; wrapMode: Text.Wrap; text: "Save color themes and apply them to any artwork."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.themes.length
            delegate: Item {
                id: th
                required property int index
                readonly property var m: page.themes[index] || ({ name: "", colors: [] })
                width: parent.width; height: Theme.px(30)
                Row {
                    id: strip
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - bin.width - Theme.s2; height: Theme.px(24)
                    Repeater { model: th.m.colors.length; delegate: Rectangle { required property int index; width: strip.width / th.m.colors.length; height: strip.height; color: th.m.colors[index] || "transparent" } }
                }
                Rectangle { anchors.fill: strip; color: "transparent"; border.width: hot.containsMouse || go.activeFocus ? Theme.selOutline : 1; border.color: hot.containsMouse || go.activeFocus ? Theme.primary : Theme.hair }
                MouseArea { id: hot; anchors.fill: strip; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: page.list.length > 0; onClicked: page.give(th.m.colors) }
                KeyTarget { id: go; onGo: if (page.list.length) page.give(th.m.colors) }
                Tip { target: hot; text: "Apply Theme" }
                SmallButton { id: bin; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; tip: "Delete Preset"; onClicked: page.keepThemes(page.themes.filter((_, i) => i !== th.index)) }
            }
        }
    }
    // ── inks that are printed as they are, not mixed
    property var swatches: []
    function lookSwatches() { app.engine.ask("peek", { id: "swatch.list" }, (v, e) => swatches = e.length ? [] : v.swatches.filter(s => s.kind === "color" && s.name.charAt(0) !== "[" && !s.tintOf)) }
    Part {
        icon: "drop"
        text: "Spot Colors"
        fold: true
        key: "studio-spots"
        onOpenChanged: if (open) page.lookSwatches()
        Component.onCompleted: if (open) page.lookSwatches()
        tools: SmallButton { icon: "plus"; tip: "New Spot Color from Fill"; enabled: page.app.fill.charAt(0) === "#"; onClicked: { const n = "Spot " + page.app.fill.toUpperCase(); page.app.vec("swatch.new", { name: n, color: page.app.fill, spot: true }, (v) => { page.lookSwatches(); if (page.app.art.count) page.app.vec("paint.setFill", { swatch: v && v.name || n }) }) } }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Spot inks print on their own plate. Convert a color of this artwork to a spot color."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: Math.min(40, page.swatches.length)
            delegate: Item {
                id: sw
                required property int index
                readonly property var m: page.swatches[index] || ({ name: "", spot: false, hex: "" })
                width: parent.width; height: Theme.px(28)
                Rectangle { id: dot; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(18); height: width; radius: Theme.px(3); color: sw.m.hex || "transparent"; border.width: 1; border.color: Theme.hair }
                SwitchLine { x: Theme.px(26); width: parent.width - x; name: sw.m.name; on: sw.m.spot === true; onToggled: (v) => page.app.vec("swatch.setSpot", { name: sw.m.name, spot: v }, () => page.lookSwatches()) }
            }
        }
    }
    Part {
        visible: page.list.length > 0
        icon: "=panelproperties"
        text: "Adjust Colors"
        Acts {
            of: [
                { text: "Saturate", id: "vec:edit.colors.saturate", set: [{ key: "intensity", name: "color", from: -100, to: 100, rest: 30, unit: "%" }] },
                { text: "Color Balance", id: "vec:edit.colors.adjustBalance", set: [{ key: "r", name: "red", from: -100, to: 100, rest: 0, unit: "%" }, { key: "g", name: "green", from: -100, to: 100, rest: 0, unit: "%" }, { key: "b", name: "blue", from: -100, to: 100, rest: 0, unit: "%" }] },
                { text: "Randomize Order", tip: "Redistributes the existing colors", shuffle: true, enabled: page.list.length > 1 },
                { text: "Convert to Grayscale", vec: "edit.colors.toGrayscale" },
                { text: "invert", vec: "edit.colors.invert" },
                { text: "Save to Swatches", tip: "Adds the colors to the document swatches", vec: "swatch.addUsedColors" }
            ]
            onPicked: (i, m) => {
                if (m.shuffle) page.app.peek("recolor.randomize", { map: page.list.map(c => ({ from: [c.key], to: c.hex })), seed: Math.floor(Math.random() * 1e6) }, (v) => page.app.vec("recolor.apply", { map: v.map }));
                else if (m.vec) page.app.vec(m.vec, /^edit/.test(m.vec) ? page.mine({}) : {});
                else page.app.tryOut(m, page.mine(page.app.rests(m.set)));
            }
        }
        Label { visible: page.list.length > 2; name: "Limit Colors" }
        Choices { visible: page.list.length > 2; columns: 5; model: [2, 3, 4, 5, 6].map(n => ({ text: String(n), n: n, enabled: n < page.list.length })); onPicked: (i, m) => page.fewer(m.n) }
    }
    Commands { app: page.app; group: "colors" }
}
