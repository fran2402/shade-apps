import QtQuick
import Shade
import ShadeSettings

// The picture and the colors: the wallpaper (the wall shell's wall/config.json: image, the frame's
// blur and darkening), where the palette comes from (Material You: a seed and a style, through
// wallcolors.py), its fine tuning and any role set by hand (settings.json colors.*).
Page {
    id: page
    icon: "palette"
    title: "Color"
    resetKeys: ["colors.", "wallpaper."]
    readonly property string wallConf: Sys.home + "/.config/quickshell/wall/config.json"
    property var wall: Sys.readJson(wallConf) || ({})
    readonly property string image: Sys.expand(wall.image || "")
    readonly property string folder: image.length ? image.slice(0, image.lastIndexOf("/")) : Sys.home + "/Pictures"
    readonly property var pics: Sys.list(folder, ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"])
    // the pictures shown before, newest first (the wall shell keeps the list)
    property var history: (Sys.readJson(Sys.home + "/.cache/shade/wall-history.json") || []).map(p => Sys.expand(p))
    readonly property var previous: history.filter(p => p !== image && Sys.exists(p)).slice(0, 3)
    readonly property var over: Cfg.get("colors.overrides", ({})) || ({})
    function setOverride(role, spec) {
        const o = Object.assign({}, over);
        if (spec === undefined) delete o[Col.themeKey[role]]; else o[Col.themeKey[role]] = Col.hex(Col.resolve(spec));
        Cfg.set("colors.overrides", o);
        reloadColors.restart();
    }
    function tune(key, value) { Cfg.set(key, value); reloadColors.restart() }
    function wallSet(changes) { wall = Cfg.setWall(changes) }
    readonly property string srcMode: /^#/.test(colorSource) ? (colorOpts && colorOpts.basic.some(b => b.source === colorSource) ? "basic" : "custom") : "wallpaper"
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
        const others = pics.filter(f => folder + "/" + f !== image);
        if (!others.length) { Ui.toast("no other pictures in " + folder.replace(Sys.home, "~"), true); return; }
        setWall(folder + "/" + others[Math.floor(Math.random() * others.length)]);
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
    // the custom seed as hue / saturation / lightness (the stored text is "#rrggbb")
    // the tab: Colors (ready-made) or Custom; it opens on what is in use
    property string tabView: ""
    readonly property string tab: tabView.length ? tabView : srcMode === "custom" ? "custom" : "colors"
    readonly property var styleNames: ({ tonal: "tonal spot", mono: "monochrome" })
    function styleName(st) { return styleNames[st] || st }
    readonly property var styleTip: ({ tonal: "calm, the default", vibrant: "the color turned up", expressive: "hues turned, playful",
        fidelity: "the color as it is", content: "the color and a neighbor", rainbow: "bright accents, gray surfaces",
        "fruit salad": "hues turned, colorful", neutral: "barely tinted", mono: "grays only" })
    // a custom color starts from the accent in use
    function setCustom() { setColors(Col.hex(Theme.primary), colorStyle) }
    property string editRole: ""         // the palette role being set by hand

    Timer { id: reloadColors; interval: 400; onTriggered: page.loadColors() }
    onImageChanged: loadColors()
    Component.onCompleted: loadColors()

    // one scheme: a circle where its primary, secondary and tertiary run into each other
    component Swatch: Item {
        id: sw
        property var scheme
        property string tip
        readonly property bool on: page.colorSource === scheme.source && page.colorStyle === scheme.style
        width: Theme.px(52); height: width
        Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 2; border.color: sw.on ? Theme.textPrimary : swm.containsMouse ? Theme.line : "transparent" }
        Canvas {
            id: cv
            anchors.fill: parent; anchors.margins: Theme.px(5)
            readonly property var cols: [sw.scheme.primary, sw.scheme.secondary, sw.scheme.tertiary]
            onColsChanged: requestPaint()
            onPaint: {
                // the three accents run into each other: primary top left, tertiary bottom right
                const g = getContext("2d"), r = width / 2;
                g.reset();
                const gr = g.createLinearGradient(0, 0, width, height);
                gr.addColorStop(0.1, cols[0]); gr.addColorStop(0.5, cols[1]); gr.addColorStop(0.9, cols[2]);
                g.beginPath(); g.arc(r, r, r, 0, 2 * Math.PI); g.closePath();
                g.fillStyle = gr; g.fill();
            }
        }
        Rectangle { visible: sw.on; anchors.centerIn: parent; width: Theme.px(20); height: width; radius: width / 2; color: sw.scheme.base
            Icon { anchors.centerIn: parent; name: "check"; size: Theme.px(12); color: sw.scheme.primary } }
        MouseArea { id: swm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: page.setColors(sw.scheme.source, sw.scheme.style) }
        Tip { target: swm; text: sw.tip }
    }

    component Thumb: Rectangle {
        id: th
        property string path
        property bool current: false
        property string label
        property string icon
        signal picked()
        width: (wthumbs.width - wthumbs.spacing * 3) / 4
        height: width * 0.62
        radius: Theme.rControl
        color: path.length ? Theme.base : "transparent"
        clip: true
        border.width: current ? 2 : 1
        border.color: current ? Theme.primary : path.length ? (tm.containsMouse ? Theme.textFaint : "transparent") : Theme.line
        Image {
            anchors.fill: parent; anchors.margins: th.border.width
            visible: th.path.length > 0
            source: th.path.length ? "file://" + th.path : ""
            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: Theme.px(260)
        }
        Rectangle { visible: th.current; x: parent.width - width - Theme.px(6); y: Theme.px(6); width: Theme.px(16); height: width; radius: Theme.px(3); color: Theme.primary
            Icon { anchors.centerIn: parent; name: "check"; size: Theme.px(11); color: Theme.primaryInk } }
        Column { visible: !th.path.length; anchors.centerIn: parent; spacing: Theme.px(6)
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: th.icon; size: Theme.px(16); color: tm.containsMouse ? Theme.textPrimary : Theme.textMuted }
            Txt { anchors.horizontalCenter: parent.horizontalCenter; text: Theme.cap(th.label); font.pixelSize: Theme.fsCaption; color: Theme.textMuted } }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; enabled: !th.current; cursorShape: Qt.PointingHandCursor; onClicked: th.picked() }
        Tip { target: tm; text: th.path.length ? th.path.split("/").pop() : "" }
    }

    Masonry {
        Sec {
            icon: "image"; title: "Wallpaper"
            Item {
                width: parent.width; height: Theme.px(34)
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - wb.width - Theme.s3
                    spacing: Theme.px(2)
                    Txt { width: parent.width; elide: Text.ElideMiddle; text: page.image.length ? page.image.split("/").pop() : "no wallpaper set"; color: Theme.textPrimary; font.weight: Theme.wStrong }
                    Txt { width: parent.width; elide: Text.ElideMiddle; text: page.folder.replace(Sys.home, "~") + " · " + Ui.plural(page.pics.length, "picture"); font.pixelSize: Theme.fsCaption; color: Theme.textFaint }
                }
                Btns { id: wb; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    model: [{ n: "choose…", icon: "folder-open", act: () => page.chooseWall() }, { n: "shuffle", icon: "shuffle", act: () => page.shuffle() }] }
            }
            Row {
                id: wthumbs
                width: parent.width; spacing: Theme.px(8)
                Thumb { path: page.image; current: true }
                Repeater { model: page.previous; Thumb { required property string modelData; path: modelData; onPicked: page.setWall(modelData) } }
                Thumb { visible: page.previous.length < 3; icon: "plus"; label: "add"; onPicked: page.chooseWall() }
            }
            Choice { icon: "clock-clockwise"; title: "Change automatically"; stacked: true; current: Cfg.get("wallpaper.rotate", "off")
                options: [{ n: "never", v: "off" }, { n: "every 30 min", v: "30m" }, { n: "daily", v: "daily" }, { n: "at login", v: "login" }]
                onPicked: (v) => Cfg.set("wallpaper.rotate", v) }
        }
        Sec {
            icon: "frame-corners"; title: "Around the frame"; note: "live blur, as windows"
            WallTrack { text: "Darken"; image: page.image; to: 60; value: (page.wall.dim || 0) * 100; resetTo: 0
                onDone: (v) => page.wallSet({ dim: Math.round(v) / 100 }) }
        }
        Sec {
            icon: "paint-bucket"; title: "Color scheme"
            // as a Material You phone has it: ready-made schemes, or a color of your own in a style
            Opts { width: parent.width; fill: true; current: page.tab
                options: [{ n: "colors", icon: "swatches" }, { n: "custom", icon: "drop-half" }]
                onPicked: (v) => { page.tabView = v; if (v === "custom" && page.srcMode !== "custom") page.setCustom() } }
            Column {
                visible: page.tab === "colors"
                width: parent.width; spacing: Theme.px(10)
                Txt { text: "Wallpaper colors"; font.weight: Theme.wStrong; color: Theme.textBody }
                Flow { width: parent.width; spacing: Theme.px(10)
                    Repeater { model: page.colorOpts ? page.colorOpts.wallpaper : []
                        Swatch { required property var modelData; scheme: modelData
                                 tip: (modelData.source === "wallpaper" ? "main color" : "color " + (+modelData.source.split(":")[1] + 1)) + " · " + page.styleName(modelData.style) } } }
                Item { width: 1; height: Theme.px(2) }
                Txt { text: "Basic colors"; font.weight: Theme.wStrong; color: Theme.textBody }
                Flow { width: parent.width; spacing: Theme.px(10)
                    Repeater { model: page.colorOpts ? page.colorOpts.basic : []
                        Swatch { required property var modelData; scheme: modelData; tip: modelData.name } } }
            }
            Column {
                visible: page.tab === "custom"
                width: parent.width; spacing: Theme.px(8)
                ColorEdit { width: parent.width; roles: false; alpha: false
                    spec: page.srcMode === "custom" ? page.colorSource : Col.hex(Theme.primary)
                    onEdited: (x) => page.setColors(x, page.colorStyle) }
                Item { width: 1; height: Theme.px(4) }
                Txt { text: "Style"; font.weight: Theme.wStrong; color: Theme.textBody }
                Flow { width: parent.width; spacing: Theme.px(10)
                    Repeater { model: page.colorOpts && page.srcMode === "custom" ? page.colorOpts.styles : []
                        Column { required property var modelData; spacing: Theme.px(4)
                            Swatch { scheme: parent.modelData; tip: page.styleTip[parent.modelData.style] || "" }
                            Txt { anchors.horizontalCenter: parent.horizontalCenter; text: Theme.cap(page.styleName(parent.modelData.style)); font.pixelSize: Theme.fsMicro; color: Theme.textFaint } } } }
            }
        }
        Sec {
            icon: "sliders-horizontal"; title: "Fine-tuning"
            // colorfulness and lightness: the track is the accents themselves at every step
            PaletteTrack { text: "Colorfulness"; from: 40; to: 160; step: 5; slices: 12; value: Cfg.get("colors.chroma", 1) * 100; resetTo: 100
                tone: (c, v) => [c[0], c[1] / Cfg.get("colors.chroma", 1) * v / 100, c[2]]
                format: (v) => Math.round(v) + " %"; onDone: (v) => page.tune("colors.chroma", Math.round(v) / 100) }
            PaletteTrack { text: "Lightness"; from: -8; to: 8; discrete: false; value: Cfg.get("colors.lightness", 0) * 100; resetTo: 0
                tone: (c, v) => [c[0] + v / 100 - Cfg.get("colors.lightness", 0), c[1], c[2]]
                format: (v) => (v > 0 ? "+" : "") + Math.round(v); onDone: (v) => page.tune("colors.lightness", Math.round(v) / 100) }
            // the hue shifts, as circles: each rim in the colors the role would get
            Rectangle {
                width: parent.width
                height: rings.height + Theme.px(28)
                radius: Theme.rControl
                color: Theme.inner
                Row {
                    id: rings
                    readonly property real each: Math.min(Theme.px(150), (parent.width - Theme.px(28) - spacing) / 2)
                    anchors.centerIn: parent
                    spacing: Theme.px(28)
                    HueRing { size: rings.each; title: "Secondary hue"; color: Theme.secondary; enabled: page.over.secondary === undefined; opacity: enabled ? 1 : 0.4
                              from: -90; to: 90; turned: Cfg.get("colors.secondaryTurn", 0)
                              onDone: (v) => page.tune("colors.secondaryTurn", Math.round(v)) }
                    HueRing { size: rings.each; title: "Tertiary hue"; color: Theme.tertiary; enabled: page.over.tertiary === undefined; opacity: enabled ? 1 : 0.4
                              from: -180; to: 180; turned: Cfg.get("colors.tertiaryTurn", 0)
                              onDone: (v) => page.tune("colors.tertiaryTurn", Math.round(v)) }
                }
            }
            Choice { icon: "moon"; title: "Background"; current: Cfg.get("colors.ground", "dark")
                options: ["dark", "deeper", "black"]; onPicked: (v) => page.tune("colors.ground", v) }
            Choice { icon: "circle-half"; title: "Contrast"; current: Cfg.get("colors.contrast", "standard")
                options: ["standard", "more", "most"]; onPicked: (v) => page.tune("colors.contrast", v) }
        }
        Sec {
            icon: "swatches"; title: "Palette"; note: Object.keys(page.over).length ? Object.keys(page.over).length + " set by hand" : "click a color to set it by hand"
            Grid {
                id: pal
                width: parent.width
                columns: width < Theme.px(400) ? 4 : 6
                spacing: Theme.px(8)
                Repeater {
                    model: Col.roles
                    delegate: Column {
                        id: rc
                        required property var modelData
                        readonly property string key: Col.themeKey[modelData[0]] || ""
                        readonly property bool own: key.length > 0 && page.over[key] !== undefined
                        width: (pal.width - pal.spacing * (pal.columns - 1)) / pal.columns
                        spacing: Theme.px(3)
                        Rectangle {
                            width: parent.width; height: Theme.px(34); radius: Theme.rControl; color: Col.role(rc.modelData[0])
                            border.width: rc.own || page.editRole === rc.modelData[0] ? 2 : 1; border.color: page.editRole === rc.modelData[0] ? Theme.primary : rc.own ? Theme.textPrimary : Theme.hair
                            MouseArea {
                                id: sw; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!rc.key.length) { Sys.copy(Col.hex(parent.color)); Ui.toast("copied " + Col.hex(parent.color) + " (the outline is set under Glass & windows)"); return; }
                                    page.editRole = page.editRole === rc.modelData[0] ? "" : rc.modelData[0];
                                }
                            }
                            Tip { target: sw; text: rc.modelData[0] + " · " + Col.hex(parent.color) + " · " + rc.modelData[1] }
                        }
                        Item {
                            width: parent.width; height: nameT.implicitHeight
                            Txt { id: nameT; width: parent.width - (resetT.visible ? resetT.width + Theme.px(4) : 0); elide: Text.ElideRight; text: Theme.cap(rc.modelData[0]); color: Theme.textMuted; font.pixelSize: Theme.fsMicro }
                            Txt { id: resetT; visible: rc.own; anchors.right: parent.right; text: "Reset"; color: rtm.containsMouse ? Theme.textPrimary : Theme.primary; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong
                                MouseArea { id: rtm; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.setOverride(rc.modelData[0], undefined) } }
                        }
                    }
                }
            }
            // the role being set by hand, edited right here
            Loader {
                width: parent.width
                active: page.editRole.length > 0
                sourceComponent: Column {
                    spacing: Theme.px(8)
                    Item { width: parent.width; height: Theme.px(18)
                        Txt { text: page.editRole + ": " + ((Col.roles.find(r => r[0] === page.editRole) || ["", ""])[1]); color: Theme.textBody; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
                        Txt { anchors.right: parent.right; text: "Done"; color: dm.containsMouse ? Theme.textPrimary : Theme.primary; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter
                            MouseArea { id: dm; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.editRole = "" } } }
                    ColorEdit { width: parent.width; roles: false; alpha: false
                        spec: Col.hex(Col.role(page.editRole))
                        onEdited: (x) => page.setOverride(page.editRole, x) }
                }
            }
            Btns { visible: Object.keys(page.over).length > 1
                model: [{ n: "reset all to the scheme", icon: "arrow-counter-clockwise", act: () => { Cfg.set("colors.overrides", ({})); reloadColors.restart() } }] }
            // the one colour the wallpaper doesn't set
            Box {
                icon: "sparkle"; iconColor: Theme.ai
                title: "Local AI keeps its own orchid"
                sub: "#e2a6d6, the same with every wallpaper and scheme: it marks only what a model made"
                Rectangle { width: Theme.px(34); height: Theme.px(22); radius: Theme.rControl; color: Theme.ai; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
