import QtQuick
import Shade
import ShadeSettings

// The bars as they are on the screen, zoomed in (the middle of the screen left out), the wallpaper in its frame, the
// frosted band around it (the wall shell's own image) and every module where Bar.qml puts it, with
// the same sizes, font and live readings. Drag a module to another place or bar, or down into
// "hidden"; nothing changes until "apply" (settings.json "bar.layout", which the shell reads live).
Item {
    id: ed
    property string wallpaper
    width: parent ? parent.width : 0
    implicitHeight: col.implicitHeight

    // what can go on a bar: id → [icon, name]
    readonly property var info: ({
        window: ["app-window", "window title"], workspaces: ["squares-four", "workspaces"],
        volume: ["speaker-high", "volume"], wifi: ["wifi-high", "network"], bluetooth: ["bluetooth", "bluetooth"], battery: ["battery-high", "battery"],
        clock: ["clock", "clock"], cpu: ["cpu", "processor"], temp: ["thermometer-simple", "temperature"],
        memory: ["memory", "memory"], disk: ["hard-drives", "disk"], power: ["lightning", "power draw"],
        updates: ["package", "updates"], ai: ["sparkle", "local AI"], media: ["music-notes", "media"], tray: ["dots-three", "tray"],
        tools: ["wrench", "tools"], lock: ["lock-simple", "log out"], restart: ["arrow-clockwise", "restart"],
        shutdown: ["power", "shut down"], keyboard: ["keyboard", "on-screen keyboard"]
    })
    readonly property var defaults: ({
        top: { start: ["window"], end: ["volume", "wifi", "bluetooth", "battery", "clock"] },
        side: { start: ["workspaces"], end: ["lock", "restart", "shutdown"] },
        bottom: { start: ["media"], end: ["keyboard", "tray", "tools", "cpu", "temp", "memory", "disk", "power", "updates"] },
        hidden: []
    })
    // the saved layout; before there was one, the old on / off list decides what's hidden
    function saved() {
        const l = Cfg.get("bar.layout", null);
        if (l && l.top) return withNew(JSON.parse(JSON.stringify(l)));
        const on = Cfg.get("bar.modules", null);
        const d = JSON.parse(JSON.stringify(defaults));
        if (!on) return d;
        const legacy = { volume: 1, wifi: 1, battery: 1, clock: 1, cpu: 1, temp: 1, memory: 1, disk: 1, power: 1, media: 1 };
        for (const b of ["top", "side", "bottom"]) for (const s of ["start", "end"])
            d[b][s] = d[b][s].filter(m => { if (legacy[m] && on.indexOf(m) < 0) { d.hidden.push(m); return false; } return true; });
        return d;
    }
    // modules the saved layout predates go into "hidden", so they can be dragged onto a bar
    function withNew(d) {
        const placed = [].concat(d.hidden || []);
        for (const b of ["top", "side", "bottom"]) for (const s of ["start", "end"]) placed.push(...((d[b] || {})[s] || []));
        d.hidden = (d.hidden || []).concat(Object.keys(info).filter(m => placed.indexOf(m) < 0));
        return d;
    }
    property var draft: saved()
    readonly property bool dirty: JSON.stringify(draft) !== JSON.stringify(saved())
    Connections { target: Cfg; function onDataChanged() { if (!ed.dirty) ed.draft = ed.saved() } }

    // ── the screen and the frame, in its logical px (as WallFrame.qml / Bar.qml work them out)
    property var mon: ({ width: 1920, height: 1200, scale: 1 })
    readonly property var wall: Sys.readJson(Cfg.wallConf) || ({})
    // zoomed in: modules near their real size; the screen's empty middle is left out (every
    // module keeps its distance from the edges it hangs from, so where it goes stays true)
    readonly property real zoom: Math.max(0.62, Math.min(1, desk.width / 1150))
    readonly property real sw: desk.width / zoom
    readonly property real sh: desk.height / zoom
    function fs(n) { return Math.round(n * Store.fontSize / 12) }
    readonly property int gap: wall.gap !== undefined ? wall.gap : 8
    readonly property var adj: wall.adjust || [0, 0, 0, 0]
    readonly property int thick: fs(37)
    readonly property int sideThick: fs(42)
    function reserve(e) { return gap + (e === "side" ? sideThick : thick) }
    readonly property real fl: reserve("side") + gap + (adj[0] || 0)
    readonly property real ft: reserve("top") + gap + (adj[1] || 0)
    readonly property real fr: gap + (adj[2] || 0)
    readonly property real fb: reserve("bottom") + gap + (adj[3] || 0)
    readonly property int outlineW: Cfg.get("glass.border", wall.outlineWidth !== undefined ? wall.outlineWidth : 2)
    readonly property int rounding: Cfg.get("glass.rounding", wall.rounding !== undefined ? wall.rounding : 5)
    // screen px → preview px
    readonly property real k: zoom
    function u(v) { return v * k }

    // ── what the modules say right now (read once, then every 10 s while the page is open)
    property var live: ({})
    property date now: new Date()
    function readLive() {
        const sh = [
            "hyprctl monitors -j | tr -d '\\n'; echo",
            "hyprctl activewindow -j | tr -d '\\n'; echo",
            "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo",
            "nmcli -t -f active,ssid dev wifi 2>/dev/null | grep '^yes' | head -1 | cut -d: -f2-; echo",
            "timeout 2 bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && echo on || echo off",
            "timeout 2 bluetoothctl devices Connected 2>/dev/null | head -1 | cut -d' ' -f3-; echo",
            "cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -1; echo",
            "awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{printf \"%d\\n\", (t-a)*100/t}' /proc/meminfo",
            "df --output=pcent / | tail -1 | tr -dc 0-9; echo",
            "cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1; echo",
            "head -1 /proc/stat; sleep 0.4; head -1 /proc/stat",
            "cat /sys/class/power_supply/BAT*/power_now 2>/dev/null | head -1; echo",
            "timeout 2 playerctl metadata --format '{{artist}} - {{title}}' 2>/dev/null; echo",
            "hyprctl workspaces -j | tr -d '\\n'; echo"
        ].join("; echo '@@'; ");
        Sys.run(["sh", "-c", "exec </dev/null; " + sh], function (code, out) {
            const p = out.split("@@").map(x => x.trim());
            const L = {};
            try { const ms = JSON.parse(p[0]); if (ms.length) ed.mon = ms.find(m => m.focused) || ms[0] } catch (e) {}
            try { L.title = JSON.parse(p[1]).title || "" } catch (e) { L.title = "" }
            const v = /([\d.]+)/.exec(p[2] || ""); L.muted = /MUTED/.test(p[2] || ""); L.vol = v ? Math.round(v[1] * 100) : 0;
            L.ssid = (p[3] || "").split("\n")[0];
            L.bt = (p[4] || "").trim() === "on"; L.btDev = (p[5] || "").split("\n")[0];
            L.bat = parseInt(p[6]); L.mem = parseInt(p[7]) || 0; L.disk = parseInt(p[8]) || 0;
            L.temp = Math.round((parseInt(p[9]) || 0) / 1000);
            const st = (p[10] || "").split("\n").map(l => l.trim().split(/\s+/).slice(1).map(Number));
            if (st.length === 2) { const t = st.map(a => a.reduce((x, y) => x + y, 0)), id = st.map(a => a[3] + (a[4] || 0));
                L.cpu = t[1] > t[0] ? Math.round(100 * (1 - (id[1] - id[0]) / (t[1] - t[0]))) : 0 } else L.cpu = 0;
            L.watts = (parseInt(p[11]) || 0) / 1e6;
            L.media = (p[12] || "").split("\n")[0].replace(/^ - /, "");
            try { L.ws = JSON.parse(p[13]).map(w => w.id).filter(i => i > 0).sort((a, b) => a - b) } catch (e) { L.ws = [1] }
            ed.live = L;
        }, "", 8000);
    }
    Component.onCompleted: readLive()
    Timer { interval: 10000; repeat: true; running: ed.visible; onTriggered: { ed.now = new Date(); ed.readLive() } }

    readonly property var wsIds: {
        const n = Cfg.get("workspaces.count", 1), ids = [];
        for (let i = 1; i <= n; i++) ids.push(i);
        for (const w of (live.ws || [])) if (ids.indexOf(w) < 0) ids.push(w);
        return ids.sort((a, b) => a - b);
    }
    readonly property string clockText: {
        const h24 = Cfg.get("bar.clock24", true), df = Cfg.get("bar.dateFormat", "ddd, MMM dd");
        return Qt.formatDateTime(now, (h24 ? "HH:mm" : "h:mm") + (Cfg.get("bar.seconds", false) ? ":ss" : "") + (h24 ? "" : " AP") + (df.length ? " " + df : ""));
    }
    // a module as Bar.qml draws it: its parts ({i: icon} / {t: text, dim}), its padding, whether
    // it shows at all right now (a module with nothing to say takes no room on the real bar)
    function look(mid, side) {
        const L = live, I = (n) => ({ i: n }), T = (t, dim) => ({ t: String(t), dim: !!dim });
        const ro = { padX: side ? 0 : fs(7), marginX: 0 };
        switch (mid) {
        case "window": return { parts: [T((L.title || "").length > 48 ? L.title.slice(0, 47) + "…" : (L.title || ""))], padX: fs(8), marginX: 0, shown: !!L.title, why: "shows the focused window's title" };
        case "volume": return { parts: L.muted ? [I("speaker-x")] : [I("speaker-high"), T(L.vol + "%")] };
        case "wifi": return { parts: [I("wifi-high")].concat(Cfg.get("bar.network", "name") === "name" && !side ? [T(L.ssid || "Not connected")] : []) };
        case "bluetooth": return { parts: [I("bluetooth")].concat(L.bt && !side ? [T(L.btDev || "Not connected")] : []) };
        case "battery": return { parts: [I("battery-high")].concat(Cfg.get("bar.batteryPercent", true) ? [T((isNaN(L.bat) ? 0 : L.bat) + "%")] : []), shown: !isNaN(L.bat), why: "shows on a laptop" };
        case "clock": return { parts: side ? [T(Qt.formatDateTime(now, Cfg.get("bar.clock24", true) ? "HH\nmm" : "h\nmm"))] : [T(clockText)] };
        case "cpu": return Object.assign({ parts: [I("cpu"), T((L.cpu || 0) + "%")] }, ro);
        case "temp": return Object.assign({ parts: [I("thermometer-simple"), T((L.temp || 0) + "°")] }, ro);
        case "memory": return Object.assign({ parts: [I("memory"), T((L.mem || 0) + "%")] }, ro);
        case "disk": return Object.assign({ parts: [I("hard-drives"), T((L.disk || 0) + "%")] }, ro);
        case "power": return Object.assign({ parts: [I("lightning"), T((L.watts || 0).toFixed(1) + " W")], shown: (L.watts || 0) > 0, why: "shows while on battery" }, ro);
        case "updates": return Object.assign({ parts: [I("package"), T("3")], shown: false, why: "shows when updates are waiting" }, ro);
        case "media": return { parts: [I("skip-back"), I("pause"), I("skip-forward")].concat(side ? [] : [T(L.media || "artist - title")]), shown: !!L.media, why: "shows while something plays" };
        case "tray": return { parts: [I("dots-three")] };
        case "tools": return { parts: [I("caret-left"), T(side ? "—" : "|", true)] };
        case "keyboard": return { parts: [I("keyboard")] };
        case "lock": return { parts: [I("lock-simple")] };
        case "restart": return { parts: [I("arrow-clockwise")] };
        case "shutdown": return { parts: [I("power")] };
        }
        return { parts: [I((info[mid] || ["question"])[0])] };
    }

    // ── drag state
    property string dragging: ""
    property point dragAt
    function zones() { return [topStart, topEnd, sideStart, sideEnd, bottomStart, bottomEnd, hiddenZone] }
    function drop(id, p) {
        for (const z of zones()) {
            const q = z.mapFromItem(ed, p.x, p.y);
            if (q.x < -Theme.px(6) || q.y < -Theme.px(6) || q.x > z.width + Theme.px(6) || q.y > z.height + Theme.px(6)) continue;
            const d = JSON.parse(JSON.stringify(draft));
            const strip = (l) => l.filter(m => m !== id);
            for (const b of ["top", "side", "bottom"]) for (const s of ["start", "end"]) d[b][s] = strip(d[b][s]);
            d.hidden = strip(d.hidden);
            const list = z.path === "hidden" ? d.hidden : d[z.path.split(".")[0]][z.path.split(".")[1]];
            // before the first module whose middle is past the pointer
            let at = list.length;
            const chips = z.chips();
            for (let i = 0; i < chips.length; i++) {
                const c = chips[i];
                if (c.mid === id) continue;
                const cp = c.mapToItem(z, c.width / 2, c.height / 2);
                if (z.vertical ? q.y < cp.y : q.x < cp.x) { at = list.indexOf(c.mid); break; }
            }
            if (at < 0) at = list.length;
            list.splice(at, 0, id);
            draft = d;
            return;
        }
    }

    // the drag handle every module gets
    component Grab: MouseArea {
        id: g
        required property string mid
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        preventStealing: true
        onPressed: (m) => { ed.dragging = g.mid; ed.dragAt = mapToItem(ed, m.x, m.y) }
        onPositionChanged: (m) => { if (pressed) ed.dragAt = mapToItem(ed, m.x, m.y) }
        // end the drag first: drop() rebuilds the bars, and this module with them
        onReleased: (m) => { const id = g.mid, p = mapToItem(ed, m.x, m.y); ed.dragging = ""; ed.drop(id, p) }
        onCanceled: ed.dragging = ""
    }

    // a module on a bar, drawn as the shell draws it (BarItem: padding, icon, text), to scale
    component Mod: Item {
        id: md
        required property string mid
        property bool side: false
        readonly property var lk: ed.look(mid, side)
        readonly property bool shown: lk.shown !== false
        readonly property real padX: lk.padX !== undefined ? lk.padX : (side ? 0 : ed.fs(12))
        readonly property real marginX: lk.marginX !== undefined ? lk.marginX : (side ? 0 : ed.fs(4))
        readonly property real padY: side ? ed.fs(7) : ed.fs(5)
        readonly property real marginY: side ? ed.fs(2) : 0
        // workspaces: one item per workspace
        readonly property bool ws: mid === "workspaces"
        width: ws ? wsBox.width : side ? ed.u(ed.sideThick) : ed.u(box.implicitWidth / ed.k + 2 * padX + 2 * marginX)
        height: ws ? wsBox.height : ed.u(box.implicitHeight / ed.k + 2 * padY + 2 * marginY)
        opacity: ed.dragging === mid ? 0.25 : shown ? 1 : 0.38
        Rectangle {
            x: ed.u(md.marginX); y: ed.u(md.marginY); width: parent.width - 2 * x; height: parent.height - 2 * y
            radius: ed.u(ed.fs(7)); color: grab.containsMouse && !ed.dragging.length ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
            border.width: md.shown ? 0 : 1; border.color: Qt.rgba(1, 1, 1, 0.3)
        }
        Grid {
            id: box
            visible: !md.ws
            anchors.centerIn: parent
            flow: md.side ? Grid.TopToBottom : Grid.LeftToRight
            columns: md.side ? 1 : 99
            spacing: ed.u(ed.fs(8))
            horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
            Repeater {
                model: md.lk.parts
                Item {
                    required property var modelData
                    width: modelData.i ? ed.u(ed.fs(16)) : t.implicitWidth
                    height: modelData.i ? ed.u(ed.fs(16)) : t.implicitHeight
                    Icon { visible: !!modelData.i; anchors.centerIn: parent; name: modelData.i || ""; size: ed.u(ed.fs(16)); color: "#f1f1ea" }
                    Txt { id: t; visible: !modelData.i; text: modelData.t || ""; font.pixelSize: Math.max(1, ed.u(ed.fs(13))); font.weight: Theme.wStrong
                          color: modelData.dim ? Qt.rgba(0.95, 0.95, 0.92, 0.5) : "#f1f1ea"; horizontalAlignment: Text.AlignHCenter; lineHeight: 0.95 }
                }
            }
        }
        Grid {
            id: wsBox
            visible: md.ws
            flow: md.side ? Grid.TopToBottom : Grid.LeftToRight
            columns: md.side ? 1 : 99
            Repeater {
                model: md.ws ? ed.wsIds : []
                Item {
                    id: wsi
                    required property int modelData
                    readonly property bool active: modelData === (ed.wsIds[0] || 1)
                    readonly property bool dots: Cfg.get("bar.workspaces", "numbers") === "dots"
                    width: md.side ? ed.u(ed.sideThick) : ed.u((dots ? (active ? ed.fs(16) : ed.fs(7)) : wn.implicitWidth / ed.k) + 2 * ed.fs(6) + 2 * ed.fs(2))
                    height: ed.u((dots ? ed.fs(7) : wn.implicitHeight / ed.k) + 2 * (md.side ? ed.fs(3) : ed.fs(5)))
                    Txt { id: wn; visible: !wsi.dots; anchors.centerIn: parent; text: wsi.modelData; font.pixelSize: Math.max(1, ed.u(ed.fs(13)))
                          font.weight: wsi.active ? Theme.wHeavy : Theme.wStrong; color: wsi.active ? "#f1f1ea" : Qt.rgba(0.95, 0.95, 0.92, 0.55) }
                    Rectangle { visible: wsi.dots; anchors.centerIn: parent; width: ed.u(md.side || !wsi.active ? ed.fs(7) : ed.fs(16)); height: ed.u(ed.fs(7)); radius: height / 2
                                color: wsi.active ? "#f1f1ea" : Qt.rgba(0.95, 0.95, 0.92, 0.45) }
                }
            }
        }
        Grab { id: grab; mid: md.mid }
        Tip { target: grab; text: (ed.info[md.mid] || ["", md.mid])[1] + (md.shown ? "" : " · " + (md.lk.why || "hidden for now")) }
    }

    // a place on a bar: its modules in a row (a column on the side bar), from its start or its end
    component Zone: Item {
        id: zone
        required property string path        // "top.start" … ("hidden" is the tray below)
        property bool vertical: false
        readonly property bool atEnd: path.endsWith(".end")
        property real lead: 0                  // the shell's margin before the first / after the last module
        readonly property var list: ed.draft[path.split(".")[0]][path.split(".")[1]]
        function chips() { const out = []; for (const c of lay.children) if (c.mid !== undefined) out.push(c); return out }
        readonly property bool hot: {
            if (!ed.dragging.length) return false;
            const q = mapFromItem(ed, ed.dragAt.x, ed.dragAt.y);
            return q.x >= 0 && q.y >= 0 && q.x <= width && q.y <= height;
        }
        Rectangle { anchors.fill: parent; radius: ed.u(ed.fs(6)); color: Theme.soft(Theme.primary, 0.2); border.width: 1; border.color: Theme.primary; visible: zone.hot }
        Grid {
            id: lay
            flow: zone.vertical ? Grid.TopToBottom : Grid.LeftToRight
            columns: zone.vertical ? 1 : 99
            rowSpacing: ed.u(5); columnSpacing: ed.u(5)
            verticalItemAlignment: Grid.AlignVCenter; horizontalItemAlignment: Grid.AlignHCenter
            x: zone.vertical ? (zone.width - width) / 2 : zone.atEnd ? zone.width - width - zone.lead : zone.lead
            y: !zone.vertical ? (zone.height - height) / 2 : zone.atEnd ? zone.height - height - zone.lead : zone.lead
            Repeater { model: zone.list; delegate: Mod { required property string modelData; mid: modelData; side: zone.vertical } }
        }
    }

    Column {
    id: col
    width: ed.width
    spacing: Theme.s3
    // ── the screen
    Rectangle {
        id: desk
        width: ed.width
        height: Math.max(Theme.px(330), Math.round(width * 0.4))
        radius: Theme.px(6)
        color: "black"
        clip: true
        Image {
            anchors.fill: parent
            source: ed.wallpaper.length ? "file://" + ed.wallpaper : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 1600
        }
        // the band: the wall shell's frosted image, darkened as it darkens it, outside the frame
        Repeater {
            model: [[0, 0, ed.sw, ed.ft], [0, ed.sh - ed.fb, ed.sw, ed.fb], [0, ed.ft, ed.fl, ed.sh - ed.ft - ed.fb], [ed.sw - ed.fr, ed.ft, ed.fr, ed.sh - ed.ft - ed.fb]]
            Item {
                required property var modelData
                x: ed.u(modelData[0]); y: ed.u(modelData[1]); width: ed.u(modelData[2]); height: ed.u(modelData[3])
                clip: true
                Image { x: -parent.x; y: -parent.y; width: desk.width; height: desk.height; fillMode: Image.PreserveAspectCrop
                        source: Sys.exists(Sys.home + "/.cache/bootsplash/bg.png") ? "file://" + Sys.home + "/.cache/bootsplash/bg.png" : ""; sourceSize.width: 1200; asynchronous: true; cache: false }
                Rectangle { anchors.fill: parent; color: "black"; opacity: Math.min(0.9, (ed.wall.dim !== undefined ? ed.wall.dim : 0.04) + 0.1) }
            }
        }
        // the frame's outline
        Rectangle {
            x: ed.u(ed.fl) - ed.u(ed.outlineW); y: ed.u(ed.ft) - ed.u(ed.outlineW)
            width: ed.u(ed.sw - ed.fl - ed.fr + 2 * ed.outlineW); height: ed.u(ed.sh - ed.ft - ed.fb + 2 * ed.outlineW)
            radius: ed.u(ed.rounding + ed.outlineW); color: "transparent"
            border.width: Math.max(1, ed.u(ed.outlineW)); border.color: ed.wall.outline || "#aa959ba4"
        }
        // the three bars, where Bar.qml puts them (BarWindow: area, BarRow margins)
        Item {
            x: ed.u(ed.reserve("side")); y: ed.u(ed.gap); width: ed.u(ed.sw - ed.reserve("side")); height: ed.u(ed.thick)
            Zone { id: topStart; path: "top.start"; lead: ed.u(10); width: parent.width / 2; height: parent.height }
            Zone { id: topEnd; path: "top.end"; lead: ed.u(ed.fs(12)); x: parent.width / 2; width: parent.width / 2; height: parent.height }
        }
        Item {
            x: ed.u(ed.gap); y: ed.u(ed.reserve("top")); width: ed.u(ed.sideThick); height: ed.u(ed.sh - ed.reserve("top"))
            Zone { id: sideStart; path: "side.start"; vertical: true; lead: ed.u(ed.outlineW + 1 + 10); width: parent.width; height: parent.height / 2 }
            Zone { id: sideEnd; path: "side.end"; vertical: true; lead: ed.u(ed.gap + (ed.thick - ed.fs(30)) / 2 - ed.fs(2)); y: parent.height / 2; width: parent.width; height: parent.height / 2 }
        }
        Item {
            x: ed.u(ed.reserve("side")); y: ed.u(ed.sh - ed.fb + ed.gap); width: ed.u(ed.sw - ed.reserve("side")); height: ed.u(ed.thick)
            Zone { id: bottomStart; path: "bottom.start"; width: parent.width / 2; height: parent.height }
            Zone { id: bottomEnd; path: "bottom.end"; lead: ed.u(ed.fs(12)); x: parent.width / 2; width: parent.width / 2; height: parent.height }
        }
    }
    // ── hidden
    Rectangle {
        id: hiddenZone
        readonly property string path: "hidden"
        readonly property bool vertical: false
        function chips() { const out = []; for (const c of hf.children) if (c.mid !== undefined) out.push(c); return out }
        readonly property bool hot: {
            if (!ed.dragging.length) return false;
            const q = mapFromItem(ed, ed.dragAt.x, ed.dragAt.y);
            return q.x >= 0 && q.y >= 0 && q.x <= width && q.y <= height;
        }
        width: desk.width
        height: Math.max(Theme.px(44), hf.implicitHeight + Theme.px(16))
        radius: Theme.rControl
        color: hot ? Theme.soft(Theme.primary, 0.2) : Theme.inner
        border.width: 1
        border.color: hot ? Theme.primary : "transparent"
        Txt { visible: !ed.draft.hidden.length; anchors.centerIn: parent; text: "drag a module here to take it off the bars"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Flow {
            id: hf
            x: Theme.px(8); y: Theme.px(8); width: parent.width - Theme.px(16)
            spacing: Theme.px(6)
            Repeater {
                model: ed.draft.hidden
                Rectangle {
                    id: hc
                    required property string modelData
                    readonly property string mid: modelData
                    width: hr.implicitWidth + Theme.px(18); height: Theme.px(28)
                    radius: Theme.rControl
                    color: hg.containsMouse ? Theme.hoverBg : Theme.soft(Theme.textPrimary, 0.06)
                    border.width: 1; border.color: Theme.line
                    opacity: ed.dragging === mid ? 0.3 : 1
                    Row { id: hr; anchors.centerIn: parent; spacing: Theme.px(6)
                        Icon { name: (ed.info[hc.mid] || ["question"])[0]; size: Theme.px(13); color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                        Txt { text: (ed.info[hc.mid] || ["", hc.mid])[1]; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
                    Grab { id: hg; mid: hc.mid }
                }
            }
        }
    }
    Row {
        spacing: Theme.s2
        Button { kind: "primary"; icon: "check"; text: "apply"; enabled: ed.dirty; onClicked: { Cfg.set("bar.layout", ed.draft); Ui.toast("bars updated") } }
        Button { kind: "outline"; icon: "arrow-counter-clockwise"; text: "revert"; enabled: ed.dirty; onClicked: ed.draft = ed.saved() }
        Button { kind: "plain"; text: "default layout"; onClicked: ed.draft = JSON.parse(JSON.stringify(ed.defaults)) }
    }
    }

    // the module being dragged, under the pointer
    Rectangle {
        visible: ed.dragging.length > 0
        z: 100
        x: ed.dragAt.x - width / 2
        y: ed.dragAt.y - height / 2
        width: gr.implicitWidth + Theme.px(16); height: Theme.px(28)
        radius: Theme.rControl
        color: Theme.panelSolid
        border.width: 1
        border.color: Theme.primary
        Row {
            id: gr
            anchors.centerIn: parent
            spacing: Theme.px(5)
            Icon { name: (ed.info[ed.dragging] || ["question"])[0]; size: Theme.px(13); color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: (ed.info[ed.dragging] || ["", ""])[1]; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
