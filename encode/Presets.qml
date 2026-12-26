import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Every preset by group. A click gives it to the chosen output, + makes one more output of it.
Rectangle {
    id: s
    required property var app
    radius: Theme.rounding; color: Qt.rgba(0, 0, 0, 0.2); border.width: 1; border.color: Theme.hair
    property var shut: Store.list("encode/shut")
    readonly property string now: app.out ? app.out.preset : app.usual
    function search() { find.input.forceActiveFocus(); find.input.selectAll() }
    function fold(g) { const l = Array.from(shut), i = l.indexOf(g); if (i < 0) l.push(g); else l.splice(i, 1); shut = l; Store.setValue("encode/shut", l) }
    // heads and presets as one list
    readonly property var rows: {
        const q = find.text.trim().toLowerCase(), out = [], l = app.presets.filter(p => !q.length || q.split(/\s+/).every(w => (p.name + " " + p.group + " " + p.note).toLowerCase().indexOf(w) >= 0));
        const put = (g, m) => { if (!m.length) return; const open = q.length > 0 || shut.indexOf(g) < 0; out.push({ head: g, n: m.length, open: open }); if (open) for (const p of m) out.push({ p: p }) };
        put("Favorites", l.filter(p => app.stars.indexOf(p.name) >= 0));
        const groups = []; for (const p of l) if (groups.indexOf(p.group) < 0) groups.push(p.group);
        for (const g of groups) put(g, l.filter(p => p.group === g));
        return out;
    }
    Field { id: find; x: Theme.s2; y: Theme.s2; width: parent.width - 2 * x; icon: "magnifying-glass"; placeholder: "Search presets"; onEscaped: { text = ""; s.app.contentItem.forceActiveFocus() } }
    ListView {
        id: v
        anchors.fill: parent; anchors.margins: Theme.s2; anchors.topMargin: find.y + find.height + Theme.s2
        clip: true; boundsBehavior: Flickable.StopAtBounds
        model: s.rows.length
        spacing: Theme.px(1)
        SmoothScroll { flickable: v }
        C.ScrollBar.vertical: Scroll {}
        delegate: Loader {
            id: r
            required property int index
            readonly property var it: s.rows[index] || ({ head: "", n: 0 })
            width: v.width
            sourceComponent: it.p ? line : head
            Component { id: head; Item {
                height: Theme.px(30); width: r.width
                Accessible.role: Accessible.Button; Accessible.name: r.it.head || ""
                Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: r.it.head || ""; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                Txt { anchors.right: car.left; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: r.it.n || ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                Icon { id: car; anchors.right: parent.right; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; rotation: r.it.open ? 180 : 0; size: Theme.px(11); color: Theme.textFaint }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: s.fold(r.it.head) }
                KeyTarget { onGo: s.fold(r.it.head) }
            } }
            Component { id: line; ListRow {
                readonly property var p: r.it.p || ({ name: "", note: "" })
                width: r.width
                text: p.name; on: s.now === p.name; strong: on
                onClicked: s.app.use(p.name, false)
                KeyTarget { onGo: s.app.use(p.name, false) }
                Item { id: over; anchors.fill: parent; readonly property bool containsMouse: hh.hovered; HoverHandler { id: hh } }
                Tip { target: over; text: p.note }
                tools: [
                    SmallButton { icon: "star"; on: s.app.stars.indexOf(p.name) >= 0; tip: on ? "remove from favorites" : "add to favorites"; onClicked: s.app.star(p.name) },
                    SmallButton { visible: s.app.job !== null; icon: "plus"; tip: "add as another output"; onClicked: s.app.use(p.name, true) },
                    SmallButton { id: dots; icon: "dots-three"; tip: "more"; onClicked: s.app.menuAt(dots, 0, dots.height, [
                        { text: "export preset…", icon: "export", run: () => s.app.exportPreset(p.name) },
                        p.own ? { text: "rename…", icon: "pencil-simple", run: () => { const was = p.name; s.app.ask("Rename preset", was, (n) => s.app.keepMine(Array.from(s.app.mine).filter(m => m.name !== n || n === was).map(m => m.name === was ? { name: n, p: m.p } : m))) } } : undefined,
                        p.own ? { text: "delete preset", icon: "trash", run: () => { const was = p.name; s.app.keepMine(Array.from(s.app.mine).filter(m => m.name !== was)) } } : undefined]) }
                ]
            } }
        }
    }
    Txt { visible: !v.count; anchors.centerIn: parent; width: parent.width - 2 * Theme.s4; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "No preset matches"; color: Theme.textMuted }
}
