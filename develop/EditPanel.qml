import QtQuick
import Shade
import ShadeDevelop

// Every adjustment of the whole photo, from the broad ones down.
Column {
    id: e
    required property var app
    required property var develop
    readonly property var o: develop.options
    readonly property var t: develop.touched
    readonly property bool bw: o.bw === true
    spacing: 0

    function merge(settings, label) { develop.run("develop.merge", { settings: settings, label: label }) }
    // a slider of the engine's
    component A: Adjust { width: e.width; develop: e.develop }
    component F: Fold { width: e.width; develop: e.develop }
    component Sub: Txt {
        leftPadding: Theme.px(6); topPadding: Theme.s2; bottomPadding: Theme.px(2)
        color: Theme.textFaint; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
    }
    // on the photo: click or drag there
    component Pick: IconButton {
        property string what
        compact: true
        checked: e.app.pick === what
        onClicked: e.app.pick = checked ? "" : what
    }

    // kelvin on the track: 2000 to 7000 over the left half, then ever wider steps up to 50000
    readonly property real knee: 1000
    readonly property real span: Math.log(1 + 43000 / knee)
    function kPlace(k) { return k <= 7000 ? 0.5 * (k - 2000) / 5000 : 0.5 + 0.5 * Math.log(1 + (k - 7000) / knee) / span }
    function kAt(p) { return p <= 0.5 ? 2000 + 10000 * p : 7000 + knee * (Math.exp((p - 0.5) * 2 * span) - 1) }

    // ── how it is read: the profile, colour or black and white
    PickRow {
        readonly property var all: e.develop.lists.profiles || []
        width: e.width
        name: "profile"
        options: all.map(p => ({ text: p.name, value: p.id }))
        current: { const p = all.find(q => q.id === e.o.profile); return p ? p.name : "" }
        onPicked: (i, v) => e.develop.run("develop.profile", { id: v })
        Button {
            compact: true; text: "B&W"; checked: e.bw; tip: "black & white (V)"
            onClicked: e.develop.run("develop.treatment", { bw: !e.bw })
        }
    }
    A { control: "profile.amount"; name: "amount"; group: "profile"; unit: " %"; visible: e.o.profile !== "lc.color" && e.o.profile !== undefined }
    Item { width: 1; height: Theme.s1 }

    F {
        key: "light"; icon: "sun"; text: "light"; startOpen: true
        sections: ["light"]; eye: "light"; changed: e.t.light === true
        head: Button { compact: true; icon: "magic-wand"; text: "auto"; tip: "auto adjust (Ctrl+U)"; onClicked: e.develop.run("develop.auto") }
        body: Column {
            Repeater {
                model: ["exposure", "contrast", "highlights", "shadows", "whites", "blacks"]
                delegate: A { required property string modelData; control: "light." + modelData; name: modelData }
            }
        }
    }
    F {
        key: "colour"; icon: "thermometer-simple"; text: "color"; startOpen: true
        sections: ["color"]; eye: "color"; changed: e.t.color === true || e.o.wb !== "asShot"
        body: Column {
            PickRow {
                readonly property var modes: [["asShot", "as shot"], ["auto", "auto"]].concat(e.develop.raw
                    ? [["daylight", "daylight"], ["cloudy", "cloudy"], ["shade", "shade"], ["tungsten", "tungsten"], ["fluorescent", "fluorescent"], ["flash", "flash"]] : [])
                width: e.width
                name: "white balance"
                options: modes.map(m => ({ text: Theme.cap(m[1]), value: m[0] }))
                current: { const m = modes.find(q => q[0] === e.o.wb); return m ? Theme.cap(m[1]) : "Custom" }
                onPicked: (i, v) => e.develop.run("develop.wb", { mode: v })
                Pick { what: "wb"; icon: "eyedropper"; tip: "pick a neutral gray (W)" }
            }
            A {
                control: "wb.temp"; name: "temperature"
                from: e.develop.raw ? 0 : -100; to: e.develop.raw ? 1 : 100; step: e.develop.raw ? 0.002 : 1
                decimals: 0
                bipolar: !e.develop.raw
                rest: e.develop.raw ? e.develop.shotTemp : 0
                place: e.develop.raw ? e.kPlace : (v) => v
                valueAt: e.develop.raw ? (p) => Math.round(e.kAt(p) / 10) * 10 : (p) => p
                format: e.develop.raw ? (v) => Math.round(v) + "K" : (v) => (v > 0 ? "+" : "") + Math.round(v)
            }
            A {
                control: "wb.tint"; name: "tint"
                from: e.develop.raw ? -150 : -100; to: e.develop.raw ? 150 : 100
                rest: e.develop.raw ? e.develop.shotTint : 0
            }
            A { control: "color.vibrance"; name: "vibrance"; enabled: !e.bw }
            A { control: "color.saturation"; name: "saturation"; enabled: !e.bw }
        }
    }
    F {
        key: "effects"; icon: "sparkle"; text: "presence"; startOpen: true
        sections: ["effects"]; eye: "effects"; changed: e.t.effects === true
        body: Column {
            A { control: "effects.texture"; name: "texture" }
            A { control: "effects.clarity"; name: "clarity" }
            A { control: "effects.dehaze"; name: "dehaze" }
        }
    }
    F {
        key: "curve"; icon: "=toolcurve"; text: "tone curve"
        sections: ["curve"]
        changed: e.t.curve === true || ["master", "red", "green", "blue"].some(c => (e.develop.curves[c] || []).length > 0)
        head: Pick { what: "curve"; icon: "target"; tip: "targeted adjustment: drag on the photo" }
        body: ToneCurve { width: e.width; develop: e.develop }
    }
    F {
        key: "mixer"; icon: e.bw ? "=converttograyscale" : "=colorbalance"; text: e.bw ? "B&W mixer" : "color mixer"
        sections: [e.bw ? "bwMix" : "mixer"]; changed: e.bw ? e.t.bw === true : e.t.mixer === true
        head: Row {
            Button { compact: true; visible: e.bw; icon: "magic-wand"; text: "auto"; onClicked: e.develop.run("develop.autoBwMix") }
            Pick { what: e.bw ? "lum" : "hue"; checked: ["hue", "sat", "lum"].indexOf(e.app.pick) >= 0; icon: "target"; tip: "targeted adjustment: drag on the photo" }
        }
        body: Mixer { width: e.width; app: e.app; develop: e.develop }
    }
    F {
        id: pc
        key: "point"; icon: "eyedropper"; text: "point color"
        sections: ["pointColor"]; changed: !empty
        empty: e.develop.pointColors.length === 0
        // the first color picked opens it
        Connections { target: e.app; function onPointPicked() { pc.flip(true) } }
        head: Pick { what: "point"; icon: "eyedropper"; tip: "pick a color" }
        body: Column {
            id: points
            property int at: Math.max(0, e.develop.pointColors.length - 1)
            readonly property int n: e.develop.pointColors.length
            onNChanged: at = Math.max(0, n - 1)
            Flow {
                width: e.width
                leftPadding: Theme.px(6)
                spacing: Theme.s2
                Repeater {
                    model: e.develop.pointColors
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        // (OKLCh as HSL is near enough for a swatch)
                        color: Qt.hsla((((modelData[2] - 25) % 360 + 360) % 360) / 360, Math.min(1, modelData[1] * 4), Math.max(0.12, Math.min(0.9, modelData[0] * 0.85)), 1)
                        width: Theme.px(28); height: width; radius: Theme.rControl
                        border.width: index === points.at ? Theme.selOutline : 1
                        border.color: index === points.at ? Theme.primary : Theme.line
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: points.at = index }
                    }
                }
                IconButton { compact: true; icon: "trash"; tip: "delete color"; onClicked: e.develop.run("pointColor.delete", { index: points.at }) }
            }
            Repeater {
                model: points.n > 0 ? [["hueShift", "hue", -100], ["satShift", "saturation", -100], ["lumShift", "luminance", -100], ["variance", "variance", -100], ["range", "range", 0]] : []
                delegate: A {
                    required property var modelData
                    control: "pointColor." + points.at + "." + modelData[0]
                    group: "point color"
                    name: modelData[1]; from: modelData[2]; to: 100
                    rest: modelData[0] === "range" ? 50 : 0
                }
            }
        }
    }
    F {
        key: "grading"; icon: "=panelcolorguide"; text: "color grading"
        sections: ["grading"]; changed: e.t.grading === true
        body: Grading { width: e.width; develop: e.develop }
    }
    F {
        key: "detail"; icon: "=toolsharpen"; text: "detail"
        sections: ["detail"]; eye: "detail"; changed: e.t.detail === true
        head: IconButton { compact: true; icon: "magnifying-glass-plus"; checked: e.app.zoomed; tip: "zoom to 100% (Z)"; onClicked: e.app.toggleZoom() }
        body: Column {
            Sub { text: "Sharpening" }
            A { control: "detail.sharpenAmount"; name: "amount"; group: "sharpening" }
            A { control: "detail.sharpenRadius"; name: "radius"; group: "sharpening" }
            A { control: "detail.sharpenDetail"; name: "detail"; group: "sharpening" }
            A { control: "detail.sharpenMasking"; name: "masking"; group: "sharpening" }
            Sub { text: "Noise reduction" }
            A { control: "detail.nrLuminance"; name: "luminance"; group: "noise" }
            A { control: "detail.nrDetail"; name: "detail"; group: "noise"; enabled: e.develop.now["detail.nrLuminance"] > 0 }
            A { control: "detail.nrContrast"; name: "contrast"; group: "noise"; enabled: e.develop.now["detail.nrLuminance"] > 0 }
            A { control: "detail.nrColor"; name: "color"; group: "noise" }
            A { control: "detail.nrColorDetail"; name: "detail"; group: "color noise"; enabled: e.develop.now["detail.nrColor"] > 0 }
            A { control: "detail.nrColorSmoothness"; name: "smoothness"; group: "color noise"; enabled: e.develop.now["detail.nrColor"] > 0 }
        }
    }
    F {
        key: "vignette"; icon: "aperture"; text: "vignette & grain"
        sections: ["vignette", "grain"]; changed: e.t.vignette === true || e.t.grain === true
        body: Column {
            id: vg
            readonly property var styles: [["highlightPriority", "highlight priority"], ["colorPriority", "color priority"], ["paintOverlay", "paint overlay"]]
            readonly property bool v: Math.abs(e.develop.now["vignette.amount"] || 0) > 0
            readonly property bool g: e.develop.now["grain.amount"] > 0
            A { control: "vignette.amount"; name: "vignette" }
            PickRow {
                width: e.width; visible: vg.v; name: "style"
                options: vg.styles.map(s => ({ text: Theme.cap(s[1]), value: s[0] }))
                current: { const s = vg.styles.find(q => q[0] === e.o.vignetteStyle); return s ? Theme.cap(s[1]) : "" }
                onPicked: (i, v) => e.merge({ vignette: { style: v } }, "Vignette style")
            }
            A { visible: vg.v; control: "vignette.midpoint"; name: "midpoint"; group: "vignette" }
            A { visible: vg.v; control: "vignette.roundness"; name: "roundness"; group: "vignette" }
            A { visible: vg.v; control: "vignette.feather"; name: "feather"; group: "vignette" }
            A { visible: vg.v; control: "vignette.highlights"; name: "highlights"; group: "vignette" }
            A { control: "grain.amount"; name: "grain" }
            A { visible: vg.g; control: "grain.size"; name: "size"; group: "grain" }
            A { visible: vg.g; control: "grain.roughness"; name: "roughness"; group: "grain" }
        }
    }
    F {
        key: "optics"; icon: "camera"; text: "lens corrections"
        sections: ["optics"]; eye: "optics"; changed: e.t.optics === true || e.o.removeCa === true || e.o.lensProfile === true
        body: Column {
            SwitchRow { width: e.width; name: "remove chromatic aberration"; on: e.o.removeCa === true; onToggled: (v) => e.merge({ optics: { remove_ca: v } }, "Remove chromatic aberration") }
            SwitchRow { width: e.width; name: "lens profile"; on: e.o.lensProfile === true; onToggled: (v) => e.merge({ optics: { lens_profile: v } }, "Lens profile") }
            Note {
                visible: e.o.lensProfile === true && e.develop.info.lensData !== true
                x: Theme.px(6)
                text: "No lens data in this file. Use the manual controls below."
            }
            A { visible: e.o.lensProfile === true && e.develop.info.lensData === true; control: "optics.profileDistortion"; name: "distortion"; group: "lens profile" }
            A { visible: e.o.lensProfile === true && e.develop.info.lensData === true; control: "optics.profileVignetting"; name: "vignetting"; group: "lens profile" }
            Sub { text: "Manual" }
            A { control: "optics.distortion"; name: "distortion" }
            A { control: "optics.vignetting"; name: "vignetting" }
            A { control: "optics.vignettingMidpoint"; name: "midpoint"; group: "vignetting"; enabled: Math.abs(e.develop.now["optics.vignetting"] || 0) > 0 }
            A { control: "optics.defringePurple"; name: "purple fringe" }
            A { control: "optics.defringeGreen"; name: "green fringe" }
        }
    }
    F {
        key: "blur"; icon: "=focusarea"; text: "lens blur"
        sections: ["lensBlur"]; changed: e.o.lensBlur === true
        body: Column {
            id: lb
            readonly property var shapes: [["auto", "subject"], ["round", "circle"], ["wide", "wide oval"], ["tall", "tall oval"]]
            SwitchRow {
                width: e.width; name: "blur background"; on: e.o.lensBlur === true
                onToggled: (v) => e.merge({ lens_blur: v && !(e.develop.now["lensBlur.amount"] > 0) ? { enabled: true, amount: 50 } : { enabled: v } }, "Lens blur")
            }
            Column {
                visible: e.o.lensBlur === true
                PickRow {
                    width: e.width; name: "focus area"
                    options: lb.shapes.map(s => ({ text: Theme.cap(s[1]), value: s[0] }))
                    current: { const s = lb.shapes.find(q => q[0] === e.o.blurShape); return s ? Theme.cap(s[1]) : "" }
                    onPicked: (i, v) => e.merge({ lens_blur: { shape: v } }, "Lens blur")
                }
                A { control: "lensBlur.amount"; name: "amount"; group: "blur" }
                A { control: "lensBlur.boost"; name: "boost"; group: "blur" }
                A { control: "lensBlur.transition"; name: "transition"; group: "blur" }
            }
        }
    }
    F {
        key: "calibration"; icon: "faders"; text: "calibration"
        sections: ["calibration", "channelMixer"]; eye: "calibration"; changed: e.t.calibration === true || e.t.channelMixer === true
        body: Column {
            id: cal
            property int out: 0
            readonly property var outs: ["red", "green", "blue"]
            A { control: "calibration.shadowsTint"; name: "shadow tint" }
            Repeater {
                model: [["redHue", "red hue"], ["redSat", "red saturation"], ["greenHue", "green hue"], ["greenSat", "green saturation"], ["blueHue", "blue hue"], ["blueSat", "blue saturation"]]
                delegate: A { required property var modelData; control: "calibration." + modelData[0]; name: modelData[1] }
            }
            Sub { text: "Channel mixer output" }
            Seg {
                width: e.width; height: Theme.controlSm; fill: true
                model: cal.outs.map(o => ({ text: o }))
                onActivated: (i) => cal.out = i
            }
            Repeater {
                model: cal.outs
                delegate: A { required property string modelData; group: cal.outs[cal.out] + " output:"; control: "channelMixer." + cal.outs[cal.out] + "." + modelData; name: modelData }
            }
        }
    }
    F {
        key: "negative"; icon: "film-strip"; text: "film negative"
        sections: ["negative"]; changed: e.o.negative === true
        body: Column {
            SwitchRow { width: e.width; name: "convert negative"; on: e.o.negative === true; onToggled: (v) => e.develop.run("develop.negative", { on: v }) }
            Column {
                visible: e.o.negative === true
                Repeater {
                    model: [["exposure", "exposure"], ["brightness", "brightness"], ["contrast", "contrast"], ["highlights", "highlights"], ["shadows", "shadows"], ["whites", "whites"],
                            ["blacks", "blacks"], ["temp", "temperature"], ["tint", "tint"], ["saturation", "saturation"], ["fade", "fade"], ["glow", "glow"]]
                    delegate: A { required property var modelData; group: "negative"; control: "negative." + modelData[0]; name: modelData[1] }
                }
            }
        }
    }
}
