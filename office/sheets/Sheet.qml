import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice
import ShadeSheets

// The sheet: its cells painted (Cells, C++), and over them what is chosen, what a formula refers to,
// the charts, the pictures, the cell being typed into. It scrolls as far as it is used, and further
// as one goes on.
Item {
    id: s
    required property var app
    readonly property alias typing: typing
    readonly property var sel: app.sel
    property var functions: []
    Component.onCompleted: office.ask("functions", {}, (v) => { if (v) functions = v })

    property real chosen: Store.number("sheets/zoom", 1)
    readonly property real zoom: Theme.px(100) / 100 * 1.12 * chosen
    function zoomBy(by, at) {
        const p = at || Qt.point(view.width / 2, view.height / 2), was = zoom, to = Math.max(0.4, Math.min(4, chosen * by));
        if (Math.abs(to - chosen) < 0.0005) return;
        scroll.stop();
        const sx = (view.contentX + p.x - cells.headW) / was, sy = (view.contentY + p.y - cells.headH) / was;
        chosen = to;
        Store.setValue("sheets/zoom", to);
        reach(sx * zoom, sy * zoom);
        view.contentX = Math.max(0, sx * zoom + cells.headW - p.x);
        view.contentY = Math.max(0, sy * zoom + cells.headH - p.y);
    }
    function leaveTool() {
        if (app.editing) { app.cancel(); return true }
        if (held) { held = null; typing.forceActiveFocus(); return true }
        return app.dropChart();
    }

    // ── how far one can scroll: a screen past what is used, or past where one is
    property real farX: 0
    property real farY: 0
    function reach(x, y) { farX = Math.max(farX, x); farY = Math.max(farY, y) }
    readonly property int current: ((office.state.sheets || []).find(t => t.current) || { index: 0 }).index
    readonly property string file: app.path
    onFileChanged: if (!app.doc.canUndo) currentChanged()       // (saved under a name it stays where it is)
    onCurrentChanged: { farX = 0; farY = 0; view.contentX = 0; view.contentY = 0; held = null }
    function tell() { office.ask("view", { x: view.contentX / zoom, y: view.contentY / zoom, w: width / zoom, h: height / zoom }) }
    onZoomChanged: tell()
    onWidthChanged: tell()
    onHeightChanged: tell()

    // what moved keeps in view: the corner of the choice that isn't the active cell
    readonly property string where: (sel.range || "") + "|" + sel.cell
    onWhereChanged: follow.restart()
    Timer {
        id: follow
        interval: 0
        onTriggered: {
            if (mouse.pressed || view.height < Theme.px(60) || !s.sel.rects || !s.sel.rects.length) return;
            const n = s.sel.ranges.length - 1, g = s.sel.ranges[n], r = s.sel.rects[n];
            if (g[2] - g[0] > 100000 || g[3] - g[1] > 10000) return;            // whole columns, rows
            const low = s.sel.many && g[0] === s.sel.r, far = s.sel.many && g[1] === s.sel.c, a = s.sel.many ? r : s.sel.rect;
            const x0 = s.sel.many ? (far ? r[0] + r[2] - 20 : r[0]) : a[0], x1 = s.sel.many ? (far ? r[0] + r[2] : r[0] + 20) : a[0] + a[2];
            const y0 = s.sel.many ? (low ? r[1] + r[3] - 20 : r[1]) : a[1], y1 = s.sel.many ? (low ? r[1] + r[3] : r[1] + 20) : a[1] + a[3];
            const z = s.zoom, w = view.width - cells.headW, h = view.height - cells.headH, pad = Theme.px(14);
            s.reach(x1 * z, y1 * z);
            let dx = 0, dy = 0;
            if (x0 >= cells.frozenX) { if ((x0 - cells.frozenX) * z < view.contentX) dx = (x0 - cells.frozenX) * z - view.contentX; else if (x1 * z > view.contentX + w - pad) dx = Math.min(x1 * z - w + pad, (x0 - cells.frozenX) * z) - view.contentX }
            if (y0 >= cells.frozenY) { if ((y0 - cells.frozenY) * z < view.contentY) dy = (y0 - cells.frozenY) * z - view.contentY; else if (y1 * z > view.contentY + h - pad) dy = y1 * z - h + pad - view.contentY }
            if (Math.abs(dx) > 0.5 || Math.abs(dy) > 0.5) scroll.scrollBy(dx, dy);
        }
    }

    Cells {
        id: cells
        anchors.fill: parent
        office: s.engine
        scrollX: view.contentX / s.zoom
        scrollY: view.contentY / s.zoom
        zoom: s.zoom
        chosen: s.sel.ranges || []
        family: Theme.font
        ink: Theme.textPrimary
        faint: Theme.textFaint
        line: Theme.soft(Theme.line, 0.55)
        accent: Theme.primary
        head: Theme.solidRaised
    }
    readonly property var engine: office
    function shade(c) { return cells.shade(c) }
    function readable(c, ground, ink) { return cells.readable(c, ground, ink) }
    readonly property var shown: { cells.revision; const w = cells.view(); return w }

    Pinch { view: view; onZoomed: (by, at) => s.zoomBy(by, at) }
    Flickable {
        id: view
        anchors.fill: parent
        contentWidth: Math.max(cells.sheetW * s.zoom, s.farX) + cells.headW + width * 0.6
        contentHeight: Math.max(cells.sheetH * s.zoom, s.farY) + cells.headH + height * 0.6
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        onContentXChanged: { s.reach(contentX + width * 0.6, 0); s.tell() }
        onContentYChanged: { s.reach(0, contentY + height * 0.6); s.tell() }
        SmoothScroll { id: scroll; flickable: view; onCtrlWheel: (e, at) => s.zoomBy(zoomOf(e), at) }
        C.ScrollBar.vertical: Scroll { topPadding: cells.headH }
        C.ScrollBar.horizontal: Scroll { leftPadding: cells.headW }
    }

    // a rectangle of the sheet on screen, never larger than the screen by much
    function placeX(x) { cells.revision; view.contentX; return Math.max(-60, Math.min(width + 60, cells.edgeX(x))) }
    function placeY(y) { cells.revision; view.contentY; return Math.max(-60, Math.min(height + 60, cells.edgeY(y))) }
    function scrolledX(x) { return cells.headW + x * zoom - view.contentX }
    function scrolledY(y) { return cells.headH + y * zoom - view.contentY }
    // the cell a place in the sheet is in, and how far into it
    function anchorOf(x, y) { const a = cells.at(Math.max(cells.headW, scrolledX(x)), Math.max(cells.headH, scrolledY(y))), r = cells.cell(a.r, a.c); return { at: app.cellName(a.r, a.c), dx: Math.max(0, x - r.x), dy: Math.max(0, y - r.y) } }
    component Mark: Rectangle {
        property var r: null
        visible: r !== null && r !== undefined && width > 0 && height > 0
        x: r ? Math.round(s.placeX(r[0])) - 1 : 0
        y: r ? Math.round(s.placeY(r[1])) - 1 : 0
        width: r ? Math.round(s.placeX(r[0] + r[2])) - x : 0
        height: r ? Math.round(s.placeY(r[1] + r[3])) - y : 0
        color: "transparent"
    }

    // ── the mouse
    property var held: null                 // the picture that is chosen: its id
    property var sizing: null               // { col|row, from, size }
    property var filling: null              // where the corner is drawn to: [r0, c0, r1, c1]
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property var over: ({})
        property bool far: false
        property string anchor: ""
        property string last: ""
        cursorShape: over.border !== undefined ? (over.what === "col" ? Qt.SplitHCursor : Qt.SplitVCursor) : over.filter || over.check ? Qt.PointingHandCursor : over.what === "cell" ? Qt.CrossCursor : Qt.ArrowCursor
        onPressed: (m) => {
            const a = cells.at(m.x, m.y);
            if (a.what === undefined) return;
            far = false;
            // while a formula is written the mouse names cells
            if (s.app.pointing && a.what === "cell") { anchor = s.app.cellName(a.r, a.c); last = anchor; s.app.point(anchor); return }
            const go = () => press(m.x, m.y, a, m.button, m.modifiers);
            if (s.app.editing) s.app.commit("", false, false, go); else go();
        }
        function press(x, y, a, button, mods) {
            typing.forceActiveFocus();
            s.held = null;
            s.app.dropChart();
            if (button === Qt.RightButton) {
                const inside = (s.sel.ranges || []).some(g => a.r >= g[0] && a.r <= g[2] && a.c >= g[1] && a.c <= g[3]);
                if (!inside) office.ask("pick", a);
                s.offer(x, y, a);
                return;
            }
            if (a.border !== undefined) { const c = a.what === "col", r = c ? cells.cell(cells.at(x, cells.headH + 2).r, a.border) : cells.cell(a.border, cells.at(cells.headW + 2, y).c); s.sizing = { col: c, i: a.border, from: c ? x : y, start: c ? r.x : r.y, size: c ? r.width : r.height, was: c ? r.width : r.height }; return }
            office.ask("pick", Object.assign({ extend: (mods & Qt.ShiftModifier) !== 0, add: (mods & Qt.ControlModifier) !== 0 }, a));
            if (a.filter) { if (s.sel.cell === s.app.cellName(a.r, a.c)) s.askFilter(a); else s.filterSoon = a }
            else if (a.check) s.app.run("cell.set", { cell: s.app.cellName(a.r, a.c), input: a.checked ? "FALSE" : "TRUE" });
            else if (a.link && (mods & Qt.ControlModifier)) s.openLink = s.app.cellName(a.r, a.c);
        }
        onPositionChanged: (m) => {
            const a = cells.at(m.x, m.y);
            over = a;
            if (!(m.buttons & Qt.LeftButton)) return;
            if (s.sizing) { const z = Object.assign({}, s.sizing); z.size = Math.max(4, z.was + ((z.col ? m.x : m.y) - z.from) / s.zoom); s.sizing = z; return }
            if (a.what === undefined) return;
            const at = s.app.cellName(a.r, a.c);
            if (s.app.pointed >= 0) { if (at !== last) { last = at; s.app.point(at === anchor ? anchor : s.span(anchor, at)) } return }
            if (!far && at === s.sel.cell) return;
            far = true;
            const w = s.sel.ranges.length ? s.sel.ranges[s.sel.ranges.length - 1] : [0, 0, 0, 0];
            office.ask("drag", { what: a.what === "all" ? "cell" : w[2] - w[0] > 1e6 ? "col" : w[3] - w[1] > 16000 ? "row" : "cell", r: a.r, c: a.c, extend: true, add: s.sel.ranges.length > 1 });
        }
        onReleased: {
            const z = s.sizing;
            s.sizing = null;
            if (z && Math.abs(z.size - z.was) > 0.5) s.app.run(z.col ? "home.columnWidth" : "home.rowHeight", z.col ? { cols: s.many(z.i, true), width: Math.round(z.size) } : { rows: s.many(z.i, false), height: Math.round(z.size) });
        }
        onDoubleClicked: (m) => {
            const a = cells.at(m.x, m.y);
            if (a.border !== undefined) { s.sizing = null; s.app.run(a.what === "col" ? "home.autofitColumnWidth" : "home.autofitRowHeight", a.what === "col" ? { cols: s.many(a.border, true) } : { rows: s.many(a.border, false) }) }
            else if (a.what === "cell" && !s.app.editing) s.app.begin(null, "cell");
        }
        onExited: over = ({})
        // past the edge the sheet goes on
        Timer {
            interval: 40; repeat: true
            running: mouse.pressed && !s.sizing && (mouse.mouseX < cells.headW || mouse.mouseX > s.width || mouse.mouseY < cells.headH || mouse.mouseY > s.height) && (mouse.far || s.app.pointed >= 0)
            onTriggered: {
                const past = (v, lo, hi) => v < lo ? v - lo : v > hi ? v - hi : 0;
                view.contentX = Math.max(0, view.contentX + past(mouse.mouseX, cells.headW, s.width) * 0.4);
                view.contentY = Math.max(0, view.contentY + past(mouse.mouseY, cells.headH, s.height) * 0.4);
            }
        }
    }
    // (what the link is comes with the cell that is chosen now)
    property string openLink: ""
    property var filterSoon: null           // (its table, too)
    onSelChanged: {
        const f = filterSoon;
        if (f && sel.cell === app.cellName(f.r, f.c)) { filterSoon = null; askFilter(f) }
        if (openLink.length && sel.cell === openLink) { openLink = ""; const l = String(sel.link || ""); if (/^(https?|mailto|ftp):/i.test(l)) Os.openUrl(l); else if (l.length) app.goTo(l.replace(/^#/, "")) }
    }
    function span(a, b) {
        const p = (t) => { const m = t.match(/^([A-Z]+)(\d+)$/); let c = 0; for (const l of m[1]) c = c * 26 + l.charCodeAt(0) - 64; return [Number(m[2]) - 1, c - 1] }, x = p(a), y = p(b);
        return app.cellName(Math.min(x[0], y[0]), Math.min(x[1], y[1])) + ":" + app.cellName(Math.max(x[0], y[0]), Math.max(x[1], y[1]));
    }
    // the columns (or rows) sized together: all that are chosen whole, when this one is
    function many(i, col) {
        const name = (n) => col ? app.cellName(0, n).replace(/\d+$/, "") : String(n + 1);
        const whole = (sel.ranges || []).filter(g => col ? g[2] - g[0] > 1e6 : g[3] - g[1] > 16000);
        if (whole.some(g => i >= g[col ? 1 : 0] && i <= g[col ? 3 : 2])) return whole.map(g => name(g[col ? 1 : 0]) + ":" + name(g[col ? 3 : 2])).join(",");
        return name(i) + ":" + name(i);
    }

    // ── over the cells, never over the letters and numbers
    Item {
        id: body
        x: cells.headW; y: cells.headH
        width: s.width - x; height: s.height - y
        clip: true
        Item {
            x: -body.x; y: -body.y
            width: s.width; height: s.height
            Repeater {
                model: (office.state.editing || {}).refs || []
                delegate: Mark { required property var modelData; r: modelData.rect; readonly property color ink: s.app.refInks[modelData.color % s.app.refInks.length]; color: Theme.soft(ink, 0.14); border.width: 1; border.color: ink }
            }
            Repeater {
                model: s.sel.many ? s.sel.rects : []
                delegate: Mark { required property var modelData; r: modelData; color: Theme.soft(Theme.primary, 0.12); border.width: 1; border.color: Theme.soft(Theme.primary, 0.7) }
            }
            Mark { id: active; r: s.sel.rect || null; border.width: Theme.selOutline; border.color: Theme.primary; opacity: typing.activeFocus || s.app.editing ? 1 : 0.55 }
            Mark { r: s.fillRect; border.width: 1; border.color: Theme.primary; color: Theme.soft(Theme.primary, 0.06) }

            // a cell that takes one of a list: what it can be (Alt+Down)
            Rectangle {
                id: chooser
                readonly property var r: s.sel.rect || [0, 0, 0, 0]
                visible: !!s.sel.allows && s.sel.allows.kind === "List" && !s.app.editing && s.held === null
                width: Theme.px(18); height: Math.max(Theme.px(16), Math.min(Theme.px(22), r[3] * s.zoom))
                x: Math.round(s.placeX(r[0] + r[2])) + Theme.px(2)
                y: Math.round(s.placeY(r[1] + r[3])) - height
                radius: Theme.rControl
                color: pickOne.containsMouse ? Theme.hoverBg : Theme.solidRaised
                border.width: 1; border.color: Theme.line
                Accessible.role: Accessible.ButtonDropDown
                Accessible.name: "Choose a value for " + s.sel.cell + ""
                Accessible.onPressAction: s.choose()
                Icon { anchors.centerIn: parent; name: "caret-down"; size: Theme.px(11); color: Theme.textPrimary }
                MouseArea { id: pickOne; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.choose() }
            }

            // the corner: drawn out, it goes on with what is in the cells
            Rectangle {
                id: grip
                readonly property var r: s.sel.rects && s.sel.rects.length === 1 ? s.sel.rects[0] : null
                visible: r !== null && !s.app.editing && s.held === null
                width: Theme.px(8); height: width
                x: r ? Math.round(s.placeX(r[0] + r[2])) - width / 2 - 1 : 0
                y: r ? Math.round(s.placeY(r[1] + r[3])) - height / 2 - 1 : 0
                color: Theme.primary
                border.width: 1; border.color: Theme.solidRaised
                MouseArea {
                    anchors.fill: parent; anchors.margins: -Theme.px(3)
                    cursorShape: Qt.CrossCursor
                    onPositionChanged: (m) => {
                        const q = mapToItem(s, m.x, m.y), a = cells.at(q.x, q.y), g = s.sel.ranges[0];
                        if (a.what === undefined) return;
                        const dr = a.r > g[2] ? a.r - g[2] : a.r < g[0] ? a.r - g[0] : 0, dc = a.c > g[3] ? a.c - g[3] : a.c < g[1] ? a.c - g[1] : 0;
                        s.filling = !dr && !dc ? null : Math.abs(dr) >= Math.abs(dc) ? [Math.min(g[0], a.r), g[1], Math.max(g[2], a.r), g[3]] : [g[0], Math.min(g[1], a.c), g[2], Math.max(g[3], a.c)];
                    }
                    onReleased: { const f = s.filling; s.filling = null; if (f) s.app.run("edit.autoFill", { target: s.app.cellName(f[0], f[1]) + ":" + s.app.cellName(f[2], f[3]) }) }
                    onDoubleClicked: s.fillDownBeside()
                }
            }

            Repeater {
                model: office.state.images || []
                delegate: Floating {
                    required property var modelData
                    sheet: s
                    kind: "image"
                    what: modelData
                    chosen: s.held === modelData.id
                    onTaken: { s.app.dropChart(); s.held = modelData.id; typing.forceActiveFocus() }
                    Shot { anchors.fill: parent; office: s.engine; key: parent.what ? "image:" + parent.what.id : ""; arg: ({ id: parent.what ? parent.what.id : 0 }) }
                }
            }
            Repeater {
                model: office.state.charts || []
                delegate: ChartCard { required property var modelData; sheet: s; what: modelData }
            }

            // ── the cell that is typed into
            Rectangle {
                id: editor
                visible: s.app.editing
                readonly property var r: s.sel.rect || [0, 0, 60, 20]
                x: Math.round(s.placeX(r[0])) - 1
                y: Math.round(s.placeY(r[1])) - 1
                width: Math.max(r[2] * s.zoom + 1, Math.min(s.width - x - Theme.px(8), word.implicitWidth + 5 * s.zoom * 2 + 4))
                height: Math.max(r[3] * s.zoom + 1, word.implicitHeight + Theme.px(4))
                color: Theme.solidRaised
                border.width: Theme.selOutline; border.color: Theme.primary
                CellEdit {
                    id: word
                    app: s.app
                    where: "cell"
                    x: 5 * s.zoom
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(implicitWidth, parent.width - 2 * x)
                    font.pixelSize: Math.max(6, Math.round(10 * s.zoom))
                    Accessible.name: "Cell " + s.sel.cell
                    onActiveFocusChanged: if (activeFocus && s.app.editing) s.app.from = "cell"
                }
            }
        }
    }
    readonly property var fillRect: {
        const f = filling;
        if (!f) return null;
        const a = cells.cell(f[0], f[1]), b = cells.cell(f[2], f[3]);
        return a.width > 0 && b.width > 0 ? [a.x, a.y, b.x + b.width - a.x, b.y + b.height - a.y] : null;
    }
    // as far as the column beside it goes
    function fillDownBeside() {
        const g = sel.ranges[0], beside = g[1] > 0 ? g[1] - 1 : g[3] + 1;
        office.run("sheet.read", { range: app.cellName(g[2] + 1, beside) + ":" + app.cellName(Math.min(1048575, g[2] + 20000), beside) }, (v) => {
            if (!v || !v.values) return;
            let n = 0;
            while (n < v.values.length && v.values[n][0] !== null && v.values[n][0] !== "") n++;
            if (n) app.run("edit.autoFill", { target: app.cellName(g[0], g[1]) + ":" + app.cellName(g[2] + n, g[3]) });
        });
    }
    Rectangle { visible: s.sizing !== null && s.sizing.col; x: visible ? Math.round(s.placeX(s.sizing.start) + s.sizing.size * s.zoom) - 1 : 0; width: 1; height: parent.height; color: Theme.primary }
    Rectangle { visible: s.sizing !== null && !s.sizing.col; y: visible ? Math.round(s.placeY(s.sizing.start) + s.sizing.size * s.zoom) - 1 : 0; height: 1; width: parent.width; color: Theme.primary }

    // the comment on this cell, beside it
    function choose() {
        if (!chooser.visible) return;
        const cell = sel.cell, now = sel.text;
        office.run("data.validationList", { cell: cell }, (v) => {
            const l = ((v && v.items) || []).slice(0, 24);
            if (!l.length) { app.say("The list is empty", "warn"); return }
            const q = chooser.mapToItem(s, 0, chooser.height);
            app.menu.show(s, q.x, q.y + Theme.px(2), l.map(t => ({ text: t, raw: true, icon: t === now ? "check" : "", run: () => office.ask("commit", { cell: cell, input: t }, (v, e) => { if (e.length) app.say(app.plain(e), "warn") }) })));
        });
    }
    readonly property var note: sel.comment && !app.editing ? (office.state.comments || []).find(c => c.at === sel.cell) || null : null
    Loader {
        active: s.note !== null
        x: Math.min(s.width - width - Theme.s2, active0.x1 + Theme.s2)
        y: Math.max(cells.headH, Math.min(s.height - height - Theme.s2, active0.y0))
        readonly property var active0: ({ x1: s.placeX((s.sel.rect || [0, 0, 0, 0])[0] + (s.sel.rect || [0, 0, 0, 0])[2]), y0: s.placeY((s.sel.rect || [0, 0])[1]) })
        sourceComponent: Rectangle {
            width: Theme.px(220); height: say.height + Theme.px(18)
            radius: Theme.rControl; color: Theme.solidRaised; border.width: 1; border.color: Theme.line
            Column {
                id: say
                x: Theme.px(10); y: Theme.px(9); width: parent.width - 2 * x; spacing: Theme.px(3)
                Txt { text: s.note ? s.note.author || "Someone" : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy }
                Txt { width: parent.width; wrapMode: Text.Wrap; text: s.note ? s.note.text : ""; textFormat: Text.PlainText; color: Theme.textBody; font.pixelSize: Theme.fsSmall; maximumLineCount: 8; elide: Text.ElideRight }
                Txt { visible: !!s.note && (s.note.replies || []).length > 0; text: s.note ? (s.note.replies.length === 1 ? "1 reply" : s.note.replies.length + " replies") : ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            }
        }
    }

    // ── what a function's name goes on as, and what the one the caret is in wants
    readonly property var writer: app.from === "cell" ? word : null
    Rectangle {
        id: hints
        readonly property var e: s.writer
        visible: s.app.editing && e !== null && (e.offers.length > 0 || e.inside !== null)
        x: Math.max(cells.headW, Math.min(s.width - width - Theme.s2, editor.x))
        y: editor.y + editor.height + Theme.px(4) + height > s.height ? editor.y - height - Theme.px(4) : editor.y + editor.height + Theme.px(4)
        width: Theme.px(300)
        height: hintCol.height + Theme.px(10)
        radius: Theme.rControl
        color: Theme.solidRaised
        border.width: 1; border.color: Theme.line
        Column {
            id: hintCol
            x: Theme.px(5); y: Theme.px(5); width: parent.width - 2 * x
            Repeater {
                model: hints.e ? hints.e.offers : []
                delegate: ListRow { required property var modelData; required property int index; on: index === hints.e.offer; text: modelData.name; sub: index === hints.e.offer ? "Tab" : ""; note: index === hints.e.offer ? modelData.description || "" : ""; onClicked: { hints.e.take(modelData); hints.e.forceActiveFocus() } }
            }
            Txt { visible: !!hints.e && !hints.e.offers.length && hints.e.inside !== null; x: Theme.px(6); width: parent.width - 2 * x; topPadding: Theme.px(4); bottomPadding: Theme.px(4); wrapMode: Text.Wrap; text: hints.e && hints.e.inside ? hints.e.inside.signature || hints.e.inside.name : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall }
            Txt { visible: !!hints.e && !hints.e.offers.length && hints.e.inside !== null && !!hints.e.inside.description; x: Theme.px(6); width: parent.width - 2 * x; bottomPadding: Theme.px(4); wrapMode: Text.Wrap; text: hints.e && hints.e.inside ? hints.e.inside.description || "" : ""; textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
        }
    }

    // ── what a column is filtered by
    function askFilter(a) {
        const t = sel.table, range = t ? t.range : sel.filter;
        if (!range) return;
        const m = range.match(/^[A-Z]+(\d+):[A-Z]+(\d+)$/), col = app.cellName(0, a.c).replace(/\d+$/, "");
        if (!m) return;
        const last = Number(m[2]) - (t && t.totals ? 1 : 0);
        office.run("sheet.read", { range: col + (Number(m[1]) + 1) + ":" + col + last, formatted: true }, (v) => {
            const seen = [], had = new Set();
            for (const r of (v && v.values) || []) { const x = r[0] === null ? "" : String(r[0]); if (!had.has(x)) { had.add(x); seen.push(x) } }
            pickFilter.col = col; pickFilter.values = seen.sort((p, q) => p.length && q.length && !isNaN(p) && !isNaN(q) ? Number(p) - Number(q) : p.localeCompare(q)); pickFilter.off = ({}); pickFilter.find = "";
            const r = cells.cell(a.r, a.c);
            const at = s.mapToItem(null, placeX(r.x), placeY(r.y + r.height) + Theme.px(4));
            pickFilter.x = at.x; pickFilter.y = at.y; pickFilter.open();
        });
    }
    Popup {
        id: pickFilter
        parent: s.app.contentItem
        property string col
        property var values: []
        property var off: ({})
        property string find
        readonly property var shown: values.filter(v => !find.length || v.toLowerCase().indexOf(find.toLowerCase()) >= 0)
        width: Theme.px(248)
        onClosed: s.app.back()
        contentItem: Column {
            spacing: Theme.px(6)
            Choices {
                columns: 2
                model: [{ text: "A to Z", icon: "", id: "data.sortAscending" }, { text: "Z to A", id: "data.sortDescending" }]
                onPicked: (i, m) => { pickFilter.close(); s.app.run(m.id, { column: pickFilter.col }) }
            }
            Field { width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Search values"; onTextChanged: pickFilter.find = text; onEscaped: pickFilter.close() }
            ListView {
                id: vals
                width: parent.width
                height: Math.min(count, 8) * Theme.px(26)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: pickFilter.shown
                SmoothScroll { flickable: vals }
                C.ScrollBar.vertical: Scroll {}
                delegate: ListRow {
                    required property var modelData
                    icon: pickFilter.off[modelData] ? "square" : "check-square"
                    on: false
                    strong: !pickFilter.off[modelData]
                    ink: pickFilter.off[modelData] ? Theme.textFaint : Theme.textPrimary
                    text: modelData.length ? modelData : "(empty)"
                    Accessible.role: Accessible.CheckBox
                    onClicked: { const o = Object.assign({}, pickFilter.off); o[modelData] = !o[modelData]; pickFilter.off = o }
                }
            }
            Item {
                width: parent.width; height: Theme.px(28)
                Button { compact: true; text: "none"; onClicked: { const o = {}; for (const v of pickFilter.values) o[v] = true; pickFilter.off = o } }
                Row {
                    anchors.right: parent.right; spacing: Theme.px(6)
                    Button { compact: true; text: "clear filter"; onClicked: { pickFilter.close(); s.app.run("data.filterBy", { column: pickFilter.col, clear: true }) } }
                    Button { compact: true; kind: "primary"; text: "filter"; onClicked: { const on = pickFilter.values.filter(v => !pickFilter.off[v]); pickFilter.close(); s.app.run("data.filterBy", on.length === pickFilter.values.length ? { column: pickFilter.col, clear: true } : { column: pickFilter.col, values: on.filter(v => v.length), blanks: on.indexOf("") >= 0 }) } }
                }
            }
        }
    }

    function offer(x, y, a) {
        const col = a.what === "col", row = a.what === "row", run = (id, p) => () => app.run(id, p || {});
        app.menu.show(s, x, y, [
            { text: "cut", icon: "scissors", key: "Ctrl+X", run: () => app.copy(true) },
            { text: "copy", icon: "copy", key: "Ctrl+C", run: () => app.copy(false) },
            { text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => app.paste() },
            { text: "paste values only", key: "Ctrl+Shift+V", run: () => app.paste(true) },
            { text: "clear contents", icon: "eraser", key: "Delete", run: run("edit.clearContents") },
            null,
            ...(col ? [] : [{ text: "insert row above", icon: "rows-plus-top", run: run("home.insertRows") }, { text: "delete rows", icon: "trash", run: run("home.deleteRows") }]),
            ...(row ? [] : [{ text: "insert column left", icon: "columns-plus-left", run: run("home.insertColumns") }, { text: "delete columns", icon: "trash", run: run("home.deleteColumns") }]),
            ...(col ? [{ text: "hide", icon: "eye-slash", run: run("home.hideColumns") }, { text: "unhide", icon: "eye", run: run("home.unhideColumns") }] : row ? [{ text: "hide", icon: "eye-slash", run: run("home.hideRows") }, { text: "unhide", icon: "eye", run: run("home.unhideRows") }] : []),
            null,
            { text: "A to Z", icon: "sort-ascending", run: run("data.sortAscending") },
            { text: "Z to A", icon: "sort-descending", run: run("data.sortDescending") },
            { text: "comment", icon: "chat-circle", key: "Ctrl+Alt+M", run: () => app.showTool("comment") }
        ]);
    }

    Typing {
        id: typing
        focus: true
        anchors.fill: parent
        z: -1
        caret: Qt.rect(active.x, active.y, 1, active.height)
        onTyped: (t) => { if (s.held === null) s.app.begin(t, "cell") }
        onPressed: (k, ctrl, shift, alt) => {
            if ((k === "Delete" || k === "Backspace") && s.held !== null) { s.app.run("object.delete", { kind: "image", id: s.held }); s.held = null }
            else if ((k === "Delete" || k === "Backspace") && s.app.chart) { s.app.run("object.delete", { kind: "chart", id: s.app.chartId }); s.app.dropChart() }
            else office.ask("key", { key: k, ctrl: ctrl, shift: shift, alt: alt }, (v, e) => { if (e.length) s.app.say(s.app.plain(e.replace(/^confirm:/, "")), "warn") });
        }
        Accessible.role: Accessible.Table
        Accessible.name: "Sheet, " + s.sel.cell + (s.sel.text ? ", " + s.sel.text : ", empty")
    }
}
