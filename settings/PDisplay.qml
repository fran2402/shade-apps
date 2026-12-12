import QtQuick
import Shade
import ShadeSettings

// Monitors from hyprctl: drag to arrange, then resolution, refresh, scale, orientation (each a
// `monitor =` line, live and kept); brightness (brightnessctl) and night light (hyprsunset).
Page {
    id: page
    icon: "monitor"
    title: "Display"
    sub: mons.length ? mons.length + (mons.length === 1 ? " display" : " displays") + " connected" : "no displays reported"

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
             + Math.round(x.x) + "x" + Math.round(x.y) + ", " + x.scale + (x.transform ? ", transform, " + x.transform : "");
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
    readonly property var rates: m ? (modes[m.width + "x" + m.height] || [m.refreshRate]).slice().sort((a, b) => b - a).slice(0, 4) : []

    // ── arrangement
    Rectangle {
        id: stage
        width: parent.width
        height: Theme.px(270)
        radius: Theme.rounding
        color: Qt.rgba(0, 0, 0, 0.18)
        clip: true
        Txt { x: Theme.s4; y: Theme.s3; text: page.mons.length > 1 ? "DRAG TO ARRANGE" : "DISPLAY"; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption; font.letterSpacing: 1 }
        // fit every monitor into the stage
        readonly property var box: {
            let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
            for (const x of page.mons) { x0 = Math.min(x0, x.x); y0 = Math.min(y0, x.y); x1 = Math.max(x1, x.x + page.lw(x)); y1 = Math.max(y1, x.y + page.lh(x)); }
            if (!page.mons.length) return { x0: 0, y0: 0, k: 1 };
            const k = Math.min((width - Theme.px(160)) / (x1 - x0), (height - Theme.px(90)) / (y1 - y0));
            return { x0: x0, y0: y0, k: k, ox: (width - (x1 - x0) * k) / 2, oy: (height - (y1 - y0) * k) / 2 + Theme.px(6) };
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
                width: page.lw(modelData) * stage.box.k - Theme.px(4)
                height: page.lh(modelData) * stage.box.k - Theme.px(4)
                radius: Theme.rControl
                color: drag.containsMouse || drag.drag.active ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(1, 1, 1, 0.06)
                border.width: 2
                border.color: on ? Theme.primary : Theme.border
                Column {
                    anchors.centerIn: parent
                    spacing: Theme.px(5)
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: /^eDP/.test(modelData.name) ? "laptop" : "monitor"; size: Theme.px(24); color: Theme.textPrimary }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name + (/^eDP/.test(modelData.name) ? " · built-in" : ""); color: Theme.textPrimary; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.width + " × " + modelData.height + (modelData.focused ? " · focused" : ""); color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
                }
                MouseArea {
                    id: drag
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: page.mons.length > 1 ? Qt.SizeAllCursor : Qt.PointingHandCursor
                    drag.target: page.mons.length > 1 ? mr : null
                    onPressed: page.sel = mr.index
                    onReleased: {
                        if (page.mons.length < 2) return;
                        // back to layout pixels, then snap to the nearest edge of another display
                        let nx = (mr.x - stage.box.ox) / stage.box.k + stage.box.x0;
                        let ny = (mr.y - stage.box.oy) / stage.box.k + stage.box.y0;
                        const me = mr.modelData, w = page.lw(me), h = page.lh(me);
                        let best = null;
                        for (const o of page.mons) {
                            if (o.name === me.name) continue;
                            const ow = page.lw(o), oh = page.lh(o);
                            const cands = [[o.x + ow, ny], [o.x - w, ny], [nx, o.y + oh], [nx, o.y - h]];
                            for (const c of cands) {
                                const d = Math.hypot(c[0] - nx, c[1] - ny);
                                if (!best || d < best.d) best = { x: c[0], y: c[1], d: d, o: o, ow: ow, oh: oh };
                            }
                        }
                        if (best) {
                            nx = best.x; ny = best.y;
                            // align the other edge too when it's close
                            if (Math.abs(ny - best.o.y) < 200) ny = best.o.y;
                            if (Math.abs(nx - best.o.x) < 200) nx = best.o.x;
                        }
                        page.apply(mr.index, { x: Math.round(nx), y: Math.round(ny) });
                    }
                }
            }
        }
        Row {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: Theme.s3
            spacing: Theme.s2
            Button { kind: "outline"; icon: "magnifying-glass"; text: "identify"
                onClicked: Sys.run(["hyprctl", "notify", "1", "3000", "0", "fontsize:26 " + page.mons.map(x => x.name + (x.focused ? " (this one)" : "")).join(" · ")]) }
            Button { kind: "outline"; icon: "arrows-clockwise"; text: "reread"; onClicked: page.load() }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "monitor"
            text: page.m ? page.m.name : "display"
            context: page.m ? (page.m.make + " " + page.m.model).trim() : ""
            SRow {
                icon: "frame-corners"; text: "Resolution"
                Drop {
                    width: Theme.px(190)
                    options: page.resolutions.map(r => r.replace("x", " × "))
                    current: page.m ? page.m.width + " × " + page.m.height : ""
                    onPicked: (i, v) => {
                        const r = page.resolutions[i].split("x").map(Number);
                        const best = Math.max.apply(null, page.modes[page.resolutions[i]]);
                        page.apply(page.sel, { width: r[0], height: r[1], refreshRate: best });
                    }
                }
            }
            SRow {
                icon: "arrows-clockwise"; text: "Refresh rate"
                Seg {
                    model: page.rates.map(r => ({ text: Math.round(r) + " Hz" }))
                    currentIndex: page.m ? page.rates.findIndex(r => Math.abs(r - page.m.refreshRate) < 0.5) : 0
                    onActivated: (i) => page.apply(page.sel, { refreshRate: page.rates[i] })
                }
            }
            Slide {
                // Hyprland takes the nearest scale that divides the screen evenly
                icon: "magnifying-glass-plus"; text: "Scale"; sub: "everything on this display, bigger or smaller"
                from: 0.5; to: 2; step: 0.05
                value: page.m ? page.m.scale : 1
                format: (v) => (Math.round(v * 100) / 100).toFixed(2).replace(/0$/, "") + "×"
                onDone: (v) => page.apply(page.sel, { scale: Math.round(v * 100) / 100 })
            }
            SRow {
                icon: "arrow-counter-clockwise"; text: "Orientation"
                Drop {
                    width: Theme.px(190)
                    options: ["landscape", "portrait (90°)", "landscape, upside down", "portrait (270°)"]
                    current: page.m ? ["landscape", "portrait (90°)", "landscape, upside down", "portrait (270°)"][page.m.transform % 4] : ""
                    onPicked: (i) => page.apply(page.sel, { transform: i })
                }
            }
            SRow {
                icon: "waveform"; text: "Variable refresh rate"; sub: "adaptive sync; only in fullscreen keeps video smooth"
                Seg {
                    model: [{ text: "off" }, { text: "on" }, { text: "fullscreen" }]
                    currentIndex: page.vrr
                    onActivated: (i) => { page.vrr = i; Hypr.set("misc:vrr", i) }
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "sun"; text: "brightness"
                Slide {
                    visible: page.bright >= 0
                    icon: "sun"; text: "Brightness"; from: 1; to: 100; value: page.bright
                    format: (v) => Math.round(v) + " %"
                    onMoved: (v) => Sys.run(["brightnessctl", "-q", "set", Math.round(v) + "%"])
                }
                Note { visible: page.bright < 0; text: "No backlight found (brightnessctl reports none): an external display sets its own brightness." }
                SRow {
                    icon: "sun-dim"; text: "Adjust to ambient light"; sub: Sys.has("wluma") ? "wluma, as a user service" : "needs wluma"
                    Toggle {
                        enabled: Sys.has("wluma")
                        on: Cfg.get("display.wluma", false)
                        onToggled: (v) => { Cfg.set("display.wluma", v); Ui.run(["systemctl", "--user", v ? "enable" : "disable", "--now", "wluma.service"]) }
                    }
                }
            }
            Group {
                width: parent.width
                icon: "moon"; text: "night light"; context: Sys.has("hyprsunset") ? "hyprsunset" : "needs hyprsunset"
                SRow {
                    icon: "moon"; text: "Night light"; sub: page.night ? "on, " + Cfg.get("night.temp", 4000) + " K" : "warmer colors at night"
                    Toggle {
                        enabled: Sys.has("hyprsunset")
                        on: page.night
                        onToggled: (v) => {
                            page.night = v;
                            Sys.run(["pkill", "-x", "hyprsunset"], function () {
                                if (v) Sys.detach(["hyprsunset", "-t", String(Cfg.get("night.temp", 4000))]);
                            });
                        }
                    }
                }
                Slide {
                    icon: "thermometer"; text: "Color temperature"; from: 2500; to: 6000; step: 100; value: Cfg.get("night.temp", 4000)
                    format: (v) => Math.round(v) + " K"
                    onDone: (v) => {
                        Cfg.set("night.temp", Math.round(v));
                        if (page.night) Sys.run(["pkill", "-x", "hyprsunset"], () => Sys.detach(["hyprsunset", "-t", String(Math.round(v))]));
                    }
                }
                SRow {
                    id: nightRow
                    icon: "calendar-blank"; text: "Schedule"; sub: "the shell turns it on and off"
                    readonly property string sch: Cfg.get("night.schedule", "manual")
                    readonly property bool custom: sch !== "manual" && sch !== "sunset"
                    Seg {
                        model: [{ text: "manual" }, { text: "sunset" }, { text: "custom" }]
                        currentIndex: nightRow.custom ? 2 : nightRow.sch === "sunset" ? 1 : 0
                        onActivated: (i) => Cfg.set("night.schedule", ["manual", "sunset", nightRow.custom ? nightRow.sch : "20:00-07:00"][i])
                    }
                }
                SRow {
                    id: nightSpan
                    visible: nightRow.custom
                    icon: "clock"; text: "From – to"; sub: "warm from the first time until the second"
                    readonly property var span: Ui.span(nightRow.sch, 20 * 60, 7 * 60)
                    ClockPicker { minutes: nightSpan.span[0]; tip: "on at"; onPicked: (m) => Cfg.set("night.schedule", Ui.spanText(m, nightSpan.span[1])) }
                    Txt { text: "–"; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    ClockPicker { minutes: nightSpan.span[1]; tip: "off at"; onPicked: (m) => Cfg.set("night.schedule", Ui.spanText(nightSpan.span[0], m)) }
                }
            }
        }
    }
    HyprNote {}
}
