import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The clips laid out by hand, as on a table: to try an order, to keep what belongs together near
// each other. An arrangement can be kept under a name.
Item {
    id: b
    required property var app
    required property var page
    property var cards: []
    property var held: null                 // { ids, dx, dy }
    readonly property var o: page.bin && !page.bin.search ? { bin: page.folder } : {}
    readonly property var by: { const m = {}; for (const i of page.shown) m[i.id] = i; return m }
    function read() { app.look("project.freeform.layout", Object.assign({ width: Math.round(width / Theme.px(1)) }, o), (v) => { if (b) { b.cards = Array.from(v.cards); b.held = null } }) }
    readonly property var ids: page.shown.map(i => i.id)
    onIdsChanged: again.restart()
    onWidthChanged: again.restart()
    Component.onCompleted: read()
    Timer { id: again; interval: 60; onTriggered: b.read() }
    function put(cmd, p) { app.run("project.freeform." + cmd, Object.assign({}, o, p || {}), read) }
    function menu(x, y, from) {
        const a = app;
        a.look("project.freeform.options", {}, (w) => a.look("project.freeform.arrangements", o, (v) => { const names = Array.from(v.arrangements).map(x => typeof x === "string" ? x : x.name); a.menuAt(from, x, y, [
            { text: "larger cards", icon: "magnifying-glass-plus", run: () => b.put("resize", { step: 1 }) }, { text: "smaller cards", icon: "magnifying-glass-minus", run: () => b.put("resize", { step: -1 }) },
            { text: "stack", icon: "stack", enabled: b.page.chosen.size > 1, run: () => b.put("stack") }, { text: "unstack", icon: "cards", enabled: b.page.chosen.size > 0, run: () => b.put("unstack") }, null,
            { text: "snap to grid", icon: w.snap ? "check" : "", run: () => a.look("project.freeform.options", { snap: !w.snap }) }, { text: "align to grid", icon: "grid-four", run: () => b.put("alignToGrid") }, { text: "reset layout", icon: "arrow-counter-clockwise", run: () => b.put("reset") }, null,
            { text: "save layout…", icon: "floppy-disk", run: () => a.rename("Layout", (n) => b.put("saveArrangement", { name: n })) }].concat(names.map(n => ({ text: n, raw: true, icon: "cards", run: () => b.put("restoreArrangement", { name: n }) }))).concat(names.length ? [{ text: "delete layout…", icon: "trash", run: () => Qt.callLater(() => a.menuAt(from, x, y, names.map(n => ({ text: n, raw: true, icon: "trash", run: () => b.put("deleteArrangement", { name: n }) })))) }] : [])) }));
    }
    Flickable {
        id: f
        anchors.fill: parent; clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        contentHeight: Math.max(height, Theme.px(b.cards.reduce((m, c) => Math.max(m, c.y + c.size), 0) + 40))
        SmoothScroll { flickable: f }
        C.ScrollBar.vertical: Scroll {}
        MouseArea { width: f.width; height: f.contentHeight; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: (e) => { if (e.button === Qt.RightButton) b.menu(e.x, e.y, this); else b.app.run("project.deselectAll") } }
        Repeater {
            model: b.cards
            delegate: Item {
                id: k
                required property var modelData
                readonly property var i: b.by[modelData.item] || ({ id: 0, name: "", bin: false })
                readonly property bool on: b.page.chosen.has(i.id)
                readonly property bool goes: b.held !== null && b.held.ids.indexOf(modelData.item) >= 0
                visible: i.id > 0
                x: Theme.px(modelData.x) + (goes ? b.held.dx : 0); y: Theme.px(modelData.y) + (goes ? b.held.dy : 0); z: goes ? 2 : on ? 1 : 0
                width: Theme.px(modelData.size); height: width * 9 / 16 + Theme.px(20)
                Accessible.role: Accessible.ListItem; Accessible.name: i.name
                Rectangle { visible: modelData.stack !== null && modelData.stack !== undefined; x: Theme.px(3); y: -Theme.px(3); width: parent.width; height: pic.height; radius: Theme.px(3); color: Theme.solidRaised; border.width: 1; border.color: Theme.line }
                Thumb { id: pic; width: parent.width; height: width * 9 / 16; radius: Theme.px(3); app: b.app; item: k.i.id ? k.i : null; t: Math.round((k.i.d || 0) * 0.12)
                    Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: k.on ? Theme.selOutline : 1; border.color: k.on ? Theme.primary : ma.containsMouse ? Theme.textFaint : Theme.hair } }
                Txt { anchors.top: pic.bottom; anchors.topMargin: Theme.px(3); width: parent.width; elide: Text.ElideRight; text: k.i.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                MouseArea {
                    id: ma
                    anchors.fill: parent; hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property point was
                    property bool out: false
                    onPressed: (e) => { was = mapToItem(b, e.x, e.y); if (e.button === Qt.LeftButton && !k.on) b.page.choose(k.i, e) }
                    onPositionChanged: (e) => {
                        if (!(pressedButtons & Qt.LeftButton)) return;
                        const p = mapToItem(b, e.x, e.y);
                        // out of the panel it is on its way into the film
                        out = !b.contains(p);
                        if (out) { b.app.carry = b.app.carry || b.page.load(k.i); b.app.carryAt = mapToItem(null, e.x, e.y); return }
                        b.app.carry = null;
                        if (Math.hypot(p.x - was.x, p.y - was.y) > Theme.px(4) || b.held) b.held = { ids: k.on ? Array.from(b.page.chosen) : [k.i.id], dx: p.x - was.x, dy: p.y - was.y };
                    }
                    onReleased: (e) => {
                        if (out) { out = false; b.held = null; b.app.drop(); return }
                        if (!b.held) return;
                        const pos = {};
                        for (const c of b.cards) if (b.held.ids.indexOf(c.item) >= 0) pos[c.item] = [Math.max(0, c.x + b.held.dx / Theme.px(1)), Math.max(0, c.y + b.held.dy / Theme.px(1))];
                        b.app.run("project.freeform.move", { positions: pos, width: Math.round(b.width / Theme.px(1)) }, b.read);
                    }
                    onClicked: (e) => { if (e.button === Qt.RightButton) b.page.menu(k.i, k, e.x, e.y) }
                    onDoubleClicked: b.page.open(k.i)
                }
            }
        }
    }
    SmallButton { id: dots; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(8); icon: "dots-three"; tip: "arrange"; onClicked: b.menu(0, 0, dots) }
    Txt { visible: !b.cards.length && b.page.shown.length > 0; anchors.centerIn: parent; width: parent.width - Theme.s4 * 2; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; color: Theme.textMuted; text: "No clips here. Open a folder to arrange its clips" }
}
