import QtQuick
import Shade
import ShadeSettings

// Fonts: the font and its size for the shade apps, the shell and the bars, and how fontconfig
// draws text everywhere (a conf.d file of its own).
Page {
    id: page
    icon: "text-aa"
    title: "Fonts"
    resetKeys: ["type."]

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
        else Ui.toast("couldn't write the fontconfig file", true);
    }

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
            Sld { icon: "text-aa"; title: "Text size"; from: 9; to: 18; value: Store.fontSize; format: (v) => Math.round(v) + " px"
                onDone: (v) => { Store.fontSize = Math.round(v); Sys.run(["python3", Sys.home + "/.config/quickshell/shade/scripts/fontsize.py", String(Math.round(v))]) } }
            Sld { icon: "arrows-out-simple"; title: "Interface scale"; from: 80; to: 150; step: 5; value: Store.uiScale * 100; resetTo: 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => Store.uiScale = Math.round(v) / 100 }
        }
        Sec {
            icon: "code"; title: "Text rendering"
            Choice { icon: "square"; title: "Hinting"; current: Cfg.get("type.hinting", "slight"); options: ["none", "slight", "full"]; onPicked: (v) => { Cfg.set("type.hinting", v); page.writeRendering() } }
            Choice { icon: "circle-half"; title: "Antialiasing"; current: Cfg.get("type.smoothing", "grayscale"); options: ["grayscale", "subpixel"]; onPicked: (v) => { Cfg.set("type.smoothing", v); page.writeRendering() } }
        }
    }
}
