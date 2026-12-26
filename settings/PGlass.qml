import QtQuick
import Shade
import ShadeSettings

// The shade look: Hyprland's blur (size, passes, brightness, contrast, vibrancy, noise) and the
// glass tint and pointer light the shell draws, the window edges (width, color, a gradient that can
// spin, a glow, the unfocused color), corners, shadows, dimming and opacity.
Page {
    id: page
    icon: "drop-half"
    title: "Glass"
    resetKeys: ["glass."]
    resetHypr: ["decoration:blur:size", "decoration:blur:passes", "decoration:blur:brightness", "decoration:blur:contrast", "decoration:blur:vibrancy", "decoration:blur:noise",
                "decoration:blur:popups", "decoration:blur:enabled", "general:border_size", "decoration:rounding", "decoration:rounding_power", "decoration:shadow:enabled", "decoration:shadow:range",
                "decoration:shadow:render_power", "decoration:shadow:color", "decoration:shadow:offset", "decoration:dim_inactive", "decoration:dim_strength",
                "decoration:active_opacity", "decoration:inactive_opacity", "decoration:shadow:color_inactive", "decoration:glow:enabled", "decoration:glow:range", "decoration:glow:color"]

    readonly property string image: Sys.expand((Sys.readJson(Cfg.wallConf) || {}).image || "")
    // live values (Hyprland's, filled in below; the shell's from settings.json)
    property real blur: Cfg.get("glass.blur", 8)
    property int passes: 2
    property real brightness: Cfg.get("glass.brightness", 0.82)
    property real contrast: 0.89
    property real vibrancy: 0.17
    property real noise: 0.01
    property bool popups: false
    property bool blurOn: true
    property bool shadowOnlyActive: false
    property int border: Cfg.get("glass.border", 2)
    property int rounding: Cfg.get("glass.rounding", 5)
    property real roundingPower: 2
    property bool shadow: true
    property int shadowRange: 4
    property int shadowPower: 3
    property string shadowColor: "#1a1a1aee"
    property point shadowOffset: Qt.point(0, 0)
    property bool dim: false
    property real dimStrength: 0.5
    property real activeOpacity: 1
    property real inactiveOpacity: 1
    readonly property string edge: Cfg.get("glass.borderColor", "default")
    readonly property string edge2: Cfg.get("glass.borderColor2", "")
    readonly property string inactive: Cfg.get("glass.inactiveColor", "outline:0.4")

    function num(v, d) { const n = parseFloat(String(v).trim().split(/\s+/)[0]); return isNaN(n) ? d : n }
    // Hyprland's color options come back as "ee1a1a1a" (argb) or "rgba(...)": → "#rrggbbaa"
    function hyprColor(v, d) {
        const s = String(v || "");
        let m = /rgba?\(([0-9a-f]{6})([0-9a-f]{2})?\)/i.exec(s);
        if (m) return "#" + m[1] + (m[2] || "ff");
        m = /^(?:0x)?([0-9a-f]{2})([0-9a-f]{6})$/i.exec(s.trim());
        return m ? "#" + m[2] + m[1] : d;
    }
    Component.onCompleted: {
        const g = (o, f) => Hypr.get(o, (v) => { if (v !== undefined) f(v) });
        g("decoration:blur:size", v => page.blur = num(v, 8));
        g("decoration:blur:passes", v => page.passes = Math.max(1, num(v, 2)));
        g("decoration:blur:brightness", v => page.brightness = num(v, 0.82));
        g("decoration:blur:contrast", v => page.contrast = num(v, 0.89));
        g("decoration:blur:vibrancy", v => page.vibrancy = num(v, 0.17));
        g("decoration:blur:noise", v => page.noise = num(v, 0.01));
        g("decoration:blur:popups", v => page.popups = !!num(v, 0));
        g("decoration:blur:enabled", v => page.blurOn = !!num(v, 1));
        g("general:border_size", v => page.border = num(v, 2));
        g("decoration:rounding", v => page.rounding = num(v, 5));
        g("decoration:rounding_power", v => page.roundingPower = num(v, 2));
        g("decoration:shadow:enabled", v => page.shadow = !!num(v, 1));
        g("decoration:shadow:range", v => page.shadowRange = num(v, 4));
        g("decoration:shadow:render_power", v => page.shadowPower = num(v, 3));
        g("decoration:shadow:color", v => page.shadowColor = page.hyprColor(v, "#1a1a1aee"));
        g("decoration:shadow:offset", v => { const f = String(v).replace(/[\[\]]/g, " ").trim().split(/[\s,]+/).map(Number); if (f.length >= 2 && !isNaN(f[0])) page.shadowOffset = Qt.point(f[0], f[1]) });
        g("decoration:dim_inactive", v => page.dim = !!num(v, 0));
        g("decoration:dim_strength", v => page.dimStrength = num(v, 0.5));
        g("decoration:active_opacity", v => page.activeOpacity = num(v, 1) || 1);
        g("decoration:inactive_opacity", v => page.inactiveOpacity = num(v, 1) || 1);
    }

    // ready-made looks: one click sets the whole glass, so each one looks the same whatever came before
    readonly property var looks: [
        { name: "frosted", sub: "the shade default", blur: 8, passes: 2, brightness: 0.82, border: 2, rounding: 5, tint: "#21252b05", solid: false, edge: "solid", edge2: "" },
        { name: "crisp", sub: "thin edge, little blur", blur: 3, passes: 1, brightness: 0.7, border: 1, rounding: 3, tint: "#21252b33", solid: false, edge: "solid", edge2: "" },
        { name: "smoked", sub: "dark glass, soft corners", blur: 14, passes: 3, brightness: 0.45, border: 1, rounding: 12, tint: "#0d0d0d73", solid: false, edge: "solid", edge2: "" },
        { name: "neon", sub: "a gradient edge", blur: 10, passes: 2, brightness: 0.65, border: 2, rounding: 8, tint: "#21252b1a", solid: false, edge: "gradient", edge1: "primary", edge2: "tertiary" },
        { name: "solid", sub: "no glass at all", blur: 0, passes: 1, brightness: 1, border: 2, rounding: 5, tint: "#21252bf2", solid: true, edge: "solid", edge2: "" }]
    function applyLook(l) {
        page.blurOn = !l.solid; page.blur = l.blur; page.passes = l.passes; page.brightness = l.brightness; page.border = l.border; page.rounding = l.rounding;
        Ui.hset("decoration:blur:enabled", !l.solid);
        Ui.hset("decoration:blur:size", l.blur); Ui.hset("decoration:blur:passes", l.passes); Ui.hset("decoration:blur:brightness", l.brightness);
        Ui.hset("general:border_size", l.border); Ui.hset("decoration:rounding", l.rounding);
        Cfg.set("glass.blur", l.blur); Cfg.set("glass.brightness", l.brightness); Cfg.set("glass.border", l.border); Cfg.set("glass.rounding", l.rounding);
        Cfg.set("glass.tint", l.tint); Cfg.set("glass.solid", l.solid);
        Cfg.set("glass.edgeStyle", l.edge); Cfg.set("glass.borderColor", l.edge1 || "default"); Cfg.set("glass.borderColor2", l.edge2);
        if (Cfg.get("glass.spin", false)) { Cfg.set("glass.spin", false); setSpin(false) }
        Ui.hset("decoration:glow:enabled", false);
        Ui.toast("look: " + l.name);
    }
    // the look that matches what is set now (none after a change by hand)
    readonly property string currentLook: {
        const tint = Cfg.get("glass.tint", ""), solid = Cfg.get("glass.solid", false), st = edgeStyle;
        for (const l of looks)
            if (Math.round(blur) === l.blur && passes === l.passes && Math.abs(brightness - l.brightness) < 0.01 && border === l.border
                && rounding === l.rounding && tint === l.tint && edge === (l.edge1 || "default") && solid === l.solid && st === l.edge && blurOn === !l.solid)
                return l.name;
        return "";
    }

    readonly property string edgeStyle: Cfg.get("glass.edgeStyle", edge2.length ? "gradient" : "solid")
    // the glow is Hyprland's decoration:glow, in the edge's color
    function setGlow(on, size) {
        Ui.hset("decoration:glow:enabled", on);
        if (on) { Ui.hset("decoration:glow:range", size); Ui.hset("decoration:glow:color", Col.hypr(Col.resolve(edge === "default" ? "" : edge, "#959ba4aa"))) }
    }
    // the gradient turning round: a looping borderangle animation on a linear curve, one turn per `secs`
    function setSpin(on, secs) {
        if (on) { Ui.curve("shadelinear", [0, 0, 1, 1]); Ui.animLine("borderangle", "borderangle, 1, " + Math.round(secs * 10) + ", shadelinear, loop") }
        else Ui.animLine("borderangle", null);
    }
    function setEdgeStyle(st) {
        Cfg.set("glass.edgeStyle", st);
        if (st === "gradient" && !edge2.length) Cfg.set("glass.borderColor2", "tertiary");
        if (st !== "gradient") { Cfg.set("glass.borderColor2", ""); if (Cfg.get("glass.spin", false)) { Cfg.set("glass.spin", false); setSpin(false) } }
        setGlow(st === "glow", Cfg.get("glass.glow", 10));
        if (st === "none") { page.border = 0; Ui.hset("general:border_size", 0); Cfg.set("glass.border", 0) }
        else if (page.border === 0) { page.border = 2; Ui.hset("general:border_size", 2); Cfg.set("glass.border", 2) }
    }
    function setRadius(r) { page.rounding = r; Ui.hset("decoration:rounding", r); Cfg.set("glass.rounding", r) }
    readonly property var lookCols: width < Theme.px(760) ? 3 : 5

    Masonry {
        Sec {
            wide: true
            icon: "sparkle"; title: "Looks"; note: page.currentLook.length ? "" : "yours: changed by hand"
            Grid {
                id: lg
                width: parent.width; columns: page.lookCols; spacing: Theme.px(8)
                Repeater {
                    model: page.looks
                    Rectangle {
                        id: lk
                        required property var modelData
                        readonly property bool on: page.currentLook === modelData.name
                        width: (lg.width - lg.spacing * (lg.columns - 1)) / lg.columns; height: Theme.px(50) + Theme.px(12) + lt.implicitHeight + Theme.px(8)
                        radius: Theme.rControl; color: on ? Theme.selBg : lkm.containsMouse ? Theme.soft(Theme.textPrimary, 0.06) : Theme.inner
                        border.width: 1; border.color: on ? Theme.primary : "transparent"
                        Item {
                            x: Theme.px(6); y: Theme.px(6); width: parent.width - Theme.px(12); height: Theme.px(50)
                            clip: true
                            Image { anchors.fill: parent; source: page.image.length ? "file://" + page.image : ""; fillMode: Image.PreserveAspectCrop; sourceSize.width: 200; asynchronous: true }
                            Rectangle {
                                anchors.fill: parent; anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3; anchors.topMargin: Theme.px(9); anchors.bottomMargin: Theme.px(9)
                                radius: lk.modelData.rounding; color: lk.modelData.edge2.length ? Theme.tertiary : Theme.border
                                gradient: lk.modelData.edge2.length ? eg : null
                                Gradient { id: eg; orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.primary } GradientStop { position: 1; color: Theme.tertiary } }
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: lk.modelData.border
                                    radius: Math.max(0, lk.modelData.rounding - lk.modelData.border); clip: true
                                    color: lk.modelData.solid ? Theme.panelSolid : "transparent"
                                    Image { visible: !lk.modelData.solid; x: -Theme.s3 - lk.modelData.border; y: -Theme.px(9) - lk.modelData.border; width: lk.width - Theme.px(12); height: Theme.px(50)
                                        source: page.image.length ? "file://" + page.image : ""; fillMode: Image.PreserveAspectCrop; sourceSize.width: Math.max(12, Math.round(80 / (1 + lk.modelData.blur * 0.5))); asynchronous: true }
                                    Rectangle { anchors.fill: parent; color: Col.resolve(lk.modelData.tint); visible: !lk.modelData.solid }
                                    Rectangle { anchors.fill: parent; color: "black"; opacity: lk.modelData.solid ? 0 : 1 - lk.modelData.brightness * 0.85 }
                                }
                            }
                        }
                        Column {
                            id: lt
                            x: Theme.px(8); y: Theme.px(62); width: parent.width - Theme.px(16); spacing: Theme.px(1)
                            Txt { text: Theme.cap(lk.modelData.name); font.weight: Theme.wStrong; color: Theme.textPrimary }
                            Txt { text: lk.modelData.sub; width: parent.width; elide: Text.ElideRight; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
                        }
                        MouseArea { id: lkm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.applyLook(lk.modelData) }
                    }
                }
            }
        }
        Sec {
            icon: "drop"; title: "Blur"
            Tog { icon: "app-window"; title: "Blur behind windows"; checked: page.blurOn; onToggled: (v) => { page.blurOn = v; Ui.hset("decoration:blur:enabled", v) } }
            Tog { icon: "stack"; title: "Blur behind app menus"; sub: "right-click menus and tooltips of apps"; checked: page.popups; onToggled: (v) => { page.popups = v; Ui.hset("decoration:blur:popups", v) } }
            Two {
                WallTrack { text: "Strength"; image: page.image; look: (v) => ({ blur: v / 20 * 0.9 }); from: 0; to: 20; value: page.blur; format: (v) => Math.round(v) + " px"
                    onMoved: (v) => page.blur = v
                    onDone: (v) => { page.blur = Math.round(v); Ui.hset("decoration:blur:size", Math.round(v)); Cfg.set("glass.blur", Math.round(v)) } }
                Sld { icon: "stack"; title: "Passes"; from: 1; to: 8; value: page.passes; format: (v) => Math.round(v) + "×"
                    onDone: (v) => { page.passes = Math.round(v); Ui.hset("decoration:blur:passes", Math.round(v)) } }
                WallTrack { text: "Brightness"; image: page.image; look: (v) => ({ blur: 0.5, brightness: v / 100 - 1 }); from: 20; to: 100; value: page.brightness * 100; format: (v) => Math.round(v) + " %"
                    onMoved: (v) => page.brightness = v / 100
                    onDone: (v) => { page.brightness = v / 100; Ui.hset("decoration:blur:brightness", (v / 100).toFixed(2)); Cfg.set("glass.brightness", Number((v / 100).toFixed(2))) } }
                WallTrack { text: "Contrast"; image: page.image; look: (v) => ({ blur: 0.5, contrast: v / 100 - 1 }); from: 50; to: 150; value: page.contrast * 100; format: (v) => Math.round(v) + " %"
                    onDone: (v) => { page.contrast = v / 100; Ui.hset("decoration:blur:contrast", (v / 100).toFixed(2)) } }
                WallTrack { text: "Vibrancy"; image: page.image; look: (v) => ({ blur: 0.5, saturation: v / 100 }); from: 0; to: 100; value: page.vibrancy * 100; format: (v) => Math.round(v) + " %"
                    onDone: (v) => { page.vibrancy = v / 100; Ui.hset("decoration:blur:vibrancy", (v / 100).toFixed(2)) } }
                Sld { icon: "dots-three"; title: "Noise"; from: 0; to: 20; value: page.noise * 100; format: (v) => Math.round(v) + " %"
                    onDone: (v) => { page.noise = v / 100; Ui.hset("decoration:blur:noise", (v / 100).toFixed(3)) } }
            }
        }
        Sec {
            icon: "paint-bucket"; title: "Shell glass"
            Clr { icon: "paint-bucket"; title: "Tint"; sub: "laid over the blur of bars, popups and panels"
                spec: Cfg.get("glass.tint", "#21252b05"); fallback: "#21252b05"; reset: "#21252b05"
                uses: "the color on every frosted surface of the shell: bars, popups, panels"
                onPicked: (s) => Cfg.set("glass.tint", s) }
            Tog { icon: "square"; title: "Solid surfaces"; sub: "no transparency in the shell: easiest to read"
                checked: Cfg.get("glass.solid", false); onToggled: (v) => Cfg.set("glass.solid", v) }
            Tog { icon: "lightbulb"; title: "Pointer light"; sub: "a soft light follows the pointer over buttons and tiles"; checked: Cfg.get("glass.reveal", true); onToggled: (v) => Cfg.set("glass.reveal", v) }
            Clr { visible: Cfg.get("glass.reveal", true); icon: "paint-bucket"; title: "Light color"
                spec: Cfg.get("glass.revealColor", "#ffffff1a"); fallback: "#ffffff1a"; reset: "#ffffff1a"
                uses: "the light under the pointer on the shell's glass"; onPicked: (s) => Cfg.set("glass.revealColor", s) }
            Two {
                visible: Cfg.get("glass.reveal", true)
                Sld { icon: "arrows-out-simple"; title: "Light size"; from: 40; to: 300; step: 10; value: Cfg.get("glass.revealReach", 130)
                    format: (v) => Math.round(v) + " px"; onDone: (v) => Cfg.set("glass.revealReach", Math.round(v)) }
                Sld { icon: "sun"; title: "Light strength"; from: 0; to: 40; value: Math.round(Col.resolve(Cfg.get("glass.revealColor", "#ffffff1a")).a * 100)
                    format: (v) => Math.round(v) + " %"
                    onDone: (v) => { const c = Col.resolve(Cfg.get("glass.revealColor", "#ffffff1a")); Cfg.set("glass.revealColor", Col.hex(Qt.rgba(c.r, c.g, c.b, v / 100), true)) } }
            }
        }
        Sec {
            icon: "app-window"; title: "Focused window edge"
            Opts { width: parent.width; fill: true; current: page.edgeStyle
                options: [{ n: "solid", icon: "square" }, { n: "gradient", icon: "swatches" }, { n: "glow", icon: "sparkle" }, { n: "none", icon: "x" }]
                onPicked: (v) => page.setEdgeStyle(v) }
            Clr { visible: page.edgeStyle !== "none"; icon: "paint-bucket"; title: page.edgeStyle === "gradient" ? "From" : "Color"; sub: "a color, or a palette role that follows the wallpaper"
                spec: page.edge; fallback: "#959ba4aa"; reset: "default"; uses: "the edge of the focused window and of the wall's frame"
                onPicked: (s) => { Cfg.set("glass.borderColor", s === "default" ? "default" : (Col.isRole(s) ? s : Col.hex(Col.resolve(s), true))); if (page.edgeStyle === "glow") glowLater.restart() } }
            Timer { id: glowLater; interval: 300; onTriggered: page.setGlow(true, Cfg.get("glass.glow", 10)) }
            Clr { visible: page.edgeStyle === "gradient"; icon: "swatches"; title: "To"
                spec: page.edge2; fallback: Col.hex(Theme.tertiary); reset: "tertiary"; uses: "where the focused window's gradient edge ends"
                onPicked: (s) => Cfg.set("glass.borderColor2", Col.isRole(s) ? s : Col.hex(Col.resolve(s), true)) }
            Sld { visible: page.edgeStyle !== "none"; icon: "square"; title: "Width"; from: 1; to: 6; value: Math.max(1, page.border); format: (v) => Math.round(v) + " px"
                onMoved: (v) => page.border = Math.round(v)
                onDone: (v) => { page.border = Math.round(v); Ui.hset("general:border_size", page.border); Cfg.set("glass.border", page.border) } }
            AngleDial { visible: page.edgeStyle === "gradient"; text: "Angle"; sub: "drag round the ring"
                value: Cfg.get("glass.borderAngle", 45); from: Col.resolve(page.edge, "#959ba4aa"); to: Col.resolve(page.edge2, Col.hex(Theme.tertiary))
                onDone: (v) => Cfg.set("glass.borderAngle", Math.round(v)) }
            Tog { visible: page.edgeStyle === "gradient"; icon: "arrows-clockwise"; title: "Spin the gradient"
                checked: Cfg.get("glass.spin", false); onToggled: (v) => { Cfg.set("glass.spin", v); page.setSpin(v, Cfg.get("glass.spinSeconds", 6)) } }
            Sld { visible: page.edgeStyle === "gradient" && Cfg.get("glass.spin", false); icon: "timer"; title: "One turn every"; from: 1; to: 30; value: Cfg.get("glass.spinSeconds", 6); format: (v) => Math.round(v) + " s"
                onDone: (v) => { Cfg.set("glass.spinSeconds", Math.round(v)); if (Cfg.get("glass.spin", false)) page.setSpin(true, Math.round(v)) } }
            Sld { visible: page.edgeStyle === "glow"; icon: "sparkle"; title: "Glow size"; from: 2; to: 30; value: Cfg.get("glass.glow", 10); format: (v) => Math.round(v) + " px"
                onDone: (v) => { Cfg.set("glass.glow", Math.round(v)); page.setGlow(page.edgeStyle === "glow", Math.round(v)) } }
        }
        Sec {
            icon: "app-window"; title: "Other windows"
            Clr { icon: "paint-bucket"; title: "Edge color"; sub: "unfocused windows, the frame and panels"
                spec: page.inactive; fallback: "#959ba466"; reset: "outline:0.4"; uses: "the edge of every window that doesn't have focus"
                onPicked: (s) => Cfg.set("glass.inactiveColor", s) }
            Tog { icon: "circle-half"; title: "Dim them"; checked: page.dim; onToggled: (v) => { page.dim = v; Ui.hset("decoration:dim_inactive", v) } }
            WallTrack { visible: page.dim; text: "Dim by"; image: page.image; look: (v) => ({ shade: v / 100 }); from: 5; to: 80; value: page.dimStrength * 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => { page.dimStrength = v / 100; Ui.hset("decoration:dim_strength", (v / 100).toFixed(2)) } }
        }
        Sec {
            icon: "stack"; title: "Window opacity"
            WallTrack { text: "Focused"; image: page.image; look: (v) => ({ panel: v / 100 }); from: 50; to: 100; value: page.activeOpacity * 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => { page.activeOpacity = v / 100; Ui.hset("decoration:active_opacity", (v / 100).toFixed(2)) } }
            WallTrack { text: "Unfocused"; image: page.image; look: (v) => ({ panel: v / 100 }); from: 50; to: 100; value: page.inactiveOpacity * 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => { page.inactiveOpacity = v / 100; Ui.hset("decoration:inactive_opacity", (v / 100).toFixed(2)) } }
        }
        Sec {
            icon: "corners-in"; title: "Corners"
            CornerPad { text: "Radius"; sub: "pull the corner"; value: page.rounding; power: page.roundingPower
                edge: page.edgeStyle === "none" ? Theme.textMuted : Col.resolve(page.edge, "#959ba4aa")
                onMoved: (v) => page.rounding = Math.round(v); onDone: (v) => page.setRadius(Math.round(v)) }
            Sld { icon: "circle"; title: "Shape"; from: 2; to: 10; step: 0.5; value: page.roundingPower; resetTo: 2
                format: (v) => v <= 2 ? "round" : v >= 4 ? "squircle " + v.toFixed(1) : v.toFixed(1); onDone: (v) => { page.roundingPower = v; Ui.hset("decoration:rounding_power", v.toFixed(1)) } }
        }
        Sec {
            icon: "square"; title: "Shadow"
            Tog { icon: "square"; title: "Window shadows"; checked: page.shadow; onToggled: (v) => { page.shadow = v; Ui.hset("decoration:shadow:enabled", v) } }
            Tog { visible: page.shadow; icon: "app-window"; title: "Only under the focused window"; checked: Cfg.get("glass.shadowActiveOnly", false)
                onToggled: (v) => { Cfg.set("glass.shadowActiveOnly", v); if (v) Ui.hset("decoration:shadow:color_inactive", "rgba(00000000)"); else Hypr.unset("decoration:shadow:color_inactive") } }
            Clr { visible: page.shadow; icon: "paint-bucket"; title: "Color"; sub: "its opacity sets how heavy it is"
                spec: page.shadowColor; fallback: "#1a1a1aee"; reset: "#1a1a1aee"; roles: false; uses: "the shadow under windows"
                onPicked: (s) => { page.shadowColor = s; Ui.hset("decoration:shadow:color", Col.hypr(Col.resolve(s))) } }
            Two {
                visible: page.shadow
                Sld { icon: "arrows-out-simple"; title: "Size"; from: 0; to: 40; value: page.shadowRange; format: (v) => Math.round(v) + " px"
                    onDone: (v) => { page.shadowRange = Math.round(v); Ui.hset("decoration:shadow:range", page.shadowRange) } }
                Sld { icon: "lightning"; title: "Falloff"; from: 1; to: 4; value: page.shadowPower; format: (v) => Math.round(v) + ""
                    onDone: (v) => { page.shadowPower = Math.round(v); Ui.hset("decoration:shadow:render_power", page.shadowPower) } }
            }
            ShadowPad { visible: page.shadow; text: "Where it falls"; image: page.image
                value: page.shadowOffset; size: page.shadowRange; power: page.shadowPower; tint: Col.resolve(page.shadowColor, "#1a1a1aee")
                onDone: (p) => { page.shadowOffset = p; Ui.hset("decoration:shadow:offset", p.x + " " + p.y) } }
        }
    }
    HyprNote {}
}
