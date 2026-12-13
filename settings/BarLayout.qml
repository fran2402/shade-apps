import QtQuick
import Shade
import ShadeSettings

// The bars as a small desktop: the top bar, the side bar and the bottom bar, each with a start and
// an end. Drag a module to another place or bar, or down into "hidden"; nothing changes until
// "apply" (settings.json "bar.layout", which the shell's Bar.qml reads live).
Item {
    id: ed
    property string wallpaper
    width: parent ? parent.width : 0
    implicitHeight: col.implicitHeight

    // what can go on a bar: id → [icon, name]
    readonly property var info: ({
        window: ["app-window", "window title"], workspaces: ["squares-four", "workspaces"],
        volume: ["speaker-high", "volume"], wifi: ["wifi-high", "network"], battery: ["battery-high", "battery"],
        clock: ["clock", "clock"], cpu: ["cpu", "processor"], temp: ["thermometer-simple", "temperature"],
        memory: ["memory", "memory"], disk: ["hard-drives", "disk"], power: ["lightning", "power draw"],
        updates: ["arrows-clockwise", "updates"], media: ["music-notes", "media"], tray: ["tray", "tray"],
        tools: ["wrench", "tools"], lock: ["lock-simple", "log out"], restart: ["arrow-clockwise", "restart"],
        shutdown: ["power", "shut down"], keyboard: ["keyboard", "on-screen keyboard"]
    })
    readonly property var defaults: ({
        top: { start: ["window"], end: ["volume", "wifi", "battery", "clock"] },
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

    // drag state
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
            // before the first chip whose middle is past the pointer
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

    component Chip: Rectangle {
        id: chip
        required property string mid
        property bool big: false            // the hidden tray: icon and name
        readonly property var meta: ed.info[mid] || ["question", mid]
        width: big ? row.implicitWidth + Theme.px(16) : Theme.px(20)
        height: big ? Theme.px(28) : Theme.px(20)
        radius: Theme.px(3)
        color: ma.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.35)
        border.width: 1
        border.color: Theme.line
        opacity: ed.dragging === mid ? 0.3 : 1
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.px(5)
            Icon { name: chip.meta[0]; size: Theme.px(12); color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
            Txt { visible: chip.big; text: chip.meta[1]; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            preventStealing: true
            onPressed: (m) => { ed.dragging = chip.mid; ed.dragAt = mapToItem(ed, m.x, m.y) }
            onPositionChanged: (m) => { if (pressed) ed.dragAt = mapToItem(ed, m.x, m.y) }
            // end the drag first: drop() rebuilds the bars, and this chip with them
            onReleased: (m) => { const id = chip.mid, p = mapToItem(ed, m.x, m.y); ed.dragging = ""; ed.drop(id, p) }
            onCanceled: ed.dragging = ""
        }
        Tip { target: ma; text: chip.big ? "" : chip.meta[1] }
    }
    // a place on a bar: chips in a row (or a column on the side bar)
    component Zone: Rectangle {
        id: zone
        required property string path        // "top.start" … or "hidden"
        property bool vertical: false
        property bool big: false
        readonly property var list: path === "hidden" ? ed.draft.hidden : ed.draft[path.split(".")[0]][path.split(".")[1]]
        readonly property real need: flow.implicitHeight + Theme.px(6)
        function chips() { const out = []; for (const c of flow.children) if (c.mid !== undefined) out.push(c); return out }
        // under the pointer while dragging: where the module would go
        readonly property bool hot: {
            if (!ed.dragging.length) return false;
            const q = mapFromItem(ed, ed.dragAt.x, ed.dragAt.y);
            return q.x >= 0 && q.y >= 0 && q.x <= width && q.y <= height;
        }
        radius: Theme.px(3)
        color: hot ? Theme.soft(Theme.primary, 0.22) : "transparent"
        border.width: hot ? 1 : 0
        border.color: Theme.primary
        Flow {
            id: flow
            anchors.fill: parent
            anchors.margins: Theme.px(3)
            flow: zone.vertical ? Flow.TopToBottom : Flow.LeftToRight
            layoutDirection: zone.path.endsWith(".end") && !zone.vertical ? Qt.RightToLeft : Qt.LeftToRight
            spacing: Theme.px(4)
            Repeater {
                // the end of a horizontal bar lays out right to left: reverse so the order reads left to right
                model: zone.path.endsWith(".end") && !zone.vertical ? zone.list.slice().reverse() : zone.list
                delegate: Chip { required property string modelData; mid: modelData; big: zone.big }
            }
        }
    }

    Column {
    id: col
    width: ed.width
    spacing: Theme.s3
    // ── the desktop
    Rectangle {
        id: desk
        width: Math.min(ed.width, Theme.px(620))
        height: width * 10 / 16
        radius: Theme.rounding
        color: Theme.base
        clip: true
        Image {
            anchors.fill: parent
            source: ed.wallpaper.length ? "file://" + ed.wallpaper : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Theme.px(640)
        }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0.03, 0.04, 0.02, 0.4) }
        readonly property int bar: Theme.px(28)
        // top
        Rectangle {
            id: topBar
            x: 0; y: 0; width: parent.width; height: desk.bar
            color: Qt.rgba(0, 0, 0, 0.35)
            Zone { id: topStart; path: "top.start"; x: desk.bar; y: 0; width: (parent.width - desk.bar) / 2 - Theme.px(2); height: parent.height }
            Zone { id: topEnd; path: "top.end"; x: parent.width / 2 + Theme.px(2); y: 0; width: parent.width / 2 - Theme.px(2); height: parent.height }
        }
        // side
        Rectangle {
            x: 0; y: desk.bar; width: desk.bar; height: parent.height - 2 * desk.bar
            color: Qt.rgba(0, 0, 0, 0.35)
            Zone { id: sideStart; path: "side.start"; vertical: true; width: parent.width; height: parent.height / 2 - Theme.px(2) }
            Zone { id: sideEnd; path: "side.end"; vertical: true; y: parent.height / 2 + Theme.px(2); width: parent.width; height: parent.height / 2 - Theme.px(2) }
        }
        // bottom
        Rectangle {
            x: 0; y: parent.height - desk.bar; width: parent.width; height: desk.bar
            color: Qt.rgba(0, 0, 0, 0.35)
            Zone { id: bottomStart; path: "bottom.start"; x: desk.bar; width: (parent.width - desk.bar) / 2 - Theme.px(2); height: parent.height }
            Zone { id: bottomEnd; path: "bottom.end"; x: parent.width / 2 + Theme.px(2); width: parent.width / 2 - Theme.px(2); height: parent.height }
        }
        // a window, so it reads as a desktop
        Rectangle {
            x: desk.bar + Theme.px(14); y: desk.bar + Theme.px(12)
            width: parent.width - desk.bar - Theme.px(28); height: parent.height - 2 * desk.bar - Theme.px(24)
            radius: Theme.rounding
            color: Qt.rgba(0.05, 0.06, 0.04, 0.45)
            border.width: Theme.borderWidth
            border.color: Theme.border
        }
    }
    // ── hidden
    Column {
        width: desk.width
        spacing: Theme.px(6)
        Txt { text: "hidden: drag here to take off a bar, back up to put on one"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Zone {
            id: hiddenZone
            path: "hidden"; big: true
            width: parent.width
            height: Math.max(Theme.px(40), need)
            color: hot ? Theme.soft(Theme.primary, 0.22) : Qt.rgba(0, 0, 0, 0.18)
            border.width: 1
            border.color: hot ? Theme.primary : Theme.line
        }
    }
    Row {
        spacing: Theme.s2
        Button { kind: "primary"; icon: "check"; text: "apply"; enabled: ed.dirty; onClicked: { Cfg.set("bar.layout", ed.draft); Ui.toast("bars updated") } }
        Button { kind: "outline"; icon: "arrow-counter-clockwise"; text: "revert"; enabled: ed.dirty; onClicked: ed.draft = ed.saved() }
        Button { kind: "plain"; text: "default layout"; onClicked: ed.draft = JSON.parse(JSON.stringify(ed.defaults)) }
    }

    }

    // the chip being dragged, under the pointer
    Rectangle {
        visible: ed.dragging.length > 0
        z: 100
        x: ed.dragAt.x - width / 2
        y: ed.dragAt.y - height / 2
        width: gr.implicitWidth + Theme.px(16); height: Theme.px(28)
        radius: Theme.px(3)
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
