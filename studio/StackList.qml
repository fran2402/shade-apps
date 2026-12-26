import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The fills and strokes of the chosen object, the topmost first, as they are painted over one another. A row
// is clicked to edit it, dragged to another place (Alt with up or down does the same), and hidden by its eye.
// `only`: "stroke" leaves the others out. What a group, a text or an image holds has its own place among them.
Column {
    id: st
    required property var app
    property string only: ""
    readonly property var art: app.art
    readonly property var stack: art.count > 0 && art.stack ? art.stack : []
    // as they are painted: { kind, at (the engine counts from below), it }
    readonly property var all: {
        const l = [], k = art.contents, held = { kind: "contents", at: -1, it: ({}) };
        for (let i = 0; i < stack.length; i++) { if (k === i) l.unshift(held); l.unshift({ kind: stack[i].kind, at: i, it: stack[i] }) }
        if (stack.length && k !== undefined && k !== null && k >= stack.length) l.unshift(held);
        return l;
    }
    readonly property var shown: only.length ? all.filter(r => r.kind === only) : all
    // the row that is edited: what was chosen, else the topmost, as everywhere
    readonly property int at: { const r = shown.find(r => r.at === art.row && r.at >= 0) || shown.find(r => r.at >= 0); return r ? r.at : -1 }
    readonly property var it: at >= 0 && stack[at] ? stack[at] : null
    readonly property var many: art.count > 1 ? { aligned: true } : {}
    function choose(i) { if (i >= 0 && art.row !== i) app.vec("appearance.setActiveItem", { index: i }) }
    function put(i, p, last) { app.live("vec:appearance.setItem", Object.assign({ index: i }, p, many), last) }
    // a new one goes over the one that is edited, or on top, and is the one that is edited then
    function add(kind) {
        const n = stack.filter(i => i.kind === kind).length;
        app.vec(kind === "stroke" ? "appearance.addStroke" : "appearance.addFill", {}, () => {
            const now = app.art.stack || [], own = now.map((i, k) => k).filter(k => now[k].kind === kind);
            if (own.length <= n) return;
            const i = app.art.row !== null ? app.art.row : own[own.length - 1];
            choose(i);
            // (one that nothing is seen of would look as if nothing had happened)
            if (now[i] && now[i].kind === kind && !now[i].color) app.vec("appearance.setItem", Object.assign({ index: i, color: "#000000" }, many));
        });
    }
    function copy() { const i = at; if (i >= 0) app.vec("appearance.duplicateItem", Object.assign({ index: i }, many), () => choose(i + 1)) }
    function remove(i) { if (i >= 0) app.vec("appearance.removeItem", Object.assign({ index: i }, many)) }
    // shown[from] goes before shown[gap]
    function move(from, gap) {
        const r = shown[from];
        if (!r || gap === from || gap === from + 1) return;
        const l = all.filter(x => x !== r), end = gap >= shown.length;
        l.splice(l.indexOf(shown[end ? shown.length - 1 : gap]) + (end ? 1 : 0), 0, r);
        const below = (x) => l.slice(l.indexOf(x) + 1).filter(y => y.at >= 0).length;
        const held = l.find(x => x.at < 0), to = below(r);
        const focused = !!list.itemAt(from) && list.itemAt(from).held;
        if (r.at < 0) { app.vec("appearance.moveItem", { from: "contents", to: to }); return }
        app.vec("appearance.moveItem", Object.assign({ from: r.at, to: to }, held ? { contents: below(held) } : {}, many), () => {
            st.choose(to);
            const i = st.shown.findIndex(x => x.at === to), row = i >= 0 ? list.itemAt(i) : null;
            if (row && focused) row.take();
        });
    }
    property int dragged: -1
    property int gap: -1
    width: parent ? parent.width : 0
    Repeater {
        id: list
        model: st.shown.length
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var m: st.shown[index] || ({ kind: "", at: -1, it: ({}) })
            readonly property bool holds: m.kind === "contents"
            readonly property bool line: m.kind === "stroke"
            readonly property bool on: !holds && m.at === st.at
            readonly property bool seen: m.it.visible !== false
            readonly property alias held: keys.activeFocus
            readonly property string what: holds ? (st.art.text ? "Characters" : "Contents") : line ? "Stroke" : "Fill"
            function take() { keys.forceActiveFocus(Qt.TabFocusReason) }
            width: st.width; height: Theme.px(34)
            radius: Theme.rControl
            color: on ? Theme.selBg : over.hovered ? Theme.inner : "transparent"
            opacity: st.dragged === index ? 0.5 : 1
            Accessible.role: Accessible.ListItem
            Accessible.name: what + (line ? ", " + weight.text : "")
            Accessible.selected: on
            HoverHandler { id: over }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: st.dragged >= 0 ? Qt.ClosedHandCursor : Qt.ArrowCursor
                property real from
                onPressed: (e) => { from = e.y; st.choose(row.m.at) }
                onPositionChanged: (e) => {
                    if (st.dragged < 0 && Math.abs(e.y - from) > Theme.px(6)) st.dragged = row.index;
                    if (st.dragged >= 0) st.gap = Math.max(0, Math.min(st.shown.length, Math.round((row.y + e.y) / row.height)));
                }
                onReleased: { const g = st.gap, d = st.dragged; st.dragged = st.gap = -1; if (d >= 0 && g >= 0) st.move(d, g) }
                onCanceled: st.dragged = st.gap = -1
            }
            KeyTarget { id: keys; step: (dx, dy) => { const o = dy ? list.itemAt(row.index + dy) : null; if (o) o.take(); return o !== null }; onGo: st.choose(row.m.at) }
            Keys.onShortcutOverride: (e) => e.accepted = (e.modifiers === Qt.AltModifier && (e.key === Qt.Key_Up || e.key === Qt.Key_Down)) || (!row.holds && e.key === Qt.Key_Delete)
            Keys.onPressed: (e) => {
                if (e.modifiers === Qt.AltModifier && e.key === Qt.Key_Up) { if (row.index > 0) st.move(row.index, row.index - 1) }
                else if (e.modifiers === Qt.AltModifier && e.key === Qt.Key_Down) { if (row.index < st.shown.length - 1) st.move(row.index, row.index + 2) }
                else if (e.key === Qt.Key_Delete && !row.holds) st.remove(row.m.at);
                else return;
                e.accepted = true;
            }
            Icon { x: Theme.px(3); anchors.verticalCenter: parent.verticalCenter; name: "dots-six-vertical"; size: Theme.px(13); color: over.hovered || keys.activeFocus ? Theme.textMuted : Theme.textFaint }
            Ink {
                id: well
                visible: !row.holds
                x: Theme.px(22); anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(34); height: Theme.px(22)
                opacity: row.seen ? 1 : 0.4
                ink: row.m.it.color || ""
                line: row.line
                tip: row.line ? "Stroke Color" : "Fill Color"
                Accessible.name: tip
                onClicked: { const i = row.m.at; st.choose(i); st.app.pickColor(well, plain ? ink : "", true, (v, last) => st.put(i, v.length ? { color: v } : { none: true }, last)) }
            }
            Icon { visible: row.holds; x: Theme.px(22) + (Theme.px(34) - width) / 2; anchors.verticalCenter: parent.verticalCenter; name: st.art.text ? "=paneltype" : "=group"; size: Theme.px(16); color: Theme.textMuted }
            Txt { x: Theme.px(64); width: weight.x - x - Theme.px(4); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: row.what; font.pixelSize: Theme.fsSmall; font.weight: row.on ? Theme.wStrong : Theme.wBody; color: row.seen ? Theme.textPrimary : Theme.textFaint }
            Txt {
                id: weight
                anchors.right: eye.left; anchors.rightMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter
                text: [row.line ? +Number(row.m.it.width).toFixed(2) + " px" : "", typeof row.m.it.opacity === "number" && row.m.it.opacity < 100 ? row.m.it.opacity + "%" : "", (row.m.it.fx || []).length ? "fx" : ""].filter(t => t.length).join("  ")
                font.pixelSize: Theme.fsCaption; color: Theme.textMuted
            }
            SmallButton { id: eye; visible: !row.holds; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: row.seen ? "eye" : "eye-slash"; tip: row.seen ? "Hide " + row.what : "Show " + row.what; onClicked: st.app.vec("appearance.setItem", Object.assign({ index: row.m.at, visible: !row.seen }, st.many)) }
            // where what is dragged would go
            Rectangle { visible: st.dragged >= 0 && (st.gap === row.index || (st.gap === st.shown.length && row.index === st.gap - 1)); y: st.gap > row.index ? parent.height - height : 0; z: 1; width: parent.width; height: Theme.px(2); radius: 1; color: Theme.primary }
        }
    }
}
