import QtQuick
import Shade
import ShadeSettings

// Monitors from hyprctl: drag to arrange, then resolution, refresh, scale, orientation (each a
// `monitor =` line, live and kept); brightness (brightnessctl) and night light (hyprsunset).
Page {
    id: page
    icon: "monitor"
    title: "Displays"
    resetKeys: ["night.", "display."]

    property var mons: []
    property int sel: 0
    readonly property var m: mons[sel] || null
    property int bright: -1
    property bool night: false
    property int vrr: 0

    function load() {
        Hypr.json("monitors all", function (list) {
            if (!list) return;
            page.mons = list.filter(x => !x.disabled);
            const f = page.mons.findIndex(x => x.focused);
            if (page.sel >= page.mons.length) page.sel = Math.max(0, f);
        });
        Hypr.get("misc:vrr", v => { if (v !== undefined) page.vrr = v });
        Sys.run(["brightnessctl", "-m"], function (code, out) {
            if (code === 0) page.bright = parseInt(out.split("\n")[0].split(",")[3]);
        });
        Sys.run(["pgrep", "-x", "hyprsunset"], function (code) { page.night = code === 0 });
    }
    Component.onCompleted: load()

    // logical size (what the layout uses): pixels / scale, swapped when turned 90°
    function lw(x) { return (x.transform % 2 ? x.height : x.width) / x.scale }
    function lh(x) { return (x.transform % 2 ? x.width : x.height) / x.scale }
    function line(x) {
        return x.name + ", " + x.width + "x" + x.height + "@" + Number(x.refreshRate).toFixed(2) + ", "
             + Math.round(x.x) + "x" + Math.round(x.y) + ", " + x.scale + (x.transform ? ", transform, " + x.transform : "")
             + (x.bitdepth === 10 ? ", bitdepth, 10" : "") + (x.cm && x.cm !== "srgb" ? ", cm, " + x.cm : "");
    }
    function apply(i, changes) {
        const x = Object.assign({}, mons[i], changes);
        const list = mons.slice();
        list[i] = x;
        mons = list;
        Hypr.replaceLine("monitor", x.name + ",", line(x));
        Ui.toast(x.name + ": " + x.width + "×" + x.height + " @ " + Math.round(x.refreshRate) + " Hz, scale " + x.scale);
    }
    readonly property var modes: {
        if (!m) return [];
        const out = {};
        for (const s of (m.availableModes || [])) {
            const r = s.match(/(\d+)x(\d+)@([\d.]+)Hz/);
            if (!r) continue;
            const k = r[1] + "x" + r[2];
            (out[k] = out[k] || []).push(parseFloat(r[3]));
        }
        return out;
    }
    readonly property var resolutions: Object.keys(modes).sort((a, b) => b.split("x")[0] * b.split("x")[1] - a.split("x")[0] * a.split("x")[1])
    function bits(x) { return x.bitdepth || (/2101010/.test(x.currentFormat || "") ? 10 : 8) }
    function inches(x) { return x.physicalWidth > 0 ? Math.sqrt(x.physicalWidth * x.physicalWidth + x.physicalHeight * x.physicalHeight) / 25.4 : 0 }
    readonly property var rates: m ? (modes[m.width + "x" + m.height] || [m.refreshRate]).slice().sort((a, b) => b - a).slice(0, 4) : []

    readonly property string sched: Cfg.get("night.schedule", "manual")
    function nightOn(v) {
        page.night = v;
        Sys.run(["pkill", "-x", "hyprsunset"], function () { if (v) Sys.detach(["hyprsunset", "-t", String(Cfg.get("night.temp", 4000))]); });
    }
    function kelvin(k) { const t = (k - 2500) / 4000; return Qt.rgba(1, 0.62 + 0.33 * t, 0.36 + 0.6 * t, 1) }
    Masonry {
        Sec {
            icon: "monitor"; title: "Arrangement"; note: page.mons.length > 1 ? "drag to arrange; click to set one up" : "click a display to set it up"
            Rectangle {
                id: stage
                width: parent.width; height: Theme.px(220); radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.18); clip: true
                readonly property var box: {
                    let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
                    for (const x of page.mons) { x0 = Math.min(x0, x.x); y0 = Math.min(y0, x.y); x1 = Math.max(x1, x.x + page.lw(x)); y1 = Math.max(y1, x.y + page.lh(x)); }
                    if (!page.mons.length) return { x0: 0, y0: 0, k: 1, ox: 0, oy: 0 };
                    const k = Math.min((width - Theme.px(60)) / (x1 - x0), (height - Theme.px(50)) / (y1 - y0));
                    return { x0: x0, y0: y0, k: k, ox: (width - (x1 - x0) * k) / 2, oy: (height - (y1 - y0) * k) / 2 };
                }
                Repeater {
                    model: page.mons
                    delegate: Rectangle {
                        id: mr
                        required property var modelData
                        required property int index
                        readonly property bool on: index === page.sel
                        x: stage.box.ox + (modelData.x - stage.box.x0) * stage.box.k
                        y: stage.box.oy + (modelData.y - stage.box.y0) * stage.box.k
                        width: page.lw(modelData) * stage.box.k - Theme.px(6)
                        height: page.lh(modelData) * stage.box.k - Theme.px(6)
                        radius: Theme.px(5)
                        color: on ? Theme.soft(Theme.primary, 0.08) : Qt.rgba(1, 1, 1, 0.04)
                        border.width: 2; border.color: on ? Theme.primary : Theme.border
                        Column {
                            x: Theme.px(10); y: Theme.px(10); width: parent.width - Theme.px(20); spacing: Theme.px(6)
                            Txt { text: mr.modelData.name; font.pixelSize: Theme.fs(14); font.weight: Theme.wStrong; color: mr.on ? Theme.textPrimary : Theme.textBody }
                            Txt { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: Theme.fs(10); color: Theme.textFaint
                                text: (/^eDP/.test(mr.modelData.name) ? "built-in" : "external") + (page.inches(mr.modelData) ? " · " + Math.round(page.inches(mr.modelData)) + "″" : "") + "\n" + mr.modelData.width + "×" + mr.modelData.height + " @ " + Math.round(mr.modelData.refreshRate) + " Hz" }
                        }
                        Txt { x: Theme.px(10); anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(8); visible: mr.modelData.x === 0 && mr.modelData.y === 0 || page.mons.length === 1
                            text: "PRIMARY"; font.pixelSize: Theme.fs(9); font.weight: Theme.wStrong; font.letterSpacing: Theme.fs(9) * 0.1; color: Theme.primary }
                        MouseArea {
                            id: drag
                            anchors.fill: parent
                            cursorShape: page.mons.length > 1 ? Qt.SizeAllCursor : Qt.PointingHandCursor
                            drag.target: page.mons.length > 1 ? mr : null
                            onPressed: page.sel = mr.index
                            onReleased: {
                                if (page.mons.length < 2) return;
                                let nx = (mr.x - stage.box.ox) / stage.box.k + stage.box.x0, ny = (mr.y - stage.box.oy) / stage.box.k + stage.box.y0;
                                const me = mr.modelData, w = page.lw(me), h = page.lh(me);
                                let best = null;
                                for (const o of page.mons) {
                                    if (o.name === me.name) continue;
                                    const ow = page.lw(o), oh = page.lh(o);
                                    for (const c of [[o.x + ow, ny], [o.x - w, ny], [nx, o.y + oh], [nx, o.y - h]]) { const d = Math.hypot(c[0] - nx, c[1] - ny); if (!best || d < best.d) best = { x: c[0], y: c[1], d: d, o: o } }
                                }
                                if (best) { nx = best.x; ny = best.y; if (Math.abs(ny - best.o.y) < 200) ny = best.o.y; if (Math.abs(nx - best.o.x) < 200) nx = best.o.x }
                                page.apply(mr.index, { x: Math.round(nx), y: Math.round(ny) });
                            }
                        }
                    }
                }
            }
            Btns { model: [{ n: "identify", icon: "magnifying-glass", act: () => Sys.run(["hyprctl", "notify", "1", "3000", "0", "fontsize:26 " + page.mons.map(x => x.name + (x.focused ? " (this one)" : "")).join(" · ")]) },
                           { n: Cfg.get("display.mirror", "").length ? "stop mirroring" : "mirror", icon: "copy",
                             act: () => { if (page.mons.length < 2) { Ui.toast("only one display connected"); return; } const m = Cfg.get("display.mirror", ""); Cfg.set("display.mirror", m.length ? "" : page.mons[0].name);
                                          if (!m.length) Hypr.replaceLine("monitor", page.mons[1].name + ",", page.mons[1].name + ", preferred, auto, 1, mirror, " + page.mons[0].name); else page.apply(1, {}) } },
                           { n: "detect", icon: "arrows-clockwise", act: () => page.load() }] }
        }
        Sec {
            icon: "info"; title: page.m ? page.m.name : "display"; note: page.m ? (/^eDP/.test(page.m.name) ? "built-in" : "external") : ""
            Facts {
                visible: !!page.m
                model: !page.m ? [] : [
                    ["Connector", page.m.name + " · " + ((page.m.make + " " + page.m.model).trim() || (/^eDP/.test(page.m.name) ? "internal" : "external"))],
                    ["Size", (page.inches(page.m) ? Math.round(page.inches(page.m) * 10) / 10 + "″ · " : "") + page.m.width + " × " + page.m.height],
                    ["Pixel density", page.inches(page.m) ? Math.round(Math.hypot(page.m.width, page.m.height) / page.inches(page.m)) + " ppi" : "–"],
                    ["Range", page.rates.length ? Math.round(Math.min.apply(null, page.rates)) + "–" + Math.round(Math.max.apply(null, page.rates)) + " Hz" : "–"],
                    ["Color", page.bits(page.m) + "-bit · " + (page.m.cm || "srgb")]]
            }
        }
        Sec {
            icon: "monitor"; title: "This display"
            Choice { icon: "frame-corners"; title: "Resolution"; stacked: true; current: page.m ? page.m.width + "x" + page.m.height : ""
                options: page.resolutions.slice(0, 3).map(r => ({ n: r.replace("x", "×"), v: r }))
                onPicked: (v) => { const r = v.split("x").map(Number); page.apply(page.sel, { width: r[0], height: r[1], refreshRate: Math.max.apply(null, page.modes[v]) }) } }
            Choice { icon: "arrows-clockwise"; title: "Refresh rate"; current: page.m ? Math.round(page.m.refreshRate) : 0
                options: page.rates.slice().reverse().map(r => ({ n: Math.round(r) + " Hz", v: Math.round(r) }))
                onPicked: (v) => page.apply(page.sel, { refreshRate: page.rates.find(r => Math.round(r) === v) }) }
            Choice { icon: "magnifying-glass-plus"; title: "Scale"; stacked: true; current: page.m ? String(page.m.scale) : ""
                options: ["1", "1.25", "1.5", "1.75", "2"]; onPicked: (v) => page.apply(page.sel, { scale: Number(v) }) }
            Choice { icon: "arrow-counter-clockwise"; title: "Orientation"; current: page.m ? page.m.transform % 4 : 0
                options: [{ n: "normal", v: 0 }, { n: "90°", v: 1 }, { n: "180°", v: 2 }, { n: "270°", v: 3 }]; onPicked: (v) => page.apply(page.sel, { transform: v }) }
            Tog { icon: "waveform"; title: "Variable refresh rate"; sub: "smoother games and video"; checked: page.vrr > 0; onToggled: (v) => { page.vrr = v ? 2 : 0; Ui.hset("misc:vrr", page.vrr) } }
            Choice { icon: "palette"; title: "Color depth"; current: page.m ? page.bits(page.m) : 8; options: [{ n: "8-bit", v: 8 }, { n: "10-bit", v: 10 }]; onPicked: (v) => page.apply(page.sel, { bitdepth: v }) }
            Choice { icon: "sun"; title: "Color mode"; current: page.m ? (page.m.cm || "srgb") : "srgb"; options: [{ n: "sRGB", v: "srgb" }, { n: "wide", v: "wide" }, { n: "HDR", v: "hdr" }]; onPicked: (v) => page.apply(page.sel, { cm: v }) }
        }
        Sec {
            icon: "moon"; title: "Night light"; note: Sys.has("hyprsunset") ? "" : "needs hyprsunset"
            Tog { icon: "moon"; title: "Night light"; sub: "warmer colors in the evening"; checked: page.night || page.sched !== "manual"
                onToggled: (v) => { if (!v) Cfg.set("night.schedule", "manual"); else if (page.sched === "manual") Cfg.set("night.schedule", "sunset"); page.nightOn(v) } }
            Choice { icon: "clock"; title: "When"; stacked: true; current: page.sched === "manual" ? (page.night ? "always" : "") : page.sched === "sunset" ? "sunset" : "span"
                options: [{ n: "sunset to sunrise", v: "sunset" }, { n: Ui.spanText.apply(null, Ui.span(page.sched === "sunset" || page.sched === "manual" ? "20:00-07:00" : page.sched, 1200, 420)).replace("-", "–"), v: "span" }, { n: "always", v: "always" }]
                onPicked: (v) => { if (v === "always") { Cfg.set("night.schedule", "manual"); page.nightOn(true) } else Cfg.set("night.schedule", v === "sunset" ? "sunset" : "20:00-07:00") } }
            KelvinStrip { text: "Warmth"; value: Cfg.get("night.temp", 4000)
                onDone: (v) => { Cfg.set("night.temp", Math.round(v)); if (page.night) page.nightOn(true) } }
            Rectangle {
                width: parent.width; height: nm.implicitHeight + Theme.px(20); radius: Theme.rControl; color: Theme.inner
                Column { id: nm; x: Theme.s3; y: Theme.px(10); width: parent.width - Theme.s3 * 2; spacing: Theme.px(6)
                    Item { width: parent.width; height: Theme.px(16)
                        Txt { text: "right now"; color: Theme.textPrimary; font.weight: Theme.wStrong }
                        Txt { anchors.right: parent.right; text: page.night ? "on · " + Cfg.get("night.temp", 4000) + " K" : page.sched === "manual" ? "off" : "off until " + (page.sched === "sunset" ? "sunset" : page.sched.split("-")[0]); color: Theme.textPrimary } }
                    Rectangle { width: parent.width; height: Theme.px(6); radius: Theme.px(3); color: Theme.line
                        Rectangle { width: parent.width * (page.night ? 1 : 0.02); height: parent.height; radius: parent.radius; color: page.kelvin(Cfg.get("night.temp", 4000)) } }
                    Txt { text: page.sched === "sunset" ? "follows the sun where you are" : page.sched === "manual" ? "switched by hand" : "on a schedule"; font.pixelSize: Theme.fs(10); color: Theme.textFaint } }
            }
            Box {
                id: nspan
                visible: /^\d/.test(page.sched)
                icon: "clock"; title: "From – to"
                readonly property var span: Ui.span(page.sched, 20 * 60, 7 * 60)
                ClockPicker { minutes: nspan.span[0]; tip: "warm from"; onPicked: (m) => Cfg.set("night.schedule", Ui.spanText(m, nspan.span[1])) }
                Txt { text: "–"; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                ClockPicker { minutes: nspan.span[1]; tip: "until"; onPicked: (m) => Cfg.set("night.schedule", Ui.spanText(nspan.span[0], m)) }
            }
        }
    }
    HyprNote {}
}
