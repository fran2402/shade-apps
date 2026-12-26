import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade

// Every page as a thumbnail, over the document: select (Ctrl, Shift), drag to move, rotate, delete,
// extract, insert. Each action is one undo step, and nothing is written before the document is saved.
Item {
    id: org
    property var doc
    property var picked: []                // page numbers, sorted
    property int anchor: -1
    property int dropAt: -1                // while dragging: before this page
    signal closed()
    signal notice(string text)
    function open(page) { picked = [page]; anchor = page; visible = true; grid.positionViewAtIndex(page, GridView.Contain); grid.forceActiveFocus() }
    function pick(i, mods) {
        if (mods & Qt.ShiftModifier && anchor >= 0) {
            const a = Math.min(anchor, i), b = Math.max(anchor, i), out = [];
            for (let k = a; k <= b; ++k) out.push(k);
            picked = out;
            return;
        }
        anchor = i;
        picked = mods & Qt.ControlModifier ? (picked.includes(i) ? picked.filter(p => p !== i) : picked.concat([i]).sort((a, b) => a - b)) : [i];
    }
    function all() { picked = Array.from({ length: doc.pageCount }, (x, i) => i) }
    function remove() {
        if (!picked.length) return;
        if (picked.length >= doc.pageCount) { notice("A document needs at least one page"); return; }
        const next = Math.min(picked[0], doc.pageCount - picked.length - 1);
        if (doc.deletePages(picked)) picked = [next];
    }
    function move(before) {
        const n = picked.length, at = before - picked.filter(p => p < before).length;
        if (doc.movePages(picked, before)) picked = Array.from({ length: n }, (x, i) => at + i);
    }
    readonly property int insertAt: picked.length ? picked[picked.length - 1] + 1 : doc ? doc.pageCount : 0
    Connections { target: org.doc; function onPagesChanged() { org.picked = org.picked.filter(p => p < org.doc.pageCount) } }

    FileDialog {
        id: insertDialog
        title: "Insert document"
        nameFilters: ["Documents and images (*.pdf *.epub *.xps *.oxps *.cbz *.png *.jpg *.jpeg *.tif *.tiff *.webp *.svg)", "All files (*)"]
        onAccepted: org.doc.insertFile(org.insertAt, selectedFile.toString())
    }
    FileDialog {
        id: extractDialog
        title: "Extract pages"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "pdf"
        nameFilters: ["PDF documents (*.pdf)"]
        onAccepted: if (org.doc.extractPages(org.picked, selectedFile.toString())) org.notice(org.picked.length + (org.picked.length === 1 ? " page extracted" : " pages extracted"))
    }

    MouseArea { anchors.fill: parent }     // nothing goes through to the pages
    Row {
        id: bar
        x: Theme.s4; y: Theme.s3
        spacing: Theme.px(6)
        readonly property bool some: org.picked.length > 0
        IconButton { compact: true; icon: "arrow-counter-clockwise"; tip: "Rotate left"; enabled: bar.some; onClicked: org.doc.turnPages(org.picked, -90) }
        IconButton { compact: true; icon: "arrow-clockwise"; tip: "Rotate right"; enabled: bar.some; onClicked: org.doc.turnPages(org.picked, 90) }
        IconButton { compact: true; icon: "trash"; kind: "danger"; tip: "Delete pages (Delete)"; enabled: bar.some; onClicked: org.remove() }
        Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
        Button { compact: true; icon: "export"; text: "extract…"; tip: "Save the selected pages as a new document"; enabled: bar.some; onClicked: extractDialog.open() }
        Button { compact: true; icon: "file-plus"; text: "insert document…"; tip: "Insert after the selected page"; onClicked: insertDialog.open() }
        Button { compact: true; icon: "file"; text: "insert blank page"; onClicked: org.doc.insertBlank(org.insertAt) }
        Txt { anchors.verticalCenter: parent.verticalCenter; leftPadding: Theme.s2; text: org.picked.length + " of " + (org.doc ? org.doc.pageCount : 0) + " selected"; color: Theme.textMuted }
    }
    Button { anchors.right: parent.right; anchors.rightMargin: Theme.s4; y: Theme.s3; compact: true; kind: "primary"; text: "done"; onClicked: org.closed() }
    Divider { id: line; anchors.top: bar.bottom; anchors.topMargin: Theme.s3; width: parent.width }

    GridView {
        id: grid
        anchors.top: line.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.s4
        anchors.topMargin: Theme.s3
        clip: true
        acceptedButtons: Qt.NoButton
        readonly property int cols: Math.max(1, Math.floor(width / Theme.px(160)))
        cellWidth: Math.floor(width / cols)
        cellHeight: Theme.px(212)
        model: org.visible && org.doc ? org.doc.pageCount : 0
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: grid }
        Keys.onPressed: (e) => {
            const at = org.picked.length ? org.picked[org.picked.length - 1] : -1;
            const go = (i) => { i = Math.max(0, Math.min(org.doc.pageCount - 1, i)); org.pick(i, e.modifiers & Qt.ShiftModifier); grid.positionViewAtIndex(i, GridView.Contain) };
            if (e.key === Qt.Key_Delete) org.remove();
            else if (e.key === Qt.Key_Left) go(at - 1);
            else if (e.key === Qt.Key_Right) go(at + 1);
            else if (e.key === Qt.Key_Up) go(at - grid.cols);
            else if (e.key === Qt.Key_Down) go(at + grid.cols);
            else return;
            e.accepted = true;
        }
        delegate: Item {
            id: cell
            required property int index
            readonly property bool on: org.picked.includes(index)
            readonly property real w: org.doc.epoch >= 0 ? org.doc.pageWidth(index) : 1
            readonly property real h: org.doc.epoch >= 0 ? org.doc.pageHeight(index) : 1
            readonly property real k: Math.min(Theme.px(124) / w, Theme.px(164) / h)
            width: grid.cellWidth
            height: grid.cellHeight
            opacity: on && org.dropAt >= 0 ? 0.45 : 1
            Rectangle { anchors.fill: parent; anchors.margins: Theme.px(3); radius: Theme.rounding; color: cell.on ? Theme.selBg : area.containsMouse ? Theme.inner : "transparent" }
            Rectangle {
                id: leaf
                width: cell.w * cell.k; height: cell.h * cell.k
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.px(10) + (Theme.px(164) - height) / 2
                color: "#ffffff"
                Image {
                    anchors.fill: parent
                    asynchronous: true
                    source: "image://page/" + org.doc.key + "/" + cell.index + "/" + Math.round(cell.k * Screen.devicePixelRatio * 1000) + "/" + (org.doc.epoch >= 0 ? org.doc.revision(cell.index) : 0)
                }
            }
            Txt { anchors.horizontalCenter: parent.horizontalCenter; y: Theme.px(182); text: org.doc.epoch >= 0 ? org.doc.pageLabel(cell.index) : ""; color: cell.on ? Theme.textPrimary : Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: cell.on ? Theme.wStrong : Theme.wBody }
            Rectangle { visible: org.dropAt === cell.index; width: Theme.px(3); height: parent.height - Theme.px(16); y: Theme.px(8); x: -width / 2; radius: 1; color: Theme.primary }
            Rectangle { visible: org.dropAt === cell.index + 1 && cell.index === org.doc.pageCount - 1; width: Theme.px(3); height: parent.height - Theme.px(16); y: Theme.px(8); x: parent.width - width; radius: 1; color: Theme.primary }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                property point from
                property bool plain: false
                onPressed: (m) => {
                    grid.forceActiveFocus();
                    from = Qt.point(m.x, m.y);
                    plain = cell.on && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier));   // of several: kept, in case it is a drag
                    if (!plain) org.pick(cell.index, m.modifiers);
                }
                onPositionChanged: (m) => {
                    if (!pressed || (org.dropAt < 0 && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < Theme.px(8))) return;
                    const p = mapToItem(grid.contentItem, m.x, m.y);
                    const c = Math.max(0, Math.min(grid.cols, Math.round(p.x / grid.cellWidth))), r = Math.max(0, Math.floor(p.y / grid.cellHeight));
                    org.dropAt = Math.max(0, Math.min(org.doc.pageCount, r * grid.cols + c));
                }
                onReleased: { const at = org.dropAt; org.dropAt = -1; if (at >= 0) org.move(at); else if (plain) org.pick(cell.index, 0) }
                onCanceled: org.dropAt = -1
            }
        }
    }
}
