import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The project as a table: what is known of each clip, in columns one chooses. A click on a
// column's name sorts by it, its edge makes it wider.
Item {
    id: t
    required property var app
    required property var page
    property var got: ({ columns: [], rows: [], sort: ({ column: "", descending: false }) })
    property var pulled: ({ name: "", w: 0 })
    readonly property var cols: Array.from(got.columns)
    readonly property var ids: page.shown.map(i => i.id)
    readonly property var lines: {
        const by = {};
        for (const r of got.rows) if (r.item) by[r.item] = r;
        const l = page.shown.map(i => ({ i: i, r: by[i.id] || { cells: {} } }));
        const at = (x) => got.rows.findIndex(r => (r.item || r.bin) === x.i.id);
        return page.by.length || page.words.length ? l : l.sort((a, b) => at(a) - at(b));
    }
    function read() { app.look("project.items", page.words.length || page.bin && page.bin.search ? { recursive: true } : page.bin ? { bin: page.folder } : {}, (v) => { if (t) t.got = v }) }
    function wide(c) { return Theme.px(pulled.name === c.name ? pulled.w : c.width) }
    readonly property real all: cols.reduce((s, c) => s + wide(c), 0)
    onIdsChanged: again.restart()
    Timer { id: again; interval: 40; onTriggered: t.read() }
    Component.onCompleted: read()
    function columns(from) {
        const a = app;
        a.look("project.columns.list", {}, (v) => { const on = Array.from(v.available).filter(c => c.shown).map(c => c.name);
            a.menuAt(from, 0, from.height, Array.from(v.available).filter(c => c.name !== "Name").slice(0, 34).map(c => ({ text: a.us(c.label), icon: c.shown ? "check" : "", run: () => a.run("project.columns.set", { columns: c.shown ? on.filter(n => n !== c.name) : on.concat([c.name]) }, t.read) }))) });
    }
    Flickable {
        id: side
        anchors.fill: parent
        contentWidth: Math.max(width, t.all); clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        C.ScrollBar.horizontal: Scroll {}
        Row {
            id: head
            height: Theme.px(26)
            Repeater {
                model: t.cols
                delegate: Item {
                    id: h
                    required property var modelData
                    readonly property bool by: t.got.sort.column === modelData.name
                    width: t.wide(modelData); height: head.height
                    Txt { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - Theme.px(24)); elide: Text.ElideRight; text: t.app.us(h.modelData.name); color: h.by ? Theme.textPrimary : Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; id: ht }
                    Icon { visible: h.by; anchors.left: ht.right; anchors.leftMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(9); rotation: t.got.sort.descending ? 180 : 0; color: Theme.primary }
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor; onClicked: (e) => { if (e.button === Qt.RightButton) t.columns(h); else { t.page.by = ""; t.app.run("project.sort", { column: h.modelData.name, descending: h.by && !t.got.sort.descending }, t.read) } } }
                    MouseArea {
                        anchors.right: parent.right; width: Theme.px(8); height: parent.height; cursorShape: Qt.SplitHCursor; preventStealing: true
                        property real x0
                        onPressed: (e) => { x0 = mapToItem(t, e.x, 0).x; t.pulled = { name: h.modelData.name, w: h.modelData.width } }
                        onPositionChanged: (e) => t.pulled = { name: h.modelData.name, w: Math.max(40, h.modelData.width + (mapToItem(t, e.x, 0).x - x0) / Theme.px(1)) }
                        onReleased: t.app.run("project.columns.resize", { column: h.modelData.name, width: t.pulled.w }, () => { t.read(); t.pulled = { name: "", w: 0 } })
                        Rectangle { anchors.right: parent.right; width: 1; height: Theme.px(12); anchors.verticalCenter: parent.verticalCenter; color: Theme.line }
                    }
                }
            }
        }
        Rectangle { y: head.height; width: side.contentWidth; height: 1; color: Theme.line }
        ListView {
            y: head.height + 1; width: side.contentWidth; height: side.height - y
            model: t.lines; clip: true
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                id: r
                required property var modelData
                readonly property var i: modelData.i
                readonly property bool on: t.page.chosen.has(i.id)
                width: ListView.view.width; height: Theme.px(28)
                Accessible.role: Accessible.Row; Accessible.name: i.name; Accessible.selected: on
                Rectangle { anchors.fill: parent; radius: Theme.rControl; color: r.on ? Theme.selBg : ma.containsMouse ? Theme.inner : "transparent" }
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: t.cols
                        delegate: Item {
                            id: cell
                            required property var modelData
                            readonly property bool first: modelData.name === "Name"
                            width: t.wide(modelData); height: Theme.px(28)
                            Icon { id: ic; visible: cell.first; x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: visible ? t.page.icon(r.i) : ""; size: Theme.px(13); color: r.i.bin ? Theme.textMuted : t.page.ink(r.i) }
                            Txt { x: cell.first ? ic.x + ic.width + Theme.px(6) : Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - Theme.px(6); elide: Text.ElideRight; textFormat: Text.PlainText; text: cell.first ? r.i.name : cell.modelData.name === "Label" ? (r.i.color ? r.i.color.charAt(0) === "@" ? (t.app.labelOf(r.i.color.slice(1)) || { text: "" }).text : r.i.color : "") : String(r.modelData.r.cells && r.modelData.r.cells[cell.modelData.name] || ""); font.pixelSize: Theme.fsSmall; font.weight: cell.first ? Theme.wStrong : Theme.wBody; color: cell.first ? Theme.textPrimary : Theme.textBody }
                        }
                    }
                }
                Carrier { id: ma; app: t.app; load: () => t.page.load(r.i); onTapped: (m) => { if (r.i.bin) t.page.open(r.i); else t.page.choose(r.i, m) } onTwice: t.page.open(r.i); onMenu: (x, y) => t.page.menu(r.i, r, x, y) }
            }
        }
    }
}
