import QtQuick
import Shade
import ShadeSettings

// How windows behave: Hyprland's tiling, gaps, focus and placement, the workspaces (drawn as they
// are now, with their windows) and the window rules this app keeps.
Page {
    id: page
    icon: "squares-four"
    title: "Windows & workspaces"
    sub: layout + " · " + (clients.length ? Ui.plural(clients.length, "window") + " open" : "tiling") + (version.length ? " · Hyprland " + version : "")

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
    property var clients: []
    property var spaces: []
    property var mons: []
    property int activeWs: 1
    property bool resizeBorder: false
    property bool focusActivate: true
    property bool pseudo: true
    property bool preserveSplit: true
    property bool groupDrag: true
    function firstNum(v, d) { const n = parseInt(String(v).trim().split(/\s+/)[0]); return isNaN(n) ? d : n }
    function setSwipe(on) {
        swipe = on;
        if (newGestures) {
            const g = Hypr.lines("gesture").filter(x => !/horizontal\s*,\s*workspace/.test(x));
            if (on) g.unshift("3, horizontal, workspace");
            Ui.hlines("gesture", g);
        } else {
            Ui.hset("gestures:workspace_swipe", on);
        }
    }
    function loadLive() {
        Hypr.json("clients", c => { if (c) page.clients = c });
        Hypr.json("workspaces", w => { if (w) page.spaces = w });
        Hypr.json("monitors", m => { if (m) page.mons = m });
        Hypr.json("activeworkspace", w => { if (w) page.activeWs = w.id });
    }
    Timer { interval: 3000; running: true; repeat: true; onTriggered: page.loadLive() }
    Component.onCompleted: {
        loadLive();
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
        Hypr.get("general:resize_on_border", v => { if (v !== undefined) page.resizeBorder = !!v });
        Hypr.get("misc:focus_on_activate", v => { if (v !== undefined) page.focusActivate = !!v });
        Hypr.get("dwindle:pseudotile", v => { if (v !== undefined) page.pseudo = !!v });
        Hypr.get("dwindle:preserve_split", v => { if (v !== undefined) page.preserveSplit = !!v });
    }

    Band {
        Card {
            span: 8; height: Theme.px(200)
            title: "Your workspaces"; sub: "as they are now, with their windows"; note: "on " + page.activeWs
            Row {
                anchors.fill: parent
                spacing: Theme.s3
                Repeater {
                    model: Math.max(1, Cfg.get("workspaces.count", 4))
                    Column {
                        id: wsc
                        required property int index
                        readonly property int ws: index + 1
                        readonly property var mon: page.mons.find(m => m.focused) || page.mons[0] || ({ x: 0, y: 0, width: 1920, height: 1200 })
                        readonly property var wins: page.clients.filter(c => c.workspace && c.workspace.id === wsc.ws && c.mapped !== false)
                        width: (parent.width - Theme.s3 * (Math.max(1, Cfg.get("workspaces.count", 4)) - 1)) / Math.max(1, Cfg.get("workspaces.count", 4))
                        spacing: Theme.px(4)
                        Rectangle {
                            id: scr
                            width: parent.width; height: parent.parent.height - Theme.px(20)
                            radius: Theme.rControl; clip: true
                            color: Theme.base
                            border.width: wsc.ws === page.activeWs ? Theme.selOutline : 1; border.color: wsc.ws === page.activeWs ? Theme.primary : Theme.line
                            Image { anchors.fill: parent; source: (Sys.readJson(Cfg.wallConf) || {}).image ? "file://" + Sys.expand((Sys.readJson(Cfg.wallConf) || {}).image) : ""; fillMode: Image.PreserveAspectCrop; sourceSize.width: 240; opacity: 0.45 }
                            Repeater {
                                model: wsc.wins
                                Rectangle {
                                    required property var modelData
                                    readonly property real sx: scr.width / wsc.mon.width
                                    readonly property real sy: scr.height / wsc.mon.height
                                    x: (modelData.at[0] - wsc.mon.x) * sx; y: (modelData.at[1] - wsc.mon.y) * sy
                                    width: modelData.size[0] * sx; height: modelData.size[1] * sy
                                    radius: 2; color: modelData.floating ? Theme.soft(Theme.tertiary, 0.25) : Qt.rgba(33 / 255, 37 / 255, 43 / 255, 0.7)
                                    border.width: 1; border.color: modelData.address === (page.clients.find(c => c.focusHistoryID === 0) || {}).address ? Theme.primary : Theme.border
                                    Txt { x: 3; y: 2; width: parent.width - 6; elide: Text.ElideRight; text: modelData.class || ""; font.pixelSize: Theme.fsMicro - 1; color: Theme.textMuted; visible: parent.width > 30 }
                                }
                            }
                        }
                        Row { spacing: Theme.px(6)
                            Txt { text: wsc.ws; font.weight: Theme.wHeavy; color: wsc.ws === page.activeWs ? Theme.primary : Theme.textMuted; font.pixelSize: Theme.fsCaption }
                            Txt { text: Ui.plural(wsc.wins.length, "window"); color: Theme.textFaint; font.pixelSize: Theme.fsCaption } }
                    }
                }
            }
        }
        StatCard { span: 2; height: Theme.px(200); title: "Open"; icon: "app-window"; value: String(page.clients.length); unit: "windows"
            line: page.clients.filter(c => c.floating).length + " floating · " + page.clients.filter(c => c.grouped && c.grouped.length).length + " grouped" }
        StatCard { span: 2; height: Theme.px(200); title: "Gaps"; icon: "frame-corners"; value: page.gapsIn + " / " + page.gapsOut; unit: "px"; line: "between / to the frame" }
    }

    Flow {
        width: parent.width
        spacing: page.gap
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
                        onActivated: (i) => { page.layout = ["dwindle", "master"][i]; Ui.hset("general:layout", page.layout) }
                    }
                }
                Slide { icon: "arrows-in-line-horizontal"; text: "Gaps between windows"; from: 0; to: 30; value: page.gapsIn
                    format: (v) => Math.round(v) + " px"; onDone: (v) => { page.gapsIn = v; Ui.hset("general:gaps_in", Math.round(v)) } }
                Slide { icon: "frame-corners"; text: "Gaps to the frame"; from: 0; to: 40; value: page.gapsOut
                    format: (v) => Math.round(v) + " px"; onDone: (v) => { page.gapsOut = v; Ui.hset("general:gaps_out", Math.round(v)) } }
                SRow { icon: "circle-half"; text: "Dim inactive windows"
                    Toggle { on: page.dimInactive; onToggled: (v) => { page.dimInactive = v; Ui.hset("decoration:dim_inactive", v) } } }
                SRow { icon: "cursor"; text: "Focus follows the mouse"
                    Toggle { on: page.follow === 1; onToggled: (v) => { page.follow = v ? 1 : 0; Ui.hset("input:follow_mouse", page.follow) } } }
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

            Group {
                width: parent.width
                icon: "app-window"; text: "focus and placement"
                SRow { icon: "frame-corners"; text: "Resize by dragging an edge"; sub: "general:resize_on_border"
                    Toggle { on: page.resizeBorder; onToggled: (v) => { page.resizeBorder = v; Ui.hset("general:resize_on_border", v) } } }
                SRow { icon: "cursor-click"; text: "Focus a window that asks for it"; sub: "misc:focus_on_activate"
                    Toggle { on: page.focusActivate; onToggled: (v) => { page.focusActivate = v; Ui.hset("misc:focus_on_activate", v) } } }
                SRow { icon: "app-window"; text: "Keep a window's own size when tiled"; sub: "dwindle:pseudotile"
                    Toggle { on: page.pseudo; onToggled: (v) => { page.pseudo = v; Ui.hset("dwindle:pseudotile", v) } } }
                SRow { icon: "layout"; text: "Keep the split direction"; sub: "dwindle:preserve_split"
                    Toggle { on: page.preserveSplit; onToggled: (v) => { page.preserveSplit = v; Ui.hset("dwindle:preserve_split", v) } } }
            }
        }
        Column {
            width: page.half
            spacing: Theme.px(18)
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
                    onClicked: { const r = page.rules.filter((x, i) => i !== index); Ui.hlines(page.ruleKey, r); page.rules = r }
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
                    Ui.hlines(page.ruleKey, r);
                    page.rules = r;
                    newRule.text = "";
                }
            }
        }
        Note { text: "A rule is “what, which windows”: float, class:^(pavucontrol)$ · workspace 2, class:^(firefox)$. Rules in hyprland.lua itself still apply." }
    }
            Group {
                width: parent.width
                icon: "stack"; text: "groups"; context: "tabbed windows"
                ColorRow { icon: "paint-bucket"; text: "Tab bar, active"; sub: "group:groupbar:col.active"
                    spec: Cfg.get("windows.groupColor", "primary"); fallback: Col.hex(Theme.primary); reset: "primary"; alpha: false
                    uses: "the active tab's bar when windows are grouped"
                    onPicked: (s) => { Cfg.set("windows.groupColor", s); Ui.hset("group:groupbar:col.active", Col.hypr(Col.resolve(s))) } }
                SRow { icon: "hand-grabbing"; text: "Drag a window into a group"; sub: "group:drag_into_group"
                    Toggle { on: page.groupDrag; onToggled: (v) => { page.groupDrag = v; Ui.hset("group:drag_into_group", v ? 1 : 0) } } }
            }
        }
    }
    HyprNote {}
}
