import QtQuick
import Shade
import ShadeOffice

// The color of the chosen clip: what the scopes say, ready looks on its own picture, and every
// setting of the grade. The first touch puts the grade on.
PanelPage {
    id: page
    required property var app
    readonly property bool can: app.hasClip && app.clip.video === true
    readonly property var e: can ? Array.from(app.clip.effects).find(f => f.id === "lumetri") || null : null
    readonly property var by: { const o = {}; if (e) for (const q of e.params) o[q.id] = q; return o }
    property var looks: ({ folders: [], presets: [] })
    property var luts: ({ builtin: [], library: [] })
    function readLuts() { app.look("lut.list", {}, (v) => { if (page) page.luts = v }) }
    Component.onCompleted: { app.look("lumetri.presets", {}, (v) => { if (page) page.looks = v }); readLuts() }
    function begin(then) { if (e) { then(e.i); return } const id = app.clip.id; app.run("effects.apply", { clips: [id], effect: "lumetri" }, then ? () => Qt.callLater(() => { if (page.e) then(page.e.i) }) : undefined) }
    function put(id, v, last) { if (e) app.setParam(e.i, id, v, last !== false); else if (last !== false) begin((i) => app.setParam(i, id, v, true)) }
    // before the grade is on, its controls stand at rest
    readonly property var rest: ({ temperature: [-100, 100, 0, "temperature"], tint: [-100, 100, 0], exposure: [-5, 5, 0], contrast: [-100, 100, 0], highlights: [-100, 100, 0], shadows: [-100, 100, 0], whites: [-100, 100, 0], blacks: [-100, 100, 0], saturation: [0, 200, 100], vibrance: [-100, 100, 0], creative_sat: [0, 200, 100], faded_film: [0, 100, 0], sharpen: [-100, 100, 0] })
    function of(id) { const r = rest[id] || [0, 100, 0]; return by[id] || { id: id, name: Theme.cap(id.replace(/_/g, " ")), kind: "number", from: r[0], to: r[1], value: r[2], "default": r[2], moves: false } }
    component Line: ParamLine { property string at; app: page.app; effect: page.e ? page.e.i : 0; keyed: page.e !== null; p: page.of(at); onPut: (v, last) => page.put(at, v, last) }
    component Switch: SmallButton { property string at; readonly property bool lit: !page.by[at] || page.by[at].value !== false; visible: page.e !== null; icon: lit ? "eye" : "eye-slash"; tip: lit ? "disable section" : "enable section"; onClicked: page.put(at, !lit, true) }

    Scope { width: parent.width; app: page.app }
    Item {
        visible: !page.can
        width: parent.width; height: Theme.px(120)
        Txt { anchors.centerIn: parent; width: parent.width - Theme.s4; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "Select a video clip to adjust its color"; color: Theme.textMuted }
    }
    Column {
        visible: page.can
        width: parent.width
        spacing: Theme.s3
        Part {
            icon: "swatches"; text: "looks"; key: "film/looks"; fold: true
            tools: Row {
                SmallButton { visible: page.e !== null; icon: page.e && page.e.on ? "eye" : "eye-slash"; tip: page.e && page.e.on ? "original" : "graded"; onClicked: page.app.run("effects.toggleEnabled", { clip: page.app.clip.id, index: page.e.i }) }
                SmallButton { id: more; icon: "dots-three"; tip: "more"; onClicked: page.app.menuAt(more, 0, height, [
                    { text: "match previous clip", icon: "=colorbalance", run: () => page.begin(() => page.app.run("lumetri.applyMatch", { clip: page.app.clip.id, referenceTime: Math.max(0, Math.round(page.app.clip.s - page.app.fd)) })) },
                    { text: "match another frame…", icon: "clock", run: () => page.app.rename(page.app.tc(page.app.now), (s) => page.begin(() => page.app.run("lumetri.applyMatch", { clip: page.app.clip.id, referenceTimecode: s }))) },
                    { text: "save as preset…", icon: "floppy-disk", enabled: page.e !== null, run: () => page.app.rename("My look", (n) => page.app.run("presets.save", { clip: page.app.clip.id, effects: [page.e.i], name: n }, () => page.app.say("saved as preset " + n, "done"))) },
                    { text: "export as .cube LUT…", icon: "export", enabled: page.e !== null, run: () => page.app.chooseSave("export LUT", "look.cube", ["*.cube"], (f) => page.app.run("lumetri.exportCube", { clip: page.app.clip.id, path: f }, () => page.app.say("saved as " + page.app.fileName(f), "done"))) }, null,
                    { text: "original", icon: "arrow-counter-clockwise", enabled: page.e !== null, run: () => page.app.run("effects.remove", { clip: page.app.clip.id, index: page.e.i }) }]) }
            }
            Grid {
                width: parent.width; columns: 2; spacing: Theme.s2
                Repeater {
                    model: page.looks.presets
                    delegate: Item {
                        id: look
                        required property var modelData
                        width: (parent.width - Theme.s2) / 2; height: Math.round(width * 9 / 16) + Theme.px(22)
                        Accessible.role: Accessible.Button; Accessible.name: modelData.name; Accessible.onPressAction: go()
                        function go() { page.app.run("lumetri.applyPreset", { name: modelData.name, clips: [page.app.clip.id] }) }
                        Sample { width: parent.width; height: Math.round(width * 9 / 16); radius: Theme.px(3); app: page.app; run: "lumetri.applyPreset"; params: ({ name: look.modelData.name }); Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: la.containsMouse ? Theme.selOutline : 1; border.color: la.containsMouse ? Theme.primary : Theme.hair } }
                        Txt { anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: page.app.us(look.modelData.name); font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                        MouseArea { id: la; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: look.go() }
                        KeyTarget { onGo: look.go() }
                        Tip { target: la; text: page.app.us(look.modelData.description || "") }
                    }
                }
            }
        }
        Part {
            icon: "sun"; text: "light"
            tools: Switch { at: "basic_on" }
            Repeater { model: ["exposure", "contrast", "highlights", "shadows", "whites", "blacks"]; delegate: Line { required property var modelData; at: modelData } }
        }
        Part {
            icon: "thermometer"; text: "color"
            Repeater { model: ["temperature", "tint", "saturation", "vibrance"]; delegate: Line { required property var modelData; at: modelData } }
        }
        Part {
            icon: "film-strip"; text: "creative"
            tools: Switch { at: "creative_on" }
            Repeater { model: ["faded_film", "sharpen"]; delegate: Line { required property var modelData; at: modelData } }
            Item {
                width: parent.width; height: Theme.px(30)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Input LUT"; font.pixelSize: Theme.fsSmall }
                LutDrop { onChanged: page.readLuts(); anchors.right: parent.right; width: Theme.px(190); app: page.app; luts: page.luts; input: true; current: nameOf(page.by.input_lut ? page.by.input_lut.value || "" : ""); onUse: (r) => page.begin(() => page.app.run("lumetri.setInputLut", { clip: page.app.clip.id, lut: r })); onFile: (f) => page.begin(() => page.app.run("lumetri.setInputLut", { clip: page.app.clip.id, path: f }, page.readLuts)) }
            }
            Item {
                width: parent.width; height: Theme.px(30)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Creative LUT"; font.pixelSize: Theme.fsSmall }
                LutDrop { onChanged: page.readLuts(); anchors.right: parent.right; width: Theme.px(190); app: page.app; luts: page.luts; current: nameOf(page.by.look_lut ? page.by.look_lut.value || "" : ""); onUse: (r) => page.begin(() => page.app.run("lumetri.setLook", { clip: page.app.clip.id, lut: r })); onFile: (f) => page.begin(() => page.app.run("lumetri.setLook", { clip: page.app.clip.id, path: f }, page.readLuts)) }
            }
            Repeater { model: page.e ? ["look", "look_intensity", "shadow_tint", "highlight_tint"] : []; delegate: Line { required property var modelData; at: modelData } }
        }
        Part {
            id: cv
            icon: "=toolcurve"; text: "curves"
            property int channel: 0
            readonly property var ids: ["curve_luma", "curve_red", "curve_green", "curve_blue"]
            tools: Switch { at: "curves_on" }
            Seg { width: parent.width; fill: true; implicitHeight: Theme.px(28); model: [{ text: "all" }, { text: "red" }, { text: "green" }, { text: "blue" }]; onActivated: (i) => cv.channel = i }
            Curve { ink: [Theme.textPrimary, Theme.red, Theme.green, page.app.terminal[4]][cv.channel]; value: page.by[cv.ids[cv.channel]] ? page.by[cv.ids[cv.channel]].value : [[0, 0], [1, 1]]; onChanged: (v, last) => page.put(cv.ids[cv.channel], v, last) }
        }
        Part {
            id: hv
            icon: "rainbow"; text: "hue and saturation curves"; fold: true; key: "film/hues"
            property int which: 0
            readonly property var kinds: [["hue_vs_sat", "hue vs. saturation"], ["hue_vs_hue", "hue vs. hue"], ["hue_vs_luma", "hue vs. luma"], ["luma_vs_sat", "luma vs. saturation"], ["sat_vs_sat", "saturation vs. saturation"]]
            Drop { anchors.verticalCenter: undefined; width: parent.width; implicitHeight: Theme.px(28); options: hv.kinds.map((k, i) => ({ text: Theme.cap(k[1]), value: i })); current: Theme.cap(hv.kinds[hv.which][1]); onPicked: (i, v) => hv.which = v }
            Curve { around: true; value: page.by[hv.kinds[hv.which][0]] ? page.by[hv.kinds[hv.which][0]].value : []; ground: hv.which < 3 ? (k) => Qt.hsla(Math.min(0.999, k), 0.65, 0.5, 1) : hv.which === 3 ? (k) => Qt.rgba(k, k, k, 1) : (k) => Qt.hsla(Theme.primary.hslHue, k, 0.5, 1); onChanged: (v, last) => page.put(hv.kinds[hv.which][0], v, last) }
        }
        Part {
            icon: "=panelcolorguide"; text: "color wheels"
            tools: Switch { at: "wheels_on" }
            Row {
                width: parent.width
                spacing: Theme.px(6)
                Repeater {
                    model: [["shadows", "wheel_shadows"], ["midtones", "wheel_midtones"], ["highlights", "wheel_highlights"]]
                    delegate: Column {
                        required property var modelData
                        width: (parent.width - Theme.px(12)) / 3
                        spacing: Theme.px(5)
                        Wheel { width: parent.width; name: modelData[0]; value: page.by[modelData[1]] ? page.by[modelData[1]].value : [0, 0]; onChanged: (v, last) => page.put(modelData[1], v, last) }
                        Slide { width: parent.width; bare: true; trackH: Theme.px(14); from: -100; to: 100; bipolar: true; discrete: false; wheel: false; format: () => ""; Accessible.name: modelData[0] + " luminance"; Binding on value { value: page.by[modelData[1] + "_l"] ? page.by[modelData[1] + "_l"].value : 0 } onMoved: (v) => page.put(modelData[1] + "_l", v, false); onDone: (v) => page.put(modelData[1] + "_l", v, true) }
                        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: Theme.cap(modelData[0]); color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
                    }
                }
            }
        }
        Part {
            icon: "eyedropper"; text: "HSL secondary"; fold: true; key: "film/hsl"
            SwitchLine { name: "limit to selected colors"; on: page.by.hsl_on ? page.by.hsl_on.value === true : false; onToggled: (v) => page.put("hsl_on", v, true) }
            Repeater { model: page.e && page.by.hsl_on && page.by.hsl_on.value === true ? Array.from(page.e.params).filter(q => /^hsl_/.test(q.id) && q.id !== "hsl_on").map(q => q.id) : []; delegate: Line { required property var modelData; at: modelData } }
        }
        Part {
            icon: "circle-half"; text: "vignette"; fold: true; key: "film/vignette"
            tools: Switch { at: "vignette_on" }
            Repeater { model: [["vignette_amount", -5, 5, 0], ["vignette_midpoint", 0, 100, 50], ["vignette_roundness", -100, 100, 0], ["vignette_feather", 0, 100, 50]]; delegate: ParamLine { required property var modelData; app: page.app; effect: page.e ? page.e.i : 0; keyed: page.e !== null; name: Theme.cap(modelData[0].slice(9)); p: page.by[modelData[0]] || ({ id: modelData[0], kind: "number", from: modelData[1], to: modelData[2], value: modelData[3], "default": modelData[3], moves: false }); onPut: (v, last) => page.put(modelData[0], v, last) } }
        }
    }
}
