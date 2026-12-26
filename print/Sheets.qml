import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadePrint

// The preview: the sheets that will come out, front and back side by side. Either all of them, more or
// fewer to a row, or one at a time, as close as wanted.
Item {
    id: v
    property var doc: null                  // Pages with something in it, or null
    property var sides: []                  // the plan (layout.h)
    property bool duplex: false
    property bool gray: false
    property bool pdf: false                // pages of a file, not sheets of paper
    property bool pickable: false
    signal leaveOut(int page)

    readonly property int faces: duplex ? 2 : 1
    readonly property int count: Math.ceil(sides.length / faces)
    property bool wantOne: Store.value("view", "all") === "one"
    readonly property bool one: wantOne || count <= 1
    property int at: 0                      // the sheet in view
    property real zoom: 1                   // one sheet: 1 is all of it
    property int perRow: 0                  // all sheets: so many to a row, 0 is as fits
    onCountChanged: at = Math.max(0, Math.min(at, count - 1))

    function show(single) { wantOne = single; Store.setValue("view", single ? "one" : "all"); zoom = 1; if (!single) Qt.callLater(() => grid.positionViewAtIndex(v.at, GridView.Contain)) }
    function step(by) {
        at = Math.max(0, Math.min(count - 1, at + by));
        if (one) { flick.contentX = 0; flick.contentY = 0 } else grid.positionViewAtIndex(at, GridView.Contain);
    }
    function closer(by) {
        if (one) { zoomTo(zoom * Math.pow(1.25, by), flick.width / 2, flick.height / 2); return }
        const n = Math.max(1, Math.min(12, columns - by));
        if (n === columns && by > 0) show(true); else perRow = n;
    }
    function fit() { zoom = 1; perRow = 0 }
    // the point under the pointer stays where it is
    function zoomTo(z, x, y) {
        z = Math.max(1, Math.min(6, z));
        if (Math.abs(z - 1) < 0.02) z = 1;
        const fx = (flick.contentX + x) / flick.contentWidth, fy = (flick.contentY + y) / flick.contentHeight;
        zoom = z;
        flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, fx * flick.contentWidth - x));
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, fy * flick.contentHeight - y));
    }
    function name(i) {
        if (doc === null) return "Layout preview";
        return (pdf ? "Page " : "Sheet ") + (i + 1) + (duplex ? ", front and back" : "");
    }

    // the largest side there is: every cell has room for it
    readonly property var most: sides.reduce((m, s) => ({ w: Math.max(m.w, s.w), h: Math.max(m.h, s.h) }), { w: 1, h: 1 })
    readonly property real gap: Theme.px(18)
    readonly property int columns: Math.max(1, Math.min(count, perRow || Math.floor(width / (Theme.px(duplex ? 330 : 190) * (most.w > most.h ? 1.3 : 1)))))
    readonly property real cellK: {          // px per mm
        const w = (grid.cellWidth - gap * 2 - (faces - 1) * Theme.px(4)) / faces;
        return Math.max(0.02, Math.min(w / most.w, (grid.height - gap * 2 - Theme.px(28)) / most.h));
    }

    component Sheet: Row {
        id: sheet
        property int index: 0
        property real k: 1
        spacing: Theme.px(4)
        Repeater {
            model: v.faces
            delegate: Paper {
                required property int index
                readonly property var s: v.sides[sheet.index * v.faces + index] || null
                readonly property var like: s || v.sides[sheet.index * v.faces] || v.most
                width: Math.round(like.w * sheet.k)
                height: Math.round(like.h * sheet.k)
                side: s
                doc: v.doc
                gray: v.gray
                pickable: v.pickable
                onPicked: (p) => v.leaveOut(p)
                Txt { visible: !parent.s || !parent.s.items.length; anchors.centerIn: parent; text: "Blank"; color: "#6a707b"; font.pixelSize: Theme.fsSmall }
            }
        }
    }

    GridView {
        id: grid
        visible: !v.one
        anchors { fill: parent; bottomMargin: bar.height; margins: Theme.s2 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cellWidth: Math.floor(width / v.columns)
        cellHeight: v.count <= v.columns ? height : Math.ceil(v.most.h * v.cellK) + v.gap * 2 + Theme.px(20)
        model: v.one ? 0 : v.count
        cacheBuffer: Math.max(0, height)
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: grid; onCtrlWheel: (e) => { if (wheelRest.ready(e)) v.closer(e.angleDelta.y + e.pixelDelta.y > 0 ? 1 : -1) } }
        delegate: Item {
            id: cell
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            Column {
                anchors.centerIn: parent
                spacing: Theme.s2
                Sheet {
                    anchors.horizontalCenter: parent.horizontalCenter
                    index: cell.index
                    k: v.cellK
                    TapHandler { onTapped: { v.at = cell.index; v.show(true) } }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                Txt { anchors.horizontalCenter: parent.horizontalCenter; text: v.name(cell.index); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            }
        }
    }

    Flickable {
        id: flick
        visible: v.one && v.count > 0
        anchors { fill: parent; bottomMargin: bar.height }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        readonly property real room: Theme.px(26)
        readonly property var first: v.sides[v.at * v.faces] || v.most
        readonly property real fitK: Math.max(0.02, Math.min((width - room * 2 - (v.faces - 1) * Theme.px(4)) / (first.w * v.faces), (height - room * 2) / first.h))
        // (worked out, not read off the sheet: a Row takes its size a moment later, too late for zoomTo)
        contentWidth: Math.max(width, first.w * v.faces * fitK * v.zoom + (v.faces - 1) * Theme.px(4) + room * 2)
        contentHeight: Math.max(height, first.h * fitK * v.zoom + room * 2)
        C.ScrollBar.vertical: Scroll {}
        C.ScrollBar.horizontal: Scroll { orientation: Qt.Horizontal }
        SmoothScroll { enabled: v.zoom > 1; flickable: flick; onCtrlWheel: (e, p) => v.zoomTo(v.zoom * zoomOf(e), p.x, p.y) }
        // all of it in view: the wheel turns the pages
        WheelHandler {
            enabled: v.zoom <= 1
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedModifiers: Qt.KeyboardModifierMask
            onWheel: (e) => {
                if (e.modifiers & Qt.ControlModifier) v.zoomTo(v.zoom * Math.pow(1.1, (e.angleDelta.y || e.pixelDelta.y * 4) / 120), point.position.x, point.position.y);
                else if (wheelRest.ready(e)) v.step(e.angleDelta.y + e.pixelDelta.y < 0 ? 1 : -1);
            }
        }
        Item {
            width: flick.contentWidth
            height: flick.contentHeight
            Sheet { id: big; anchors.centerIn: parent; index: v.at; k: flick.fitK * v.zoom }
            TapHandler { onDoubleTapped: (p) => v.zoomTo(v.zoom > 1 ? 1 : 2.5, p.position.x - flick.contentX, p.position.y - flick.contentY) }
        }
    }
    // one step for a notch; fingers on a touchpad send dozens of events for one
    QtObject {
        id: wheelRest
        property real sum: 0
        property real last: 0
        function ready(e) {
            const now = Date.now(), d = e.angleDelta.y || e.pixelDelta.y * 2;
            if (now - last > 300 || sum * d < 0) sum = 0;
            last = now; sum += d;
            if (Math.abs(sum) < 100) return false;
            sum = 0;
            return true;
        }
    }

    // ── how it is looked at
    Item {
        id: bar
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.padX; rightMargin: Theme.padX }
        height: Theme.control + 2 * Theme.s2
        Pick {
            visible: v.count > 1
            name: "Preview"
            options: [{ value: "one", text: v.pdf ? "single page" : "single sheet", icon: "file" }, { value: "all", text: "overview", icon: "squares-four" }]
            value: v.one ? "one" : "all"
            onPicked: (w) => v.show(w === "one")
        }
        Row {
            visible: v.one && v.count > 1
            anchors.centerIn: parent
            spacing: Theme.s2
            IconButton { compact: true; icon: "caret-left"; tip: "previous (←)"; enabled: v.at > 0; onClicked: v.step(-1) }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: (v.at + 1) + " / " + v.count; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
            IconButton { compact: true; icon: "caret-right"; tip: "next (→)"; enabled: v.at < v.count - 1; onClicked: v.step(1) }
        }
        Txt { visible: v.count === 1; anchors.verticalCenter: parent.verticalCenter; text: v.name(0); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            IconButton { compact: true; icon: "magnifying-glass-minus"; tip: v.one ? "zoom out (Ctrl+−)" : "zoom out (Ctrl+−)"; enabled: v.one ? v.zoom > 1 : v.columns < Math.min(12, v.count); onClicked: v.closer(-1) }
            IconButton { compact: true; icon: "corners-out"; tip: "fit (Ctrl+0)"; enabled: v.zoom > 1 || v.perRow > 0; onClicked: v.fit() }
            IconButton { compact: true; icon: "magnifying-glass-plus"; tip: v.one ? "zoom in (Ctrl++)" : "zoom in (Ctrl++)"; onClicked: v.closer(1) }
        }
    }
}
