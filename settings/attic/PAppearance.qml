import QtQuick
import Shade
import ShadeSettings

// Everything about the look: the wallpaper (the shell's wall/config.json; the palette follows it),
// colors (Material You choices), glass (Hyprland blur, outline, corners; the shell's reveal),
// windows (tiling, gaps, workspaces, rules), type (font and size for the shade apps, the shell and
// the bars), animations (Hyprland's, with the curve) and the bars' layout.
Page {
    id: page
    icon: "palette"
    title: "Appearance"
    sub: "wallpaper, color, glass, windows, type, motion and the bars"

    readonly property string wallConf: Sys.home + "/.config/quickshell/wall/config.json"
    property var wall: Sys.readJson(wallConf) || ({})
    readonly property string image: Sys.expand(wall.image || "")
    readonly property string folder: image.length ? image.slice(0, image.lastIndexOf("/")) : Sys.home + "/Pictures"
    // the pictures shown before, newest first (the wall shell keeps the list)
    property var history: (Sys.readJson(Sys.home + "/.cache/shade/wall-history.json") || []).map(p => Sys.expand(p))
    readonly property var previous: history.filter(p => p !== image && Sys.exists(p)).slice(0, 4)

    // live Hyprland values (filled in below)
    property real blur: Cfg.get("glass.blur", 8)
    property real brightness: Cfg.get("glass.brightness", 0.82)
    property int borderSize: Cfg.get("glass.border", 2)
    property int rounding: Cfg.get("glass.rounding", 5)
    property string layout: "dwindle"
    property int gapsIn: 5
    property int gapsOut: 10
    property bool dimInactive: false
    property int follow: 1
    property string version: ""
    readonly property var ver: (version.match(/(\d+)\.(\d+)/) || [0, 0, 0]).slice(1).map(Number)
    readonly property bool newGestures: ver[0] > 0 || ver[1] >= 51
    readonly property string ruleKey: ver[0] > 0 || ver[1] >= 48 ? "windowrule" : "windowrulev2"
    property var rules: Hypr.lines(ruleKey)
    property bool swipe: newGestures ? Hypr.lines("gesture").some(g => /horizontal\s*,\s*workspace/.test(g)) : false

    // animations: what shade-settings.conf has (Hyprland's own config otherwise)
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

    function applyAnim() {
        const on = animOn ? 1 : 0, sp = Math.round(speed), quick = Math.max(1, Math.round(speed / 2));
        Hypr.setLines("bezier", ["shade, " + [cx1, cy1, cx2, cy2].join(", ")]);
        Hypr.setLines("animation", [
            "global, " + on + ", " + sp + ", shade",
            "windows, " + on + ", " + sp + ", shade, " + winStyle,
            "windowsOut, " + on + ", " + sp + ", shade, " + winStyle,
            "fade, " + on + ", " + sp + ", shade",
            "border, " + on + ", " + sp + ", shade",
            wsStyle === "none" ? "workspaces, 0" : "workspaces, " + on + ", " + sp + ", shade, " + wsStyle,
            "layers, " + on + ", " + quick + ", shade, " + layerStyle,
            "layersOut, " + on + ", " + quick + ", shade, " + layerStyle
        ]);
        Hypr.set("animations:enabled", animOn);
        // the shell's own motion follows: off, fast (≤ 400 ms) or smooth
        Cfg.set("motion", !animOn ? "off" : sp <= 4 ? "fast" : "smooth");
    }

    function setWall(path) {
        wall = Cfg.setWall({ image: path.replace(Sys.home, "~") });
        Ui.toast("wallpaper: " + path.split("/").pop());
        historyLater.restart();
    }
    Timer { id: historyLater; interval: 2500; onTriggered: page.history = (Sys.readJson(Sys.home + "/.cache/shade/wall-history.json") || []).map(p => Sys.expand(p)) }
    function chooseWall() {
        if (!Sys.has("shade-files")) { Sys.openUrl(folder); return; }
        const filters = JSON.stringify([{ name: "pictures", globs: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif", "*.gif"] }]);
        Sys.run(["shade-files", "--choose", "open", "--title", "choose a wallpaper", "--accept", "use", "--filters", filters, folder],
                function (code, out) {
                    try { const p = JSON.parse(out.trim().split("\n").pop()).paths; if (p && p.length) page.setWall(p[0]); } catch (e) {}
                }, "", 0);
    }
    function shuffle() {
        const pics = Sys.list(folder, ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"]).filter(f => folder + "/" + f !== image);
        if (!pics.length) { Ui.toast("no other pictures in " + folder.replace(Sys.home, "~"), true); return; }
        setWall(folder + "/" + pics[Math.floor(Math.random() * pics.length)]);
    }
    // Material You choices (wallcolors.py --options): the wallpaper's seeds, basic colors, styles
    readonly property string colorSource: Cfg.get("colors.source", "wallpaper")
    readonly property string colorStyle: Cfg.get("colors.style", "tonal")
    property var colorOpts: null
    function loadColors() {
        if (!image.length) return;
        Sys.run(["python3", Sys.home + "/.config/quickshell/shade/scripts/wallcolors.py", "--options", image], function (code, out) {
            try { const d = JSON.parse(out.trim().split("\n").pop()); if (!d.error) page.colorOpts = d; } catch (e) {}
        }, "", 60000);
    }
    // settings.json: the shell (Pal), the apps (WallPalette), kitty & co (apptheme.py, which the
    // shell runs) recolor from it. The swatches redraw once the file is written.
    function setColors(src, style) {
        Cfg.set("colors.source", src);
        Cfg.set("colors.style", style);
        reloadColors.restart();
    }
    Timer { id: reloadColors; interval: 400; onTriggered: page.loadColors() }
    onImageChanged: loadColors()

    function firstNum(v, d) { const n = parseInt(String(v).trim().split(/\s+/)[0]); return isNaN(n) ? d : n }
    function setSwipe(on) {
        swipe = on;
        if (newGestures) {
            const g = Hypr.lines("gesture").filter(x => !/horizontal\s*,\s*workspace/.test(x));
            if (on) g.unshift("3, horizontal, workspace");
            Hypr.setLines("gesture", g);
        } else {
            Hypr.set("gestures:workspace_swipe", on);
        }
    }
    Component.onCompleted: {
        loadColors();
        Hypr.get("decoration:blur:size", v => { if (v !== undefined) page.blur = v });
        Hypr.get("decoration:blur:brightness", v => { if (v !== undefined) page.brightness = v });
        Hypr.get("general:border_size", v => { if (v !== undefined) page.borderSize = v });
        Hypr.get("decoration:rounding", v => { if (v !== undefined) page.rounding = v });
        Hypr.get("animations:enabled", v => { if (v !== undefined) page.animOn = !!v });
        Hypr.json("version", v => {
            if (!v) return;
            page.version = (v.tag || v.version || "").replace(/^v/, "").split("-")[0];
            if (!page.newGestures) Hypr.get("gestures:workspace_swipe", x => { if (x !== undefined) page.swipe = !!x });
            page.rules = Hypr.lines(page.ruleKey);
        });
        Hypr.get("general:layout", v => { if (v) page.layout = v });
        Hypr.get("general:gaps_in", v => { if (v !== undefined) page.gapsIn = page.firstNum(v, 5) });
        Hypr.get("general:gaps_out", v => { if (v !== undefined) page.gapsOut = page.firstNum(v, 10) });
        Hypr.get("decoration:dim_inactive", v => { if (v !== undefined) page.dimInactive = !!v });
        Hypr.get("input:follow_mouse", v => { if (v !== undefined) page.follow = v });
    }

    // a picture to pick: the current one ringed, the earlier ones to go back to
    component Thumb: Rectangle {
        id: th
        required property string path
        property bool current: false
        width: Theme.px(118)
        height: Theme.px(74)
        radius: Theme.rounding
        color: Theme.base
        clip: true
        border.width: current ? Math.max(2, Theme.px(2)) : tm.containsMouse ? 1 : 0
        border.color: current ? Theme.primary : Theme.textFaint
        Image {
            anchors.fill: parent
            anchors.margins: th.border.width
            source: th.path.length ? "file://" + th.path : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Theme.px(240)
        }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; enabled: !th.current; cursorShape: Qt.PointingHandCursor; onClicked: page.setWall(th.path) }
        Tip { target: tm; text: th.path.split("/").pop() }
    }

    // ── wallpaper
    Group {
        width: parent.width
        icon: "image"; text: "wallpaper"; context: page.folder.replace(Sys.home, "~")
        Flow {
            width: parent.width
            spacing: Theme.s2
            Thumb { path: page.image; current: true }
            Repeater {
                model: page.previous
                delegate: Thumb { required property string modelData; path: modelData }
            }
        }
        Item {
            width: parent.width
            height: Theme.control
            Txt {
                text: page.image.length ? page.image.split("/").pop() : "no wallpaper set"
                elide: Text.ElideMiddle
                font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong
                anchors.left: parent.left; anchors.right: wb.left; anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
            }
            Row {
                id: wb
                anchors.right: parent.right
                spacing: Theme.s2
                Button { kind: "outline"; icon: "image"; text: "change…"; onClicked: page.chooseWall() }
                Button { kind: "outline"; icon: "shuffle"; text: "shuffle"; onClicked: page.shuffle() }
            }
        }
        SRow {
            icon: "clock-clockwise"; text: "Rotate wallpaper"; sub: "the shell picks the next picture from the folder"
            Seg {
                model: [{ text: "off" }, { text: "30 min" }, { text: "daily" }]
                currentIndex: ["off", "30m", "daily"].indexOf(Cfg.get("wallpaper.rotate", "off"))
                onActivated: (i) => Cfg.set("wallpaper.rotate", ["off", "30m", "daily"][i])
            }
        }
    }

    // ── colors: Material You, from the wallpaper or a basic color, in a style
    Group {
        width: parent.width
        icon: "paint-bucket"; text: "colors"; context: "the shell, the shade apps, kitty, neovim, rofi and the bars"
        Section {
            width: parent.width; icon: "palette"; text: "palette"; context: "in use now"
            Button { compact: true; icon: "arrows-clockwise"; tip: "extract again"; onClicked: WallPalette.refresh() }
        }
        Row {
            width: parent.width
            spacing: Theme.px(6)
            Repeater {
                model: [["primary", Theme.primary], ["secondary", Theme.secondary], ["tertiary", Theme.tertiary], ["ink", Theme.primaryInk],
                        ["text", Theme.textPrimary], ["muted", Theme.textFaint], ["outline", Theme.border], ["ground", Theme.base]]
                delegate: Column {
                    required property var modelData
                    width: (parent.width - Theme.px(6) * 7) / 8
                    spacing: Theme.px(4)
                    Rectangle { width: parent.width; height: Theme.px(30); radius: Theme.px(3); color: modelData[1]; border.width: 1; border.color: Theme.hair
                        MouseArea { id: sw; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sys.copy(String(modelData[1])); Ui.toast("copied " + modelData[1]) } }
                        Tip { target: sw; text: String(modelData[1]) + " · click to copy" } }
                    Txt { width: parent.width; elide: Text.ElideRight; text: modelData[0]; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
                }
            }
        }
        Flow {
            width: parent.width
            spacing: page.gap
            Repeater {
                // wallpaper colors · basic colors · styles: the same discs, the same spacing
                model: [
                    { title: "wallpaper colors", list: page.colorOpts ? page.colorOpts.wallpaper : [], kind: "source" },
                    { title: "basic colors", list: page.colorOpts ? page.colorOpts.basic : [], kind: "source" },
                    { title: "style", list: page.colorOpts ? page.colorOpts.styles : [], kind: "style" }]
                delegate: Column {
                    id: grp
                    required property var modelData
                    spacing: Theme.s2
                    Txt { text: modelData.title; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
                    Row {
                        spacing: Theme.px(6)
                        Repeater {
                            model: modelData.list
                            delegate: Swatch {
                                required property var modelData
                                required property int index
                                readonly property bool isStyle: grp.modelData.kind === "style"
                                colors: modelData
                                on: isStyle ? page.colorStyle === modelData.style : page.colorSource === modelData.source
                                tip: isStyle ? ({ tonal: "tonal: calm, the default", vibrant: "vibrant: the color turned up", expressive: "expressive: hues turned, playful", neutral: "neutral: barely tinted", mono: "monochrome: grays" })[modelData.style] || modelData.style
                                   : modelData.name || (index === 0 ? "the wallpaper's main color" : "from the wallpaper, option " + (index + 1))
                                onClicked: isStyle ? page.setColors(page.colorSource, modelData.style) : page.setColors(modelData.source, page.colorStyle)
                            }
                        }
                    }
                }
            }
        }
    }

    // ── two columns, each as tall as its own groups: the look of things | how windows behave
    Flow {
        width: parent.width
        spacing: page.gap
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "drop-half"; text: "glass"; context: "windows, the frame and the shell"
                Slide {
                    icon: "drop"; text: "Blur"; from: 0; to: 20; value: page.blur
                    format: (v) => Math.round(v) + " px"
                    onDone: (v) => { page.blur = v; Hypr.set("decoration:blur:size", Math.round(v)); Cfg.set("glass.blur", Math.round(v)) }
                }
                Slide {
                    icon: "circle-half"; text: "Brightness behind glass"; from: 0; to: 100; value: page.brightness * 100
                    format: (v) => Math.round(v) + " %"
                    onDone: (v) => { page.brightness = v / 100; Hypr.set("decoration:blur:brightness", (v / 100).toFixed(2)); Cfg.set("glass.brightness", Number((v / 100).toFixed(2))) }
                }
                SRow {
                    icon: "sparkle"; text: "Reveal on hover"; sub: "soft light that follows the pointer (shell)"
                    Toggle { on: Cfg.get("glass.reveal", true); onToggled: (v) => Cfg.set("glass.reveal", v) }
                }
            }
            Group {
                width: parent.width
                icon: "square"; text: "outline and corners"
                Slide {
                    icon: "square"; text: "Outline"; from: 0; to: 4; value: page.borderSize
                    format: (v) => Math.round(v) + " px"
                    onDone: (v) => { page.borderSize = Math.round(v); Hypr.set("general:border_size", page.borderSize); Cfg.set("glass.border", page.borderSize) }
                }
                SRow {
                    icon: "paint-brush"; text: "Outline color"
                    Row {
                        spacing: Theme.px(6)
                        anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            // the gray default, the palette's roles (they follow the wallpaper), plain colors
                            model: [["default", "#959ba4", "gray (default)"], ["primary", Theme.primary, "primary"], ["secondary", Theme.secondary, "secondary"],
                                    ["tertiary", Theme.tertiary, "tertiary"], ["#e8e8e8", "#e8e8e8", "white"], ["#e06c75", "#e06c75", "red"], ["#61afef", "#61afef", "blue"]]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool on: Cfg.get("glass.borderColor", "default") === modelData[0]
                                width: Theme.px(24); height: width; radius: width / 2
                                color: "transparent"
                                border.width: on ? Math.max(2, Theme.px(2)) : oc.containsMouse ? 1 : 0
                                border.color: on ? Theme.textPrimary : Theme.textFaint
                                Rectangle { anchors.fill: parent; anchors.margins: Theme.px(4); radius: width / 2; color: modelData[1] }
                                MouseArea { id: oc; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Cfg.set("glass.borderColor", modelData[0]) }
                                Tip { target: oc; text: modelData[2] }
                            }
                        }
                    }
                }
                Slide {
                    icon: "corners-in"; text: "Corner radius"; from: 0; to: 12; value: page.rounding
                    format: (v) => Math.round(v) + " px"
                    onDone: (v) => { page.rounding = Math.round(v); Hypr.set("decoration:rounding", page.rounding); Cfg.set("glass.rounding", page.rounding) }
                }
            }
            Group {
                width: parent.width
                icon: "text-aa"; text: "type"; context: "apps, the shell and the bars"
                SRow {
                    icon: "text-t"; text: "Font"
                    Drop {
                        width: Theme.px(200)
                        options: Sys.fonts(true)
                        current: Store.font
                        onPicked: (i, v) => { Store.font = v; Ui.toast("font: " + v + " (open shade apps pick it up when reopened)") }
                    }
                }
                Slide {
                    icon: "text-aa"; text: "Default font size"; from: 9; to: 18; value: Store.fontSize
                    format: (v) => Math.round(v) + " px"
                    onDone: (v) => {
                        Store.fontSize = Math.round(v);
                        // other apps: GTK and Qt (qt6ct) take it in points (12 px ≈ 11 pt, their default)
                        Sys.run(["python3", Sys.home + "/.config/quickshell/shade/scripts/fontsize.py", String(Math.round(v))]);
                    }
                }
                Rectangle {
                    width: parent.width
                    height: Theme.px(38)
                    radius: Theme.rControl
                    color: Qt.rgba(0, 0, 0, 0.18)
                    Row {
                        id: wr
                        anchors.left: parent.left; anchors.leftMargin: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(14)
                        Repeater {
                            // the Theme ladder (wBody / wStrong / wHeavy), drawn in the chosen font
                            model: [["SemiBold", Theme.wBody], ["Bold", Theme.wStrong], ["ExtraBold", Theme.wHeavy]]
                            delegate: Txt { required property var modelData; text: modelData[0]; font.weight: modelData[1] }
                        }
                    }
                    Txt { visible: parent.width - Theme.s3 * 3 - implicitWidth >= wr.implicitWidth; text: "weights in use"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
            Group {
                width: parent.width
                icon: "squares-four"; text: "windows"; context: page.version.length ? "Hyprland " + page.version : "Hyprland"
                SRow {
                    icon: "layout"; text: "Layout"; sub: page.layout === "master" ? "one big window, the rest stacked" : "each new window splits the focused one"
                    Seg {
                        model: [{ text: "dwindle" }, { text: "master" }]
                        currentIndex: page.layout === "master" ? 1 : 0
                        onActivated: (i) => { page.layout = ["dwindle", "master"][i]; Hypr.set("general:layout", page.layout) }
                    }
                }
                Slide { icon: "arrows-in-line-horizontal"; text: "Gaps between windows"; from: 0; to: 30; value: page.gapsIn
                    format: (v) => Math.round(v) + " px"; onDone: (v) => { page.gapsIn = v; Hypr.set("general:gaps_in", Math.round(v)) } }
                Slide { icon: "frame-corners"; text: "Gaps to the frame"; from: 0; to: 40; value: page.gapsOut
                    format: (v) => Math.round(v) + " px"; onDone: (v) => { page.gapsOut = v; Hypr.set("general:gaps_out", Math.round(v)) } }
                SRow { icon: "circle-half"; text: "Dim inactive windows"
                    Toggle { on: page.dimInactive; onToggled: (v) => { page.dimInactive = v; Hypr.set("decoration:dim_inactive", v) } } }
                SRow { icon: "cursor"; text: "Focus follows the mouse"
                    Toggle { on: page.follow === 1; onToggled: (v) => { page.follow = v ? 1 : 0; Hypr.set("input:follow_mouse", page.follow) } } }
            }
            Group {
                width: parent.width
                icon: "stack"; text: "workspaces"
                Slide {
                    icon: "hash"; text: "Workspaces"; sub: "numbers on the side bar"; from: 1; to: 10
                    value: Cfg.get("workspaces.count", 4)
                    format: (v) => Math.round(v) + ""
                    onDone: (v) => Cfg.set("workspaces.count", Math.round(v))
                }
                SRow { icon: "hand-swipe-right"; text: "Swipe with 3 fingers"; sub: "on the touchpad, sideways"
                    Toggle { on: page.swipe; onToggled: (v) => page.setSwipe(v) } }
            }
        }
    }

    // ── animations: Hyprland's, every one on the same curve
    Group {
        width: parent.width
        icon: "person-simple-run"; text: "animations"; context: "windows, workspaces, pop-ups and the shell"
        Flow {
            width: parent.width
            spacing: page.gap
            Column {
                width: page.half
                spacing: Theme.s2
                SRow {
                    icon: "play"; text: "Animations"
                    Toggle { on: page.animOn; onToggled: (v) => { page.animOn = v; page.applyAnim() } }
                }
                Slide {
                    enabled: page.animOn
                    icon: "timer"; text: "Duration"; from: 1; to: 10; value: page.speed
                    format: (v) => Math.round(v) * 100 + " ms"
                    onDone: (v) => { page.speed = Math.round(v); page.applyAnim() }
                }
                SRow {
                    enabled: page.animOn; opacity: enabled ? 1 : 0.45
                    icon: "app-window"; text: "Windows open"
                    Seg {
                        readonly property var keys: ["slide", "popin 80%", "gnomed"]
                        model: [{ text: "slide" }, { text: "pop in" }, { text: "genie" }]
                        currentIndex: Math.max(0, keys.indexOf(page.winStyle))
                        onActivated: (i) => { page.winStyle = keys[i]; page.applyAnim() }
                    }
                }
                SRow {
                    enabled: page.animOn; opacity: enabled ? 1 : 0.45
                    icon: "arrows-left-right"; text: "Workspaces"
                    Seg {
                        readonly property var keys: ["slide", "slidevert", "fade", "slidefade 20%", "none"]
                        model: [{ text: "slide" }, { text: "up" }, { text: "fade" }, { text: "both" }, { text: "none" }]
                        currentIndex: Math.max(0, keys.indexOf(page.wsStyle))
                        onActivated: (i) => { page.wsStyle = keys[i]; page.applyAnim() }
                    }
                }
                SRow {
                    enabled: page.animOn; opacity: enabled ? 1 : 0.45
                    icon: "stack-simple"; text: "Pop-ups and panels"
                    Seg {
                        readonly property var keys: ["fade", "slide", "popin 90%"]
                        model: [{ text: "fade" }, { text: "slide" }, { text: "pop in" }]
                        currentIndex: Math.max(0, keys.indexOf(page.layerStyle))
                        onActivated: (i) => { page.layerStyle = keys[i]; page.applyAnim() }
                    }
                }
            }
            Column {
                width: page.half
                spacing: Theme.s2
                enabled: page.animOn
                opacity: enabled ? 1 : 0.45
                Item {
                    width: parent.width
                    height: Theme.control
                    Txt { text: "Curve"; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
                    Seg {
                        anchors.right: parent.right
                        model: page.presets.map(p => ({ text: p.text }))
                        currentIndex: page.preset
                        onActivated: (i) => { const c = page.presets[i].c; page.cx1 = c[0]; page.cy1 = c[1]; page.cx2 = c[2]; page.cy2 = c[3]; page.applyAnim() }
                    }
                }
                CurveEdit {
                    width: Math.min(parent.width, Theme.px(320))
                    x1: page.cx1; y1: page.cy1; x2: page.cx2; y2: page.cy2
                    onEdited: (a, b, c, d) => { page.cx1 = a; page.cy1 = b; page.cx2 = c; page.cy2 = d; page.applyAnim() }
                }
                Txt {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: page.preset < 0 ? "custom: " + [page.cx1, page.cy1, page.cx2, page.cy2].join(", ") : "drag the handles to make your own"
                    color: Theme.textFaint; font.pixelSize: Theme.fsCaption
                }
            }
        }
    }

    // ── the bars
    Group {
        width: parent.width
        icon: "rows"; text: "bars"; context: "drag modules between the bars; apply to save"
        BarLayout { width: parent.width; wallpaper: page.image }
        SRow {
            icon: "clock"; text: "Seconds in the clock"
            Toggle { on: Cfg.get("bar.seconds", false); onToggled: (v) => Cfg.set("bar.seconds", v) }
        }
    }

    // ── window rules
    Group {
        width: parent.width
        icon: "list-checks"; text: "window rules"; context: page.rules.length + " kept here"
        Repeater {
            model: page.rules
            delegate: SRow {
                required property string modelData
                required property int index
                readonly property var parts: modelData.split(",")
                tile: true
                icon: "app-window"
                tint: Theme.secondary
                text: parts.slice(1).join(",").trim() || modelData
                sub: parts[0].trim()
                Button {
                    compact: true; icon: "trash"; kind: "danger"; tip: "remove this rule"
                    onClicked: { const r = page.rules.filter((x, i) => i !== index); Hypr.setLines(page.ruleKey, r); page.rules = r }
                }
            }
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            Field {
                id: newRule
                width: parent.width - addRule.width - Theme.s2
                icon: "plus"
                placeholder: "workspace 4, class:^(shade-organizer)$"
                onAccepted: addRule.clicked()
            }
            Button {
                id: addRule
                kind: "outline"; text: "add rule"
                onClicked: {
                    const t = newRule.text.trim();
                    if (!t.length) return;
                    const r = page.rules.concat([t]);
                    Hypr.setLines(page.ruleKey, r);
                    page.rules = r;
                    newRule.text = "";
                }
            }
        }
        Note { text: "A rule is “what, which windows”: float, class:^(pavucontrol)$ · workspace 2, class:^(firefox)$. Rules in hyprland.lua itself still apply." }
    }
    HyprNote {}
}
