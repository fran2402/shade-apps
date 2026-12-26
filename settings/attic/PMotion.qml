import QtQuick
import Shade
import ShadeSettings

// Animation: Hyprland's animations and the shell's motion, all on one curve ("shade").
Page {
    id: page
    icon: "person-simple-run"
    title: "Animation"
    resetKeys: ["motion"]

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

    Masonry {
        Sec {
            icon: "person-simple-run"; title: "Motion"
            Tog { icon: "play"; title: "Animations"; sub: "off: everything appears at once"; checked: page.animOn; onToggled: (v) => { page.animOn = v; page.applyAnim() } }
            Sld { enabled: page.animOn; icon: "timer"; title: "Duration"; from: 1; to: 10; value: page.speed; format: (v) => Math.round(v) * 100 + " ms"
                onDone: (v) => { page.speed = Math.round(v); page.applyAnim() } }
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
