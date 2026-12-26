import QtQuick
import Shade

// What lies on a sheet without being in a cell: moved by dragging it, sized by its corner.
Item {
    id: f
    required property var sheet
    required property string kind
    property var what: ({ rect: [0, 0, 10, 10], id: 0 })
    property bool chosen: false
    property var live: null
    property alias area: drag
    default property alias inner: hold.data
    readonly property var r: live || what.rect
    signal taken()
    x: Math.round(at(0)); y: Math.round(at(1))
    width: r[2] * sheet.zoom; height: r[3] * sheet.zoom
    // (it doesn't freeze with the rows and columns: as far as the sheet has scrolled)
    function at(i) { return i ? sheet.scrolledY(r[1]) : sheet.scrolledX(r[0]) }
    onWhatChanged: live = null
    function finish() {
        if (!live) return;
        const l = live, w = what.rect, p = { kind: kind, id: what.id };
        if (Math.abs(l[0] - w[0]) + Math.abs(l[1] - w[1]) + Math.abs(l[2] - w[2]) + Math.abs(l[3] - w[3]) < 1) { live = null; return }
        const a = sheet.anchorOf(l[0], l[1]);
        sheet.app.run("object.move", Object.assign(p, a, { width: l[2], height: l[3] }), () => f.live = null);
    }
    MouseArea {
        id: drag
        anchors.fill: parent
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor
        property point from
        onPressed: (m) => { from = mapToItem(f.sheet, m.x, m.y); f.taken() }
        onPositionChanged: (m) => { if (!pressed) return; const q = mapToItem(f.sheet, m.x, m.y), w = f.what.rect; if (!f.live && Math.abs(q.x - from.x) + Math.abs(q.y - from.y) < 4) return; f.live = [Math.max(0, w[0] + (q.x - from.x) / f.sheet.zoom), Math.max(0, w[1] + (q.y - from.y) / f.sheet.zoom), w[2], w[3]] }
        onReleased: f.finish()
    }
    Item { id: hold; anchors.fill: parent }
    Rectangle { visible: f.chosen; anchors.fill: parent; color: "transparent"; border.width: Theme.selOutline; border.color: Theme.primary; radius: f.kind === "chart" ? Theme.rControl : 0 }
    Rectangle {
        visible: f.chosen
        x: parent.width - width / 2 - 1; y: parent.height - height / 2 - 1
        width: Theme.px(9); height: width; color: Theme.primary; border.width: 1; border.color: Theme.solidRaised
        MouseArea {
            anchors.fill: parent; anchors.margins: -Theme.px(4)
            cursorShape: Qt.SizeFDiagCursor
            property point from
            onPressed: (m) => from = mapToItem(f.sheet, m.x, m.y)
            onPositionChanged: (m) => {
                const q = mapToItem(f.sheet, m.x, m.y), w = f.what.rect;
                let a = Math.max(24, w[2] + (q.x - from.x) / f.sheet.zoom), b = Math.max(24, w[3] + (q.y - from.y) / f.sheet.zoom);
                if (f.kind === "image" && !(m.modifiers & Qt.ShiftModifier)) { const k = Math.max(a / w[2], b / w[3]); a = w[2] * k; b = w[3] * k }
                f.live = [w[0], w[1], a, b];
            }
            onReleased: f.finish()
        }
    }
}
