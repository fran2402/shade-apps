import QtQuick
import Shade
import ShadeSettings

// Text & motion: the font and its size for the shade apps, the shell and the bars, how fontconfig
// draws text everywhere (a conf.d file of its own), and how things move: Hyprland's animations and
// the shell's motion, all on one curve ("shade").
Page {
    id: page
    icon: "text-aa"
    title: "Text & motion"
    resetKeys: ["type.", "motion"]

    readonly property var fonts: Sys.fonts(true)
    readonly property var favorites: [["Maple Mono", "mono · the shade default"], ["JetBrains Mono", "mono"], ["Fira Code", "mono · ligatures"], ["IBM Plex Sans", "sans"],
                                       ["Inter", "sans"], ["Space Grotesk", "sans · display"]].filter(f => fonts.indexOf(f[0]) >= 0 || f[0] === Store.font)
    // fontconfig: hinting and antialiasing for every app started from now on
    function writeRendering() {
        const h = Cfg.get("type.hinting", "slight"), sm = Cfg.get("type.smoothing", "grayscale");
        const conf = '<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n<!-- written by shade settings (Fonts) -->\n<fontconfig>\n  <match target="font">\n'
            + '    <edit name="antialias" mode="assign"><bool>true</bool></edit>\n'
            + '    <edit name="hinting" mode="assign"><bool>' + (h !== "none") + '</bool></edit>\n'
            + '    <edit name="hintstyle" mode="assign"><const>hint' + h + '</const></edit>\n'
            + '    <edit name="rgba" mode="assign"><const>' + (sm === "subpixel" ? "rgb" : "none") + '</const></edit>\n'
            + '    <edit name="lcdfilter" mode="assign"><const>' + (sm === "subpixel" ? "lcddefault" : "lcdnone") + '</const></edit>\n'
            + '  </match>\n</fontconfig>\n';
        if (Sys.write(Sys.home + "/.config/fontconfig/conf.d/70-shade-rendering.conf", conf)) Ui.toast("text rendering saved: apps pick it up when they start");
        else Ui.toast("Could not write the fontconfig file", true);
    }

    function animLine(leaf) { return Hypr.lines("animation").find(a => new RegExp("^\\s*" + leaf + "\\s*,").test(a)) || "" }
    function animField(leaf, i, d) { const f = animLine(leaf).split(",").map(x => x.trim()); return f.length > i && f[i].length ? f[i] : d }
    property bool animOn: true
    property int speed: Number(animField("global", 2, 4))
    property string winStyle: animField("windows", 4, "popin 80%")
    property string wsStyle: animField("workspaces", 1, "1") === "0" ? "none" : animField("workspaces", 4, "slide")
    property string layerStyle: animField("layers", 4, "fade")
    // the curve every animation uses ("shade"); Hyprland's own default to start with
    readonly property var curve0: (Hypr.lines("bezier").find(b => /^\s*shade\s*,/.test(b)) || "shade, 0, 0.75, 0.15, 1").split(",").slice(1).map(Number)
    property real cx1: curve0[0]
    property real cy1: curve0[1]
    property real cx2: curve0[2]
    property real cy2: curve0[3]
    readonly property var presets: [
        { text: "default", c: [0, 0.75, 0.15, 1] }, { text: "smooth", c: [0.22, 1, 0.36, 1] },
        { text: "snappy", c: [0.05, 0.9, 0.1, 1.05] }, { text: "springy", c: [0.34, 1.56, 0.64, 1] },
        { text: "linear", c: [0, 0, 1, 1] }]
    readonly property int preset: presets.findIndex(p => p.c[0] === cx1 && p.c[1] === cy1 && p.c[2] === cx2 && p.c[3] === cy2)

    function setCurve(c) { cx1 = c[0]; cy1 = c[1]; cx2 = c[2]; cy2 = c[3]; applyAnim() }
    function applyAnim() {
        const on = animOn ? 1 : 0, sp = Math.round(speed), quick = Math.max(1, Math.round(speed / 2));
        Ui.curve("shade", [cx1, cy1, cx2, cy2]);
        const keep = Hypr.lines("animation").filter(a => /^\s*borderangle\s*,/.test(a));
        Ui.hlines("animation", keep.concat([
            "global, " + on + ", " + sp + ", shade",
            "windows, " + on + ", " + sp + ", shade, " + winStyle,
            "windowsOut, " + on + ", " + sp + ", shade, " + winStyle,
            "fade, " + on + ", " + sp + ", shade",
            "border, " + on + ", " + sp + ", shade",
            wsStyle === "none" ? "workspaces, 0" : "workspaces, " + on + ", " + sp + ", shade, " + wsStyle,
            "layers, " + on + ", " + quick + ", shade, " + layerStyle,
            "layersOut, " + on + ", " + quick + ", shade, " + layerStyle
        ]));
        Ui.hset("animations:enabled", animOn);
        // the shell's own motion follows: off, fast (≤ 400 ms) or smooth
        Cfg.set("motion", !animOn ? "off" : sp <= 4 ? "fast" : "smooth");
    }
    Component.onCompleted: Hypr.get("animations:enabled", v => { if (v !== undefined) page.animOn = !!v })

    // the font itself, big, then the sizes it is read at (yours marked)
    Rectangle {
        id: spec
        readonly property bool wideSpec: width >= Theme.px(640)
        width: parent.width
        height: (wideSpec ? Math.max(big.height, ladder.height) : big.height + Theme.s4 + ladder.height) + Theme.px(44)
        radius: Theme.rounding; color: Theme.soft(Theme.textPrimary, 0.03)
        border.width: 1; border.color: Theme.line
        Column {
            id: big
            x: Theme.px(22); y: Theme.px(22)
            width: spec.wideSpec ? Theme.px(220) : spec.width - Theme.px(44)
            spacing: Theme.px(2)
            Txt { text: "Aa"; font.pixelSize: Theme.px(112); font.weight: Theme.wHeavy; color: Theme.textPrimary; lineHeight: 0.92 }
            Txt { width: parent.width; elide: Text.ElideRight; text: Store.font; font.pixelSize: Theme.fs(15); font.weight: Theme.wHeavy; color: Theme.primary }
            Txt { width: parent.width; elide: Text.ElideRight; text: (page.favorites.find(f => f[0] === Store.font) || [0, "installed font"])[1]; font.pixelSize: Theme.fsCaption; color: Theme.textFaint }
        }
        Rectangle { visible: spec.wideSpec; x: big.x + big.width + Theme.px(20); y: Theme.px(22); width: 1; height: spec.height - Theme.px(44); color: Theme.line }
        Column {
            id: ladder
            x: spec.wideSpec ? big.x + big.width + Theme.px(41) : big.x
            y: spec.wideSpec ? Theme.px(22) : big.y + big.height + Theme.s4
            width: spec.width - x - Theme.px(22)
            spacing: Theme.px(6)
            Txt { width: parent.width; elide: Text.ElideRight; text: "ABCDEFGHIJKLM abcdefghijklm 0123456789 čćšđž → ≠ ≥ λ"; color: Theme.textBody; font.pixelSize: Theme.fs(13) }
            Item { width: 1; height: Theme.px(4) }
            Repeater {
                model: [9, 11, Store.fontSize, 14, 18, 24].filter((v, i, a) => a.indexOf(v) === i).sort((a, b) => a - b)
                Row {
                    id: rung
                    required property int modelData
                    readonly property bool yours: modelData === Store.fontSize
                    spacing: Theme.px(14)
                    Txt { width: Theme.px(64); text: rung.modelData + (rung.yours ? " · yours" : ""); font.pixelSize: Theme.fsCaption; color: rung.yours ? Theme.primary : Theme.textFaint; anchors.baseline: smp.baseline }
                    Txt { id: smp; width: ladder.width - Theme.px(78); elide: Text.ElideRight; text: "The halo model, every tracer of 21 cm light"; font.pixelSize: rung.modelData
                          color: rung.yours ? Theme.textPrimary : Theme.textBody; font.weight: rung.yours ? Theme.wStrong : Theme.wBody }
                }
            }
        }
    }

    Masonry {
        Sec {
            icon: "text-aa"; title: "Typeface"; note: "apps, the shell and the bars"
            Cards {
                cols: width < Theme.px(420) ? 2 : 3
                model: page.favorites.map(f => ({ n: f[0], sub: f[1], font: f[0], on: Store.font === f[0] }))
                onPicked: (i) => { Store.font = page.favorites[i][0]; Ui.toast("font: " + Store.font + " (open shade apps pick it up when reopened)") }
            }
            Box { icon: "text-t"; title: "Other font"
                Drop { width: Theme.px(190); options: page.fonts; current: Store.font
                    onPicked: (i, v) => { Store.font = v; Ui.toast("font: " + v + " (open shade apps pick it up when reopened)") } } }
        }
        Sec {
            icon: "text-aa"; title: "Size"
            PickRow { text: "Text size"; values: [9, 10, 11, 12, 13, 14, 15, 16, 17, 18]; value: Store.fontSize; format: (v) => v + " px"
                stageH: Theme.px(52)
                glyph: Component { Txt { text: "Aa"; font.pixelSize: parent.v; font.weight: parent.here ? Theme.wHeavy : Theme.wBody
                                         color: parent.here ? Theme.textPrimary : Theme.textMuted } }
                onPicked: (v) => { Store.fontSize = v; Sys.run(["python3", Sys.home + "/.config/quickshell/shade/scripts/fontsize.py", String(v)]) } }
            Sld { icon: "arrows-out-simple"; title: "Interface scale"; from: 80; to: 150; step: 5; value: Store.uiScale * 100; resetTo: 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => Store.uiScale = Math.round(v) / 100 }
        }
        Sec {
            icon: "code"; title: "Text rendering"
            Choice { icon: "square"; title: "Hinting"; current: Cfg.get("type.hinting", "slight"); options: ["none", "slight", "full"]; onPicked: (v) => { Cfg.set("type.hinting", v); page.writeRendering() } }
            Choice { icon: "circle-half"; title: "Antialiasing"; current: Cfg.get("type.smoothing", "grayscale"); options: ["grayscale", "subpixel"]; onPicked: (v) => { Cfg.set("type.smoothing", v); page.writeRendering() } }
        }
        Sec {
            icon: "person-simple-run"; title: "Motion"
            Tog { icon: "play"; title: "Animations"; sub: "off: everything appears at once"; checked: page.animOn; onToggled: (v) => { page.animOn = v; page.applyAnim() } }
            DurationLane { enabled: page.animOn; text: "Duration"; value: page.speed; curve: [page.cx1, page.cy1, page.cx2, page.cy2]
                onDone: (v) => { page.speed = v; page.applyAnim() } }
            Choice { enabled: page.animOn; opacity: enabled ? 1 : 0.45; icon: "app-window"; title: "Windows open"; stacked: true; current: page.winStyle
                options: [{ n: "slide", v: "slide" }, { n: "pop in", v: "popin 80%" }, { n: "genie", v: "gnomed" }, { n: "fade", v: "fade" }]
                onPicked: (v) => { page.winStyle = v; page.applyAnim() } }
            Choice { enabled: page.animOn; opacity: enabled ? 1 : 0.45; icon: "arrows-left-right"; title: "Workspaces switch"; stacked: true; current: page.wsStyle
                options: [{ n: "slide", v: "slide" }, { n: "slide up", v: "slidevert" }, { n: "fade", v: "fade" }, { n: "none", v: "none" }]
                onPicked: (v) => { page.wsStyle = v; page.applyAnim() } }
            Choice { enabled: page.animOn; opacity: enabled ? 1 : 0.45; icon: "stack"; title: "Popups and panels"; stacked: true; current: page.layerStyle
                options: [{ n: "fade", v: "fade" }, { n: "slide", v: "slide" }, { n: "pop in", v: "popin 90%" }]
                onPicked: (v) => { page.layerStyle = v; page.applyAnim() } }
            Tog { icon: "sun-dim"; title: "Reduce motion"; sub: "fades only, nothing moves"; checked: Cfg.get("motion", "smooth") === "reduce"
                onToggled: (v) => {
                    if (v) {
                        // remember the styles, to put them back when it goes off again
                        Cfg.set("motion.styles", [page.winStyle, page.wsStyle, page.layerStyle]);
                        page.winStyle = "fade"; page.wsStyle = "fade"; page.layerStyle = "fade"; page.applyAnim(); Cfg.set("motion", "reduce");
                    } else {
                        const st = Cfg.get("motion.styles", ["popin 80%", "slide", "fade"]);
                        page.winStyle = st[0]; page.wsStyle = st[1]; page.layerStyle = st[2]; page.applyAnim();
                    } } }
        }
        Sec {
            icon: "arrows-clockwise"; title: "Easing"; note: page.preset >= 0 ? page.presets[page.preset].text : "custom"
            enabled: page.animOn; opacity: enabled ? 1 : 0.45
            Opts { width: parent.width; fill: true; current: page.preset >= 0 ? page.presets[page.preset].text : ""
                options: page.presets.map(p => p.text); onPicked: (v) => page.setCurve(page.presets.find(p => p.text === v).c) }
            CurveEdit { width: parent.width
                x1: page.cx1; y1: page.cy1; x2: page.cx2; y2: page.cy2
                onEdited: (a, b, c, d) => { page.cx1 = a; page.cy1 = b; page.cx2 = c; page.cy2 = d; page.applyAnim() } }
            Txt { width: parent.width; wrapMode: Text.WordWrap; text: "Drag the two handles · " + [page.cx1, page.cy1, page.cx2, page.cy2].map(v => (+v).toFixed(2)).join(", "); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        }
    }
    HyprNote {}
}
