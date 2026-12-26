import QtQuick
import Shade
import ShadeSettings

// Pointer and touchpad (Hyprland input:* and input:touchpad:*), the cursor theme and size
// (hyprctl setcursor now; env lines so apps started later agree).
Page {
    id: page
    icon: "mouse-simple"
    title: "Mouse & touchpad"
    resetHypr: ["input:sensitivity", "input:accel_profile", "input:natural_scroll", "input:left_handed", "input:scroll_factor", "input:touchpad:natural_scroll", "input:touchpad:tap-to-click",
                "input:touchpad:tap-and-drag", "input:touchpad:drag_lock", "input:touchpad:disable_while_typing", "input:touchpad:scroll_factor", "input:touchpad:clickfinger_behavior",
                "cursor:hide_on_key_press", "cursor:inactive_timeout", "misc:middle_click_paste"]
    property real mScroll: 1
    property bool tapDrag: true
    property bool dragLock: false
    property bool midPaste: true
    property real curIdle: 0
    property real tpSens: 0
    // Hyprland 0.51+: gestures are `gesture = fingers, direction, action` lines
    property bool swipe: Hypr.lines("gesture").some(g => /^\s*3\s*,\s*horizontal\s*,\s*workspace/.test(g))
    function setSwipe(on) {
        const rest = Hypr.lines("gesture").filter(g => !/^\s*3\s*,\s*horizontal\s*,\s*workspace/.test(g));
        page.swipe = on;
        Ui.hlines("gesture", on ? rest.concat(["3, horizontal, workspace"]) : rest);
    }

    property var mice: []
    property var touchpads: []
    property real sens: 0
    property string accel: ""
    property bool natural: false
    property bool leftHanded: false
    property bool tpNatural: true
    property bool tap: true
    property bool swipeNew: true
    property bool swipeInvert: true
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
        Ui.hlines("env", env);
        Sys.run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", theme]);
        Sys.run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", String(size)]);
    }

    Component.onCompleted: {
        Hypr.get("gestures:workspace_swipe_create_new", v => { if (v !== undefined) page.swipeNew = !!v });
        Hypr.get("gestures:workspace_swipe_invert", v => { if (v !== undefined) page.swipeInvert = !!v });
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
        Hypr.get("input:scroll_factor", v => { if (v) page.mScroll = v });
        Hypr.get("input:touchpad:tap-and-drag", v => { if (v !== undefined) page.tapDrag = !!v });
        Hypr.get("input:touchpad:drag_lock", v => { page.dragLock = !!v });
        Hypr.get("misc:middle_click_paste", v => { if (v !== undefined) page.midPaste = !!v });
        Hypr.get("cursor:inactive_timeout", v => { if (v !== undefined) page.curIdle = v });
    }
    Masonry {
        Sec {
            icon: "mouse-simple"; title: "Pointer"; note: page.mice.length ? page.mice[0].name.split(" ").slice(0, 3).join(" ").toLowerCase() : "mouse"
            Sld { icon: "gauge"; title: "Speed"; from: -100; to: 100; value: page.sens * 100; resetTo: 0; format: (v) => (v > 0 ? "+" : "") + Math.round(v) + " %"
                onDone: (v) => { page.sens = v / 100; Ui.hset("input:sensitivity", Number((v / 100).toFixed(2))) } }
            Choice { icon: "trend-up"; title: "Acceleration"; current: page.accel === "flat" ? "flat" : "adaptive"; options: ["flat", "adaptive"]
                onPicked: (v) => { page.accel = v; Ui.hset("input:accel_profile", v) } }
            Tog { icon: "arrows-down-up"; title: "Natural scrolling"; sub: "content follows the wheel"; checked: page.natural; onToggled: (v) => { page.natural = v; Ui.hset("input:natural_scroll", v) } }
            Sld { icon: "arrows-down-up"; title: "Scroll speed"; from: 25; to: 300; step: 5; value: page.mScroll * 100; resetTo: 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => { page.mScroll = v / 100; Ui.hset("input:scroll_factor", Number((v / 100).toFixed(2))) } }
            Tog { icon: "hand-pointing"; title: "Left-handed"; sub: "swap the buttons"; checked: page.leftHanded; onToggled: (v) => { page.leftHanded = v; Ui.hset("input:left_handed", v) } }
            Tog { icon: "mouse-simple"; title: "Middle click pastes"; checked: page.midPaste; onToggled: (v) => { page.midPaste = v; Ui.hset("misc:middle_click_paste", v) } }
        }
        Sec {
            icon: "hand-pointing"; title: "Touchpad"; note: page.touchpads.length ? "" : "none found"
            Sld { icon: "gauge"; title: "Speed"; from: -100; to: 100; value: Cfg.get("touchpad.sensitivity", 0) * 100; resetTo: 0; format: (v) => (v > 0 ? "+" : "") + Math.round(v) + " %"
                onDone: (v) => { Cfg.set("touchpad.sensitivity", v / 100); for (const t of page.touchpads) Ui.hset("device[" + t.name + "]:sensitivity", Number((v / 100).toFixed(2))) } }
            Tog { icon: "hand-tap"; title: "Tap to click"; checked: page.tap; onToggled: (v) => { page.tap = v; Ui.hset("input:touchpad:tap-to-click", v) } }
            Tog { icon: "hand-grabbing"; title: "Tap and drag"; checked: page.tapDrag; onToggled: (v) => { page.tapDrag = v; Ui.hset("input:touchpad:tap-and-drag", v) } }
            Tog { icon: "lock-simple"; title: "Drag lock"; sub: "lift your finger without dropping"; checked: page.dragLock; onToggled: (v) => { page.dragLock = v; Ui.hset("input:touchpad:drag_lock", v) } }
            Tog { icon: "arrows-down-up"; title: "Natural scrolling"; checked: page.tpNatural; onToggled: (v) => { page.tpNatural = v; Ui.hset("input:touchpad:natural_scroll", v) } }
            Sld { icon: "arrows-down-up"; title: "Scroll speed"; from: 25; to: 300; step: 5; value: page.scrollFactor * 100; resetTo: 100; format: (v) => Math.round(v) + " %"
                onDone: (v) => { page.scrollFactor = v / 100; Ui.hset("input:touchpad:scroll_factor", Number((v / 100).toFixed(2))) } }
            Tog { icon: "keyboard"; title: "Off while typing"; checked: page.dwt; onToggled: (v) => { page.dwt = v; Ui.hset("input:touchpad:disable_while_typing", v) } }
            Choice { icon: "mouse-simple"; title: "Right click"; current: page.clickFinger ? "two fingers" : "corner"; options: ["two fingers", "corner"]
                onPicked: (v) => { page.clickFinger = v === "two fingers"; Ui.hset("input:touchpad:clickfinger_behavior", page.clickFinger) } }
        }
        Sec {
            icon: "hand-pointing"; title: "Gestures"
            Tog { icon: "hand-swipe-right"; title: "Swipe between workspaces"; sub: "three fingers sideways"; checked: page.swipe; onToggled: (v) => page.setSwipe(v) }
            Tog { icon: "arrows-left-right"; title: "Swipe past the last one"; sub: "makes a new workspace"; checked: page.swipeNew; onToggled: (v) => { page.swipeNew = v; Ui.hset("gestures:workspace_swipe_create_new", v) } }
            Tog { icon: "arrows-down-up"; title: "Reverse the direction"; checked: page.swipeInvert; onToggled: (v) => { page.swipeInvert = v; Ui.hset("gestures:workspace_swipe_invert", v) } }
        }
        Sec {
            icon: "cursor"; title: "Cursor"; note: page.theme
            Grid {
                id: cg
                width: parent.width; columns: 2; spacing: Theme.px(8)
                Repeater {
                    model: page.themes.slice(0, 6)
                    Rectangle {
                        id: ct
                        required property string modelData
                        readonly property bool on: modelData === page.theme
                        readonly property var p: page.previews[modelData] || {}
                        width: (cg.width - cg.spacing) / 2; height: Theme.px(52) + Theme.px(16) + Theme.px(40)
                        radius: Theme.px(5); color: on ? Theme.selBg : ma.containsMouse ? Theme.soft(Theme.textPrimary, 0.06) : Theme.inner
                        border.width: 1; border.color: on ? Theme.primary : "transparent"
                        Rectangle {
                            x: Theme.px(8); y: Theme.px(8); width: parent.width - Theme.px(16); height: Theme.px(52); radius: Theme.px(3)
                            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.soft(Theme.textPrimary, 0.12) } GradientStop { position: 1; color: Theme.soft(Theme.textPrimary, 0.03) } }
                            Row {
                                anchors.centerIn: parent; spacing: Theme.px(12)
                                Repeater {
                                    model: ["arrow", "hand", "text", "busy"]
                                    Image { required property string modelData; width: Math.round(Theme.px(28) * Math.min(1.4, Math.max(0.7, page.size / 24))); height: width
                                        source: ct.p[modelData] ? "file://" + ct.p[modelData] : ""; fillMode: Image.PreserveAspectFit; smooth: true }
                                }
                            }
                        }
                        Column { x: Theme.px(8); anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(8); width: parent.width - Theme.px(16)
                            Txt { width: parent.width; elide: Text.ElideRight; text: ct.modelData; color: Theme.textPrimary; font.pixelSize: Theme.fs(11); font.weight: Theme.wStrong }
                            Txt { width: parent.width; elide: Text.ElideRight; font.pixelSize: Theme.fs(9); color: Theme.textFaint
                                text: /bibata/i.test(ct.modelData) ? "modern, rounded" : /adwaita/i.test(ct.modelData) ? "GNOME" : /breeze/i.test(ct.modelData) ? "KDE" : /phinger/i.test(ct.modelData) ? "thin, light" : /capitaine/i.test(ct.modelData) ? "macOS-like" : "" } }
                        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { page.theme = ct.modelData; page.applyCursor() } }
                    }
                }
            }
            Item { visible: page.themes.length > 6; width: parent.width; height: moreT.height
                Drop { id: moreT; width: Theme.px(220); placeholder: "More themes"; options: page.themes; current: page.themes.indexOf(page.theme) >= 6 ? page.theme : ""
                    onPicked: (i, v) => { page.theme = v; page.applyCursor() } } }
            PickRow { text: "Size"; values: page.sizes; value: page.sizes.indexOf(page.size) >= 0 ? page.size : (page.sizes.find(x => x >= page.size) || 24)
                format: (v) => v + " px"; stageH: Theme.px(52)
                glyph: Component { Icon { name: "cursor"; weight: parent.here ? "fill" : "bold"; size: Theme.px(Math.round(parent.v * 0.6))
                                          color: parent.here ? Theme.textPrimary : Theme.textMuted } }
                onPicked: (v) => { page.size = v; page.applyCursor() } }
            Tog { icon: "eye-slash"; title: "Hide while typing"; checked: page.hideOnType; onToggled: (v) => { page.hideOnType = v; Ui.hset("cursor:hide_on_key_press", v) } }
            Sld { icon: "timer"; title: "Hide when still for"; from: 0; to: 30; value: page.curIdle; format: (v) => Math.round(v) ? Math.round(v) + " s" : "never"
                onDone: (v) => { page.curIdle = Math.round(v); Ui.hset("cursor:inactive_timeout", Math.round(v)) } }
        }
    }
    HyprNote {}
}
