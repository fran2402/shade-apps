import QtQuick
import QtQuick.Shapes
import QtQuick.Controls.Basic as C
import Shade

// The pages, one or two per row, scrolled continuously. Pages render off the GUI thread at the
// zoom settled 120 ms after the last change; until then the current image is stretched, over a
// low-resolution copy, so zooming and scrolling never wait for MuPDF.
// Scrolling is SmoothScroll's; pinch or Ctrl+wheel zooms about the point under the pointer.
// One MouseArea over the whole view does every tool, so a selection can run over any number of
// pages. Positions on a page are in PDF points, before the view's own turning.
ListView {
    id: view
    property var doc
    property real zoom: 1                 // 1 = 100 % (96 dpi)
    property int perRow: 1
    property bool cover: false            // two per row: the first page by itself
    property int turn: 0                  // how the view is turned: 0 90 180 270 (the file isn't)
    // select · hand · area · highlight · underline · strike · note · text · ink · rectangle · ellipse ·
    // line · arrow · eraser · signature
    property string tool: "select"
    property color ink: Theme.yellow
    property real inkWidth: 2             // points
    property int currentHit: -1
    property bool dark: false             // Ctrl+Shift+D: inverted grey, the paper transparent
    property var sel: ({})                // the live selection: doc.span()
    readonly property bool hasSelection: !!sel.pages
    property var live: null               // what is being drawn: { page, type, points }
    property var moving: null             // an annotation being dragged: { note, dx, dy }
    property var editing: null            // the form field being typed in
    signal noteRequested(int page, real x, real y, real gx, real gy)
    signal textRequested(int page, real x, real y, real w, real h, real gx, real gy)
    signal signatureRequested(int page, real x, real y, real w, real h)
    signal areaCopied(bool ok)
    signal choiceAsked(var field, real gx, real gy)
    signal linkOpened(string uri)
    signal noteOpened(var note, real gx, real gy)
    signal leaving()                      // before a jump: where it was can be kept

    readonly property bool marks: tool === "highlight" || tool === "underline" || tool === "strike"
    readonly property int gap: Theme.px(16)             // between pages, and around them
    readonly property real ppt: zoom * 96 / 72          // screen pixels per PDF point
    property real renderScale: ppt
    readonly property real dpr: Screen.devicePixelRatio
    readonly property int currentPage: {
        const item = itemAt(width / 2, contentY + height * 0.3);
        return item ? item.firstPage : 0;
    }

    clip: true
    spacing: gap
    topMargin: gap
    bottomMargin: gap
    cacheBuffer: 1600
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 6000
    acceptedButtons: Qt.NoButton
    readonly property int count_: doc ? doc.pageCount : 0
    model: perRow === 1 ? count_ : cover ? (count_ ? 1 + Math.ceil((count_ - 1) / 2) : 0) : Math.ceil(count_ / 2)
    contentWidth: Math.max(width, rowWidth() + gap * 3)
    flickableDirection: Flickable.AutoFlickIfNeeded
    C.ScrollBar.vertical: Scroll { z: 3 }
    C.ScrollBar.horizontal: Scroll { z: 3 }

    // ── rows and pages
    function firstOf(row) { return perRow === 1 ? row : cover ? (row ? row * 2 - 1 : 0) : row * 2 }
    function rowOf(page) { return perRow === 1 ? page : cover ? Math.ceil(page / 2) : Math.floor(page / 2) }
    function sizeOf(row) { return perRow === 1 || (cover && row === 0) ? 1 : Math.min(2, count_ - firstOf(row)) }
    function wide(page) { return !doc || doc.epoch < 0 ? 0 : turn % 180 ? doc.pageHeight(page) : doc.pageWidth(page) }
    function high(page) { return !doc || doc.epoch < 0 ? 0 : turn % 180 ? doc.pageWidth(page) : doc.pageHeight(page) }
    function rowWidth() {
        if (!count_) return 0;
        let w = 0;
        for (let i = 0; i < perRow && i < count_; ++i) w += wide(i) * ppt;
        return w + (perRow - 1) * gap;
    }
    function jump(page, yPt) {
        positionViewAtIndex(rowOf(page), ListView.Beginning);
        if (yPt !== undefined && yPt > 0 && turn === 0) contentY = clampY(contentY + yPt * ppt - gap * 1.5);
    }
    function go(page, yPt) { leaving(); jump(page, yPt) }
    // where it is: the page at the top and how far into it, in points
    function here() {
        const it = itemAt(width / 2, contentY + gap) || itemAt(width / 2, contentY + gap * 2.5);
        return it ? { page: it.firstPage, y: (contentY - it.y) / ppt } : { page: currentPage, y: 0 };
    }
    function show(h) {
        positionViewAtIndex(rowOf(h.page), ListView.Beginning);
        forceLayout();
        const it = itemAtIndex(rowOf(h.page));
        if (it) contentY = clampY(it.y + h.y * ppt);
    }
    // the page under a point of the view (nearest: or beside it): { page, x, y, item }
    function pageAt(vx, vy, nearest) {
        let row = itemAt(contentWidth / 2, contentY + vy);
        if (!row && nearest) row = itemAt(contentWidth / 2, contentY + vy + gap) || itemAt(contentWidth / 2, contentY + vy - gap)
            || (vy < height / 2 ? itemAtIndex(indexAt(contentWidth / 2, contentY + gap + 1)) : itemAtIndex(count - 1));
        if (!row) return null;
        let best = null, near = 1e9;
        for (let i = 0; i < row.pages.count; ++i) {
            const it = row.pages.itemAt(i);
            if (!it) continue;
            const p = it.sheet.mapFromItem(view, vx, vy);
            const away = Math.max(0, -p.x, p.x - it.sheet.width) + Math.max(0, -p.y, p.y - it.sheet.height);
            if (away < near) { near = away; best = { page: it.page, x: p.x / ppt, y: p.y / ppt, item: it }; }
        }
        return best && (near === 0 || nearest) ? best : null;
    }

    // ── selecting
    function clearSelection() { sel = ({}) }
    function selectionText() { return hasSelection ? doc.spanText(sel) : "" }
    function selectAll() {
        const n = count_ - 1;
        sel = doc.span(0, 0, 0, n, doc.pageWidth(n), doc.pageHeight(n), 0);
    }
    onDocChanged: { clearSelection(); editing = null; live = null; moving = null }

    // ── form fields
    property Item editor: null
    // what is typed goes into the document now: before a save, another tab … (focusing the view isn't
    // enough: it is a focus scope and hands the focus back to the field)
    function endEditing() { const e = editor; if (e) e.commit(); editing = null; forceActiveFocus() }
    function fieldAt(p) { return p ? doc.fields(p.page).find(f => !f.readOnly && p.x >= f.x && p.x <= f.x + f.w && p.y >= f.y && p.y <= f.y + f.h) : undefined }
    function use(f, gx, gy) {
        if (f.type === "text") editing = f;
        else if (f.type === "check" || f.type === "radio") doc.setField(f.page, f.index, true);
        else if (f.type === "combo" || f.type === "list") choiceAsked(f, gx, gy);
        else if (f.type === "signature" && !f.value) signatureRequested(f.page, f.x, f.y, f.w, f.h);
    }
    // Tab: the next text field, on this page or a later one
    function nextField(f, d) {
        for (let p = f.page, k = 0; k < count_; ++k, p = (p + d + count_) % count_) {
            let l = doc.fields(p).filter(o => o.type === "text" && !o.readOnly);
            if (d < 0) l.reverse();
            if (k === 0) l = l.filter(o => (o.index - f.index) * d > 0);
            if (!l.length) continue;
            const it = itemAtIndex(rowOf(p));
            if (!it || it.y + l[0].y * ppt < contentY || it.y + (l[0].y + l[0].h) * ppt > contentY + height) jump(p, Math.max(1, l[0].y - 60));
            editing = l[0];
            return;
        }
        editing = null;
    }

    onPptChanged: settle.restart()
    Timer { id: settle; interval: 120; onTriggered: view.renderScale = view.ppt }

    delegate: Item {
        id: rowItem
        required property int index
        readonly property int firstPage: view.firstOf(index)
        readonly property alias pages: reps
        width: view.contentWidth
        height: pagesRow.height

        Row {
            id: pagesRow
            spacing: view.gap
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                id: reps
                model: view.sizeOf(rowItem.index)
                delegate: Item {
                    id: pg
                    required property int index
                    readonly property int page: rowItem.firstPage + index
                    readonly property alias sheet: paper
                    property int rev: view.doc.epoch >= 0 ? view.doc.revision(page) : 0
                    width: view.wide(page) * view.ppt
                    height: view.high(page) * view.ppt

                    Connections {
                        target: view.doc
                        function onPageChanged(p) { if (p === pg.page) pg.rev = view.doc.revision(pg.page) }
                        function onPagesChanged() { pg.rev = view.doc.revision(pg.page) }
                    }

                    Item {
                        id: paper
                        anchors.centerIn: parent
                        width: (view.turn % 180 ? pg.height : pg.width)
                        height: (view.turn % 180 ? pg.width : pg.height)
                        rotation: view.turn

                        Rectangle {
                            anchors.fill: parent
                            color: view.dark ? "transparent" : "#ffffff"
                            Rectangle {           // the page's edge: a soft shadow, or a hairline in dark mode
                                z: -1
                                anchors.fill: parent
                                anchors.margins: -1
                                color: "transparent"
                                border.width: 1
                                border.color: view.dark ? Theme.hair : Qt.rgba(0, 0, 0, 0.35)
                            }
                        }
                        Image {                   // low-res stand-in until the sharp page is in: hidden then,
                            anchors.fill: parent  // or with transparent paper (dark) it shows through as a glow
                            visible: sharp.status !== Image.Ready
                            asynchronous: true
                            smooth: true
                            source: "image://page/" + view.doc.key + "/" + pg.page + "/250/" + pg.rev + (view.dark ? "/dark" : "")
                        }
                        Image {
                            id: sharp
                            anchors.fill: parent
                            asynchronous: true
                            smooth: true
                            source: "image://page/" + view.doc.key + "/" + pg.page + "/"
                                    + Math.round(view.renderScale * view.dpr * 1000) + "/" + pg.rev + (view.dark ? "/dark" : "")
                        }

                        Repeater {               // the form's fields: where something can be filled in
                            id: fieldMarks
                            model: view.tool === "select" ? view.doc.fields(pg.page) : []
                            Connections { target: view.doc; function onFieldsChanged(p) { if (p === pg.page) fieldMarks.model = Qt.binding(() => view.tool === "select" ? view.doc.fields(pg.page) : []) } }
                            delegate: Rectangle {
                                required property var modelData
                                visible: !modelData.readOnly && modelData.type !== "button"
                                x: modelData.x * view.ppt; y: modelData.y * view.ppt
                                width: modelData.w * view.ppt; height: modelData.h * view.ppt
                                color: Qt.rgba(0.24, 0.45, 0.9, 0.12)
                            }
                        }
                        Repeater {               // search hits on this page
                            model: view.doc.hits.map((h, i) => ({ h: h, i: i })).filter(o => o.h.page === pg.page)
                            delegate: Repeater {
                                id: hit
                                required property var modelData
                                readonly property bool current: modelData.i === view.currentHit
                                model: modelData.h.rects
                                delegate: Rectangle {
                                    required property var modelData
                                    x: modelData.x * view.ppt; y: modelData.y * view.ppt
                                    width: modelData.w * view.ppt; height: modelData.h * view.ppt
                                    color: Qt.rgba(1, 0.8, 0.2, hit.current ? 0.55 : 0.3)
                                    border.width: hit.current ? 2 : 0
                                    border.color: Theme.primary
                                }
                            }
                        }
                        Repeater {               // the selection
                            model: { const here = view.hasSelection ? view.sel.pages.find(p => p.page === pg.page) : null; return here ? here.rects : [] }
                            delegate: Rectangle {
                                required property var modelData
                                x: modelData.x * view.ppt
                                y: (modelData.y + (view.tool === "underline" ? modelData.h - 1.2 : view.tool === "strike" ? modelData.h / 2 : 0)) * view.ppt
                                width: modelData.w * view.ppt
                                height: (view.tool === "underline" || view.tool === "strike" ? 1.2 : modelData.h) * view.ppt
                                color: view.tool === "highlight" ? Theme.soft(view.ink, 0.45) : view.marks ? view.ink : Qt.rgba(0.24, 0.45, 0.9, 0.3)
                            }
                        }
                        Loader {                 // the stroke, shape or rectangle being drawn
                            active: !!view.live && view.live.page === pg.page
                            sourceComponent: Shape {
                                ShapePath {
                                    strokeColor: view.live && view.live.frame ? Theme.primary : view.ink
                                    strokeWidth: view.live && view.live.frame ? 1.5 : view.inkWidth * view.ppt
                                    strokeStyle: view.live && view.live.frame ? ShapePath.DashLine : ShapePath.SolidLine
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    PathPolyline { path: view.live ? view.outline(view.live) : [] }
                                }
                            }
                        }
                        Rectangle {              // an annotation being moved
                            readonly property var m: view.moving && view.moving.note.page === pg.page ? view.moving : null
                            visible: !!m
                            x: m ? (m.note.x + m.dx) * view.ppt : 0; y: m ? (m.note.y + m.dy) * view.ppt : 0
                            width: m ? m.note.w * view.ppt : 0; height: m ? m.note.h * view.ppt : 0
                            color: Theme.soft(Theme.primary, 0.12)
                            border.width: 1
                            border.color: Theme.primary
                        }
                        Loader {                 // typing into a text field
                            active: !!view.editing && view.editing.page === pg.page
                            sourceComponent: Rectangle {
                                id: editor
                                Component.onCompleted: view.editor = editor
                                Component.onDestruction: if (view.editor === editor) view.editor = null
                                readonly property var f: view.editing
                                property bool dropped: false
                                x: f.x * view.ppt; y: f.y * view.ppt
                                width: f.w * view.ppt; height: f.h * view.ppt
                                color: "#ffffff"
                                border.width: Theme.selOutline
                                border.color: Theme.primary
                                function commit() {
                                    if (dropped) return;
                                    dropped = true;
                                    if (input.text !== f.value) view.doc.setField(f.page, f.index, input.text);
                                }
                                TextEdit {
                                    id: input
                                    anchors.fill: parent
                                    anchors.margins: 2 * view.ppt
                                    clip: true
                                    text: editor.f.value
                                    color: "#111111"
                                    font.family: "sans-serif"
                                    font.pixelSize: Math.max(6, (editor.f.lines ? 11 : Math.min(12, editor.f.h * 0.62)) * view.ppt)
                                    verticalAlignment: editor.f.lines ? TextEdit.AlignTop : TextEdit.AlignVCenter
                                    wrapMode: editor.f.lines ? TextEdit.Wrap : TextEdit.NoWrap
                                    selectByMouse: true
                                    onTextChanged: if (editor.f.max > 0 && length > editor.f.max) remove(editor.f.max, length)
                                    Component.onCompleted: { forceActiveFocus(); selectAll() }
                                    onActiveFocusChanged: if (!activeFocus) { editor.commit(); if (view.editing === editor.f) view.editing = null }
                                    Keys.onPressed: (e) => {
                                        const f = editor.f;
                                        if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { editor.commit(); view.nextField(f, e.key === Qt.Key_Tab ? 1 : -1); }
                                        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !f.lines) view.endEditing();
                                        else if (e.key === Qt.Key_Escape) { editor.dropped = true; view.endEditing(); }
                                        else return;
                                        e.accepted = true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // a drawn thing as points on the screen (the engine draws it again as an annotation)
    function outline(o) {
        const p = o.points.map(q => Qt.point(q.x * ppt, q.y * ppt)), a = p[0], b = p[p.length - 1];
        if (o.type === "ink" || p.length < 2) return p.length < 2 ? [a, Qt.point(a.x + 0.1, a.y)] : p;
        if (o.type === "line") return [a, b];
        if (o.type === "arrow") {
            const t = Math.atan2(b.y - a.y, b.x - a.x), l = Math.max(6, inkWidth * 5) * ppt;
            const end = (d) => Qt.point(b.x - l * Math.cos(t + d), b.y - l * Math.sin(t + d));
            return [a, b, end(0.4), b, end(-0.4)];
        }
        if (o.type === "ellipse") {
            const out = [];
            for (let i = 0; i <= 48; ++i) { const t = i / 24 * Math.PI; out.push(Qt.point((a.x + b.x) / 2 + (b.x - a.x) / 2 * Math.cos(t), (a.y + b.y) / 2 + (b.y - a.y) / 2 * Math.sin(t))) }
            return out;
        }
        return [a, Qt.point(b.x, a.y), b, Qt.point(a.x, b.y), a];
    }

    // ── the mouse
    MouseArea {
        id: mouse
        parent: view
        anchors.fill: parent
        z: 1
        enabled: view.count_ > 0
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        preventStealing: true
        property var start: null              // pageAt() of the press
        property point from                   // …in the view
        property point grabbed                // the scroll position then
        property string act                   // pan · text · move · draw · erase
        property bool dragged: false
        property int clicks: 0
        property double last: 0
        readonly property var framed: ["area", "text", "signature"]
        property int hint: Qt.ArrowCursor
        cursorShape: act === "pan" ? Qt.ClosedHandCursor : view.tool === "hand" ? Qt.OpenHandCursor
                   : view.tool === "select" ? hint : view.marks ? Qt.IBeamCursor : Qt.CrossCursor

        function on(p, x, y) {                // a point of the view on the page the drag began on
            const q = p.item.sheet.mapFromItem(view, x, y);
            return Qt.point(Math.max(0, Math.min(view.doc.pageWidth(p.page), q.x / view.ppt)), Math.max(0, Math.min(view.doc.pageHeight(p.page), q.y / view.ppt)));
        }
        function erase(x, y) {
            const p = view.pageAt(x, y, false);
            const a = p ? view.doc.annotationAt(p.page, p.x, p.y, 5 / view.ppt) : {};
            if (a.type) view.doc.removeAnnotation(a.page, a.index);
        }
        onPressed: (m) => {
            const p = view.pageAt(m.x, m.y, true), e = view.editing;
            if (e && p && p.page === e.page && p.x >= e.x && p.x <= e.x + e.w && p.y >= e.y && p.y <= e.y + e.h) { m.accepted = false; return; }
            view.endEditing();
            const again = Date.now() - last < 400 && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 6;
            clicks = again ? clicks % 3 + 1 : 1;
            last = Date.now();
            from = Qt.point(m.x, m.y);
            start = p;
            dragged = false;
            if (m.button === Qt.MiddleButton || view.tool === "hand") { act = "pan"; grabbed = Qt.point(view.contentX, view.contentY); return; }
            if (!p) { act = ""; view.clearSelection(); return; }
            if (view.tool === "eraser") { act = "erase"; erase(m.x, m.y); return; }
            if (view.tool === "note") { act = "note"; return; }
            if (view.tool !== "select" && !view.marks) {
                act = "draw";
                view.live = { page: p.page, type: framed.includes(view.tool) ? "rectangle" : view.tool, frame: framed.includes(view.tool), points: [on(p, m.x, m.y)] };
                return;
            }
            act = "text";
            if (clicks > 1) { view.sel = view.doc.span(p.page, p.x, p.y, p.page, p.x, p.y, clicks - 1); return; }
            if (m.modifiers & Qt.ShiftModifier && view.hasSelection) {
                const f = view.sel.from;
                start = { page: f.page, x: f.x, y: f.y, item: p.item };
                view.sel = view.doc.span(f.page, f.x, f.y, p.page, p.x, p.y, 0);
                dragged = true;
                return;
            }
            view.clearSelection();
            if (view.tool !== "select") return;
            const a = view.doc.annotationAt(p.page, p.x, p.y, 3 / view.ppt);
            if (a.type && !["highlight", "underline", "strike", "other"].includes(a.type)) { act = "move"; view.moving = null; grabbedNote = a; }
        }
        property var grabbedNote: null
        onPositionChanged: (m) => {
            if (!pressed) { look(m.x, m.y); return; }
            if (!dragged && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 4) return;
            dragged = true;
            if (act === "pan") {
                view.contentX = view.clampX(grabbed.x - (m.x - from.x));
                view.contentY = view.clampY(grabbed.y - (m.y - from.y));
            } else if (act === "text") {
                extend(m.x, m.y);
            } else if (act === "erase") {
                erase(m.x, m.y);
            } else if (act === "move") {
                const q = on(start, m.x, m.y);
                view.moving = { note: grabbedNote, dx: q.x - start.x, dy: q.y - start.y };
            } else if (act === "draw") {
                const q = on(start, m.x, m.y), l = view.live.points;
                if (view.tool === "ink") {
                    const e = l[l.length - 1];
                    if (Math.abs(e.x - q.x) + Math.abs(e.y - q.y) < 0.8) return;
                    view.live = Object.assign({}, view.live, { points: l.concat([q]) });
                } else {
                    // Shift: a square, a circle, a line at a multiple of 45°
                    if (m.modifiers & Qt.ShiftModifier && !view.live.frame) {
                        const dx = q.x - l[0].x, dy = q.y - l[0].y;
                        if (view.tool === "line" || view.tool === "arrow") {
                            const t = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * Math.PI / 4, r = Math.hypot(dx, dy);
                            q.x = l[0].x + r * Math.cos(t); q.y = l[0].y + r * Math.sin(t);
                        } else {
                            const r = Math.min(Math.abs(dx), Math.abs(dy));
                            q.x = l[0].x + (dx < 0 ? -r : r); q.y = l[0].y + (dy < 0 ? -r : r);
                        }
                    }
                    view.live = Object.assign({}, view.live, { points: [l[0], q] });
                }
            }
        }
        function extend(x, y) {
            const p = view.pageAt(Math.max(0, Math.min(width, x)), Math.max(0, Math.min(height, y)), true);
            if (p && clicks < 3) view.sel = view.doc.span(start.page, start.x, start.y, p.page, p.x, p.y, clicks > 1 ? 1 : 0);
        }
        Timer {                               // selecting past the edge: the pages move along
            interval: 16
            repeat: true
            running: mouse.act === "text" && mouse.dragged && mouse.pressed
            onTriggered: {
                const over = mouse.mouseY < 20 ? mouse.mouseY - 20 : mouse.mouseY > view.height - 20 ? mouse.mouseY - view.height + 20 : 0;
                if (!over) return;
                const y = view.clampY(view.contentY + Math.max(-40, Math.min(40, over * 0.6)));
                if (y !== view.contentY) { view.contentY = y; mouse.extend(mouse.mouseX, mouse.mouseY); }
            }
        }
        onCanceled: { act = ""; view.live = null; view.moving = null }
        onReleased: (m) => {
            const did = act, p = start, g = mapToItem(null, m.x, m.y);
            act = "";
            if (did === "text" && (dragged || clicks > 1)) {
                if (view.marks && view.hasSelection) { view.doc.addMarkup(view.tool, view.sel, view.ink); view.clearSelection(); }
            } else if (did === "move" && view.moving) {
                const v = view.moving;
                view.moving = null;
                view.doc.moveAnnotation(v.note.page, v.note.index, v.dx, v.dy);
            } else if (did === "note") {
                view.noteRequested(p.page, p.x, p.y, g.x, g.y);
            } else if (did === "draw") {
                const l = view.live.points, a = l[0], b = l[l.length - 1], frame = view.live.frame;
                view.live = null;
                if (!frame) {
                    if (view.tool === "ink" || l.length > 1) view.doc.addShape(p.page, view.tool, l, view.ink, view.inkWidth);
                    return;
                }
                const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y), w = Math.abs(a.x - b.x), h = Math.abs(a.y - b.y), small = w < 8 || h < 8;
                if (view.tool === "area") { if (!small) view.areaCopied(view.doc.copyArea(p.page, x, y, w, h)); }
                else if (view.tool === "text") view.textRequested(p.page, x, y, small ? Math.min(220, view.doc.pageWidth(p.page) - x - 10) : w, small ? 0 : h, g.x, g.y);
                else view.signatureRequested(p.page, small ? x - 80 : x, small ? y - 25 : y, small ? 160 : w, small ? 50 : h);
            } else if ((did === "text" || did === "move") && view.tool === "select" && p) {
                const f = view.fieldAt(p);
                if (f) { view.use(f, g.x, g.y); return; }
                const a = view.doc.annotationAt(p.page, p.x, p.y, 3 / view.ppt), link = view.doc.linkAt(p.page, p.x, p.y);
                if (a.type === "note") view.noteOpened(a, g.x, g.y);
                else if (link.uri) view.linkOpened(link.uri);
                else if (link.page !== undefined) view.go(link.page, link.to);
                else if (a.type) view.noteOpened(a, g.x, g.y);
            }
        }
        // what a click would do here
        function look(x, y) {
            if (view.tool !== "select") return;
            const p = view.pageAt(x, y, false);
            if (!p) { hint = Qt.ArrowCursor; return; }
            const f = view.fieldAt(p);
            hint = f ? (f.type === "text" ? Qt.IBeamCursor : Qt.PointingHandCursor)
                 : view.doc.linkAt(p.page, p.x, p.y).w !== undefined || view.doc.annotationAt(p.page, p.x, p.y, 3 / view.ppt).type ? Qt.PointingHandCursor : Qt.IBeamCursor;
        }
    }

    // ── scrolling: the shared wheel / touchpad handling; Ctrl+wheel zooms about the pointer
    function scrollBy(dx, dy) { wheel.scrollBy(dx, dy) }
    function clampY(y) { return wheel.clampY(y) }
    function clampX(x) { return wheel.clampX(x) }
    SmoothScroll {
        id: wheel
        flickable: view
        onCtrlWheel: (e, at) => {
            const steps = (e.angleDelta.y || e.pixelDelta.y * 4) / 120;
            view.zoomAt(view.zoom * Math.pow(1.1, steps), at.x, at.y);
        }
    }

    // ── zoom about a point of the view (vx, vy), keeping what is under it in place
    function zoomBy(f) { zoomAt(zoom * f, width / 2, height / 3); }
    function zoomAt(z, vx, vy) {
        z = Math.max(0.25, Math.min(6, z));
        if (Math.abs(z - zoom) < 0.0005 || !doc || !doc.pageCount) { zoom = z; return; }
        wheel.stop();
        // what lies under the point: a row, and how far into it (in PDF points)
        let item = itemAt(contentX + vx, contentY + vy);
        if (!item) item = itemAt(contentX + vx, contentY + vy + gap) || itemAt(contentX + vx, contentY + vy - gap);
        const xFrac = (contentX + vx) / contentWidth;
        const row = item ? item.index : -1;
        const off = item ? (contentY + vy - item.y) / ppt : 0;
        zoom = z;
        forceLayout();
        contentX = clampX(xFrac * contentWidth - vx);
        if (row < 0) return;
        positionViewAtIndex(row, ListView.Beginning);
        const again = itemAtIndex(row);
        if (again) contentY = clampY(again.y + off * ppt - vy);
    }

    // touchpad pinch (and two-finger touch)
    PinchHandler {
        id: pinch
        target: null
        property real base: 1
        onActiveChanged: if (active) base = view.zoom
        onActiveScaleChanged: {
            if (!active) return;
            const c = view.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y);
            view.zoomAt(base * activeScale, c.x, c.y);
        }
    }
}
