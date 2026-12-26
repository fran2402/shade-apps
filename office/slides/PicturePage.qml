import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property bool on: !!app.one && app.one.kind === "image"
    readonly property var p: (on && app.one.picture) || ({})
    readonly property var worn: (on && app.one.worn && app.one.worn.picture) || ({})
    function toneOf(end) { const m = String(worn.tint || "").match(/^accent(\d)(Dark|Light)$/); return m && m[2] === end ? String(app.hues[m[1] - 1]) : "?" }
    function got(k, d) { const v = (p.adjust || {})[k]; return typeof v === "number" ? v : d }      // null: never set
    readonly property bool toned: ["brightness", "contrast"].some(k => got(k, 0) !== 0) || got("saturation", 1) !== 1
    readonly property string tint: { const a = p.adjust || {}; return a.duotone ? page.worn.tint || "" : page.got("brightness", 0) === 0.7 && page.got("contrast", 0) === -0.7 ? "washout" : a.grayscale ? "grayscale" : a.bilevel ? "bw" + Math.round(a.bilevel * 100) : "none" }
    readonly property var cut: p.crop || [0, 0, 0, 0]        // left, top, right, bottom
    Part {
        icon: "image"
        text: page.on ? page.app.one.name : "picture"
        Txt { visible: !page.on; width: parent.width; wrapMode: Text.Wrap; text: "Select a picture on the slide, or insert one. You can also drop one on the window."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { columns: 1; model: [{ text: page.on ? "replace picture…" : "insert picture…" }]; onPicked: page.on ? page.app.choose("open", ["--title", "replace picture"].concat(page.app.pictureArgs), (p) => page.app.go("picture.change", { path: p })) : page.app.choosePicture() }
    }
    Part {
        visible: page.on
        icon: "sliders-horizontal"
        text: "adjustments"
        SlideLine { name: "brightness"; from: -100; to: 100; step: 1; bipolar: true; value: page.got("brightness", 0) * 100; format: (v) => String(Math.round(v)); app: page.app; act: (v) => ["picture.adjust", { brightness: v / 100 }] }
        SlideLine { name: "contrast"; from: -100; to: 100; step: 1; bipolar: true; value: page.got("contrast", 0) * 100; format: (v) => String(Math.round(v)); app: page.app; act: (v) => ["picture.adjust", { contrast: v / 100 }] }
        SlideLine { name: "saturation"; from: 0; to: 400; step: 5; resetTo: 100; value: page.got("saturation", 1) * 100; format: (v) => Math.round(v) + "%"; app: page.app; act: (v) => ["picture.adjust", { saturation: v / 100 }] }
        Choices { columns: 2; faceH: Theme.px(56); model: [{ text: "original", on: !page.toned && !(page.p.adjust || {}).grayscale, p: { reset: true }, draw: ["photo", ""] }, { text: "grayscale", on: (page.p.adjust || {}).grayscale === true, p: { grayscale: true }, draw: ["photo", "", true] }]; onPicked: (i, m) => page.app.go("picture.adjust", m.p) }
    }
    Part {
        visible: page.on
        fold: true
        icon: "=colorbalance"
        text: "recolor"
        Choices { columns: 3; model: [["original", "none"], ["grayscale", "grayscale"], ["sepia", "sepia"], ["washout", "washout"], ["B&W 75%", "bw75"], ["B&W 50%", "bw50"], ["B&W 25%", "bw25"]].map(k => ({ text: k[0], k: k[1], on: page.tint === k[1] })); onPicked: (i, m) => page.app.go("picture.recolor", { preset: m.k }) }
        Label { name: "dark theme colors" }
        Inks { custom: false; colors: page.app.hues.slice(0, 6); current: page.toneOf("Dark"); onPicked: (c) => page.app.go("picture.recolor", { preset: "accent" + (page.app.hues.indexOf(c) + 1) + "Dark" }) }
        Label { name: "light theme colors" }
        Inks { custom: false; colors: page.app.hues.slice(0, 6); current: page.toneOf("Light"); onPicked: (c) => page.app.go("picture.recolor", { preset: "accent" + (page.app.hues.indexOf(c) + 1) + "Light" }) }
        Label { name: "transparent color" }
        Inks { none: "none"; current: page.app.inkOf((page.p.adjust || {}).clearColor); colors: ["#ffffff", "#000000"]; onPicked: (c) => page.app.go("picture.transparentColor", c.length ? { color: c } : { none: true }) }
    }
    Part {
        visible: page.on
        fold: true
        icon: "paint-brush"
        text: "artistic effects"
        Choices { columns: 2; model: [["none", "none"], ["blur", "artisticBlur"], ["pencil", "artisticPencilGrayscale"], ["line drawing", "artisticLineDrawing"], ["film grain", "artisticFilmGrain"], ["cutout", "artisticCutout"], ["glowing edges", "artisticGlowEdges"], ["photocopy", "artisticPhotocopy"]].map(k => ({ text: k[0], k: k[1], on: ((page.p.artistic || {}).effect || "none") === k[1] })); onPicked: (i, m) => page.app.go("picture.artisticEffect", { effect: m.k }) }
    }
    Part {
        visible: page.on
        icon: "crop"
        text: "crop"
        context: "from each side"
        Repeater {
            model: ["left", "right", "top", "bottom"]
            delegate: SlideLine {
                required property var modelData
                required property int index
                name: modelData; app: page.app; from: 0; to: 95; step: 1
                value: page.cut[[0, 2, 1, 3][index]] * 100
                format: (v) => Math.round(v) + "%"
                act: (v) => ["picture.crop", { [modelData]: v / 100 }]
            }
        }
    }
    Part {
        visible: page.on
        icon: "=graphicstyle"
        text: "picture style"
        Choices { columns: 2; faceH: Theme.px(56); model: [["none", "none", ""], ["white frame", "simpleFrameWhite", "thickFrame"], ["shadow", "dropShadowRectangle", "shadow"], ["soft oval", "softEdgeOval", "oval"], ["black frame", "simpleFrameBlack", "blackFrame"], ["soft edges", "softEdgeRectangle", "softEdge"], ["reflected", "reflectedRoundedRectangle", "reflected"], ["metal", "metalFrame", "metal"], ["rotated", "rotatedWhite", "turned"], ["raised", "bevelRectangle", "raised"]].map(k => ({ text: k[0], k: k[1], draw: ["photo", k[2]], on: (page.worn.style || "") === k[1] })); onPicked: (i, m) => page.app.go("picture.style", { style: m.k }) }
        Choices { list: true; columns: 1; model: [{ text: "remove background", icon: "=removebackground", id: "picture.removeBackground" }, { text: "compress picture", icon: "arrows-in-simple", id: "picture.compress" }, { text: "reset picture", icon: "arrow-counter-clockwise", id: "picture.reset" }]; onPicked: (i, m) => page.app.go(m.id) }
    }
}
