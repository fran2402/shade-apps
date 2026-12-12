import QtQuick
import Shade
import ShadeSettings

// Pointer and touchpad (Hyprland input:* and input:touchpad:*), the cursor theme and size
// (hyprctl setcursor now; env lines so apps started later agree).
Page {
    id: page
    icon: "mouse-simple"
    title: "Mouse & touchpad"
    sub: (touchpads.length ? touchpads.length + " touchpad · " : "") + mice.length + (mice.length === 1 ? " pointer" : " pointers")

    property var mice: []
    property var touchpads: []
    property real sens: 0
    property string accel: ""
    property bool natural: false
    property bool leftHanded: false
    property bool tpNatural: true
    property bool tap: true
    property bool dwt: true
    property real scrollFactor: 1
    property bool clickFinger: false
    property bool hideOnType: false
    property var themes: []
    property var previews: ({})      // theme → { arrow, hand, text, busy }: PNG paths
    readonly property var sizes: [16, 20, 24, 28, 32, 40, 48, 56, 64]
    property string theme: Cfg.get("cursor.theme", "")
    property int size: Cfg.get("cursor.size", 24)

    function loadThemes() {
        const out = [];
        for (const base of [Sys.home + "/.local/share/icons", Sys.home + "/.icons", "/usr/share/icons"]) {
            for (const d of Sys.list(base, [], true)) {
                if (Sys.isDir(base + "/" + d + "/cursors") && out.indexOf(d) < 0) out.push(d);
            }
        }
        themes = out.sort();
        // each theme's arrow, hand, text and busy cursors, drawn from its files
        for (const t of themes)
            Sys.run(["python3", Sys.home + "/.config/quickshell/shade/scripts/xcursor.py", t, "48"], function (code, o) {
                try { const d = JSON.parse(o.trim().split("\n").pop()); const all = Object.assign({}, page.previews); all[t] = d; page.previews = all; } catch (e) {}
            });
        if (!theme.length) {
            const env = Hypr.lines("env").find(e => /^\s*XCURSOR_THEME\s*,/.test(e));
            theme = env ? env.split(",")[1].trim() : (Sys.read(Sys.home + "/.icons/default/index.theme").match(/Inherits=(.*)/) || [0, "Adwaita"])[1].trim();
        }
    }
    function applyCursor() {
        Cfg.set("cursor.theme", theme);
        Cfg.set("cursor.size", size);
        Sys.run(["hyprctl", "setcursor", theme, String(size)]);
        let env = Hypr.lines("env").filter(e => !/^\s*(XCURSOR_THEME|XCURSOR_SIZE|HYPRCURSOR_SIZE)\s*,/.test(e));
        env = env.concat(["XCURSOR_THEME," + theme, "XCURSOR_SIZE," + size, "HYPRCURSOR_SIZE," + size]);
        Hypr.setLines("env", env);
        Sys.run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", theme]);
        Sys.run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", String(size)]);
    }

    Component.onCompleted: {
        loadThemes();
        Hypr.json("devices", d => {
            if (!d) return;
            const all = d.mice || [];
            page.touchpads = all.filter(m => /touchpad|trackpad|synaptics|elan/i.test(m.name));
            page.mice = all.filter(m => page.touchpads.indexOf(m) < 0 && !/consumer|system control|hotkey/i.test(m.name));
        });
        Hypr.get("input:sensitivity", v => { if (v !== undefined) page.sens = v });
        Hypr.get("input:accel_profile", v => { page.accel = v || "" });
        Hypr.get("input:natural_scroll", v => { page.natural = !!v });
        Hypr.get("input:left_handed", v => { page.leftHanded = !!v });
        Hypr.get("input:touchpad:natural_scroll", v => { page.tpNatural = !!v });
        Hypr.get("input:touchpad:tap-to-click", v => { if (v !== undefined) page.tap = !!v });
        Hypr.get("input:touchpad:disable_while_typing", v => { if (v !== undefined) page.dwt = !!v });
        Hypr.get("input:touchpad:scroll_factor", v => { if (v) page.scrollFactor = v });
        Hypr.get("input:touchpad:clickfinger_behavior", v => { page.clickFinger = !!v });
        Hypr.get("cursor:hide_on_key_press", v => { page.hideOnType = !!v });
    }

    // two panes: what you move it with | what you see
    Flow {
        width: parent.width
        spacing: page.gap
        Column {
        width: page.half
        spacing: Theme.px(18)
        Group {
            width: parent.width
            icon: "mouse-simple"; text: "pointer"; context: page.mice.map(m => m.name).slice(0, 2).join(", ")
            Slide { icon: "gauge"; text: "Speed"; from: -1; to: 1; step: 0.05; value: page.sens
                format: (v) => (v > 0 ? "+" : "") + v.toFixed(2); onDone: (v) => { page.sens = v; Hypr.set("input:sensitivity", Number(v.toFixed(2))) } }
            SRow {
                icon: "trend-up"; text: "Acceleration"; sub: "flat moves the same distance however fast you go"
                Seg {
                    model: [{ text: "default" }, { text: "adaptive" }, { text: "flat" }]
                    currentIndex: Math.max(0, ["", "adaptive", "flat"].indexOf(page.accel))
                    onActivated: (i) => { page.accel = ["", "adaptive", "flat"][i]; Hypr.set("input:accel_profile", page.accel) }
                }
            }
            SRow { icon: "arrows-down-up"; text: "Natural scrolling"; sub: "content follows the wheel"
                Toggle { on: page.natural; onToggled: (v) => { page.natural = v; Hypr.set("input:natural_scroll", v) } } }
            SRow { icon: "hand"; text: "Left-handed"; sub: "swap the buttons"
                Toggle { on: page.leftHanded; onToggled: (v) => { page.leftHanded = v; Hypr.set("input:left_handed", v) } } }
        }
        Group {
            width: parent.width
            icon: "hand-pointing"; text: "touchpad"; context: page.touchpads.length ? page.touchpads[0].name : "none found"
            SRow { icon: "hand-tap"; text: "Tap to click"
                Toggle { on: page.tap; onToggled: (v) => { page.tap = v; Hypr.set("input:touchpad:tap-to-click", v) } } }
            SRow { icon: "arrows-down-up"; text: "Natural scrolling"
                Toggle { on: page.tpNatural; onToggled: (v) => { page.tpNatural = v; Hypr.set("input:touchpad:natural_scroll", v) } } }
            SRow { icon: "keyboard"; text: "Off while typing"
                Toggle { on: page.dwt; onToggled: (v) => { page.dwt = v; Hypr.set("input:touchpad:disable_while_typing", v) } } }
            SRow {
                icon: "cursor-click"; text: "Right click"; sub: page.clickFinger ? "click with two fingers" : "click the bottom-right corner"
                Seg {
                    model: [{ text: "corner" }, { text: "two fingers" }]
                    currentIndex: page.clickFinger ? 1 : 0
                    onActivated: (i) => { page.clickFinger = i === 1; Hypr.set("input:touchpad:clickfinger_behavior", page.clickFinger) }
                }
            }
            Slide { icon: "scroll"; text: "Scroll speed"; from: 0.2; to: 2; step: 0.05; value: page.scrollFactor
                format: (v) => v.toFixed(2) + "×"; onDone: (v) => { page.scrollFactor = v; Hypr.set("input:touchpad:scroll_factor", Number(v.toFixed(2))) } }
        }
        }

    Group {
        width: page.half
        icon: "cursor"; text: "cursor"; context: page.theme + " · " + page.size + " px"
        // the cursor in use, at its size
        Rectangle {
            width: parent.width
            height: Theme.px(96)
            radius: Theme.rControl
            color: Qt.rgba(0, 0, 0, 0.18)
            border.width: 1; border.color: Theme.line
            Row {
                anchors.centerIn: parent
                spacing: Theme.px(36)
                Repeater {
                    model: ["arrow", "hand", "text", "busy"]
                    delegate: Column {
                        required property string modelData
                        spacing: Theme.px(6)
                        Item {
                            width: Theme.px(64); height: Theme.px(64)
                            Image {
                                anchors.centerIn: parent
                                readonly property var p: page.previews[page.theme] || {}
                                source: p[modelData] ? "file://" + p[modelData] : ""
                                width: Math.round(page.size * 64 / 48); height: width
                                smooth: true
                                fillMode: Image.PreserveAspectFit
                            }
                        }
                        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: modelData; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                    }
                }
            }
        }
        Slide {
            icon: "arrows-out-simple"; text: "Cursor size"
            from: 0; to: page.sizes.length - 1; step: 1
            value: Math.max(0, page.sizes.indexOf(page.size) >= 0 ? page.sizes.indexOf(page.size) : page.sizes.findIndex(x => x >= page.size))
            format: (v) => page.sizes[Math.round(v)] + " px"
            onMoved: (v) => page.size = page.sizes[Math.round(v)]
            onDone: (v) => { page.size = page.sizes[Math.round(v)]; page.applyCursor() }
        }
        Txt { text: "Theme"; font.weight: Theme.wStrong }
        Flow {
            width: parent.width
            spacing: Theme.s2
            Repeater {
                model: page.themes
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool on: modelData === page.theme
                    readonly property var p: page.previews[modelData] || {}
                    width: (parent.width - Theme.s2) / 2; height: Theme.px(84)
                    radius: Theme.rControl
                    color: ma.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.18)
                    border.width: on ? 2 : 1
                    border.color: on ? Theme.primary : Theme.line
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Theme.px(12)
                        spacing: Theme.px(8)
                        Repeater {
                            model: ["arrow", "hand", "text", "busy"]
                            delegate: Image {
                                required property string modelData
                                width: Theme.px(28); height: width
                                source: parent.parent.p[modelData] ? "file://" + parent.parent.p[modelData] : ""
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
                        }
                    }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(10)
                        width: parent.width - Theme.px(12); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: modelData; color: on ? Theme.textPrimary : Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: on ? Theme.wStrong : Theme.wBody }
                    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { page.theme = modelData; page.applyCursor() } }
                }
            }
        }
        SRow { icon: "eye-slash"; text: "Hide the cursor while typing"
            Toggle { on: page.hideOnType; onToggled: (v) => { page.hideOnType = v; Hypr.set("cursor:hide_on_key_press", v) } } }
    }
    }
    HyprNote {}
}
