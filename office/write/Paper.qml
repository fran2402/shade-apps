import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The document's pages under each other, and over them what isn't printed: the caret, what is
// chosen, the paragraph the caret is in, the handles of a picture, the comments beside it all.
Item {
    id: p
    required property var app
    readonly property alias typing: typing
    readonly property var pages: office.state.pages || []
    readonly property int count: pages.length
    readonly property var caret: office.state.caret || null
    readonly property var sel: office.state.sel || ({ rects: [], object: null, empty: true })
    readonly property bool dark: (office.state.doc || {}).paper === "dark"
    readonly property color ink: dark ? "#f0efe9" : "#1f1f1b"
    // on the paper the accent has to be read against it
    readonly property color mark: dark ? Theme.primary : Qt.hsla(Math.max(0, Theme.primary.hslHue), Math.min(0.6, Theme.primary.hslSaturation), 0.34, 1)

    // ── how large: `chosen` screen pixels per point, or 0 for what fits
    property real chosen: 0
    readonly property real widest: { let w = 0; for (const s of pages) w = Math.max(w, s[0]); return w || 612 }
    readonly property bool withComments: threads.length > 0 || writing
    readonly property real commentsW: withComments && width > Theme.px(640) ? Theme.px(210) : 0
    // (no larger than text is comfortable to read at: a wide window leaves room at both sides)
    readonly property real fit: Math.max(0.3, Math.min(Theme.px(100) / 100 * 1.18, (width - commentsW - Theme.px(48)) / widest))
    readonly property real zoom: chosen > 0 ? chosen : fit
    // drawn again a moment after the last step, stretched until then
    property real drawn: 0
    onZoomChanged: again.restart()
    Timer { id: again; interval: 90; onTriggered: p.drawn = p.zoom * Screen.devicePixelRatio }
    Component.onCompleted: drawn = zoom * Screen.devicePixelRatio
    // about a point of the window, which stays on the same spot of the paper
    function zoomBy(by, at) {
        const q = at || Qt.point(view.width / 2, view.height / 2), was = zoom, to = Math.max(0.25, Math.min(6, was * by));
        if (Math.abs(to - was) < 0.0005) return;
        const w = p.at(view.contentX + q.x, view.contentY + q.y);
        scroll.stop();
        chosen = to;
        view.contentX = scroll.clampX(leftOf(w.page) + w.x * to - q.x);
        view.contentY = scroll.clampY(tops[w.page] + w.y * to - q.y);
    }
    function wholePage() { const s = pages[place()] || [612, 792]; chosen = Math.min((view.width - Theme.px(48)) / s[0], (view.height - Theme.px(36)) / s[1]); follow.restart() }
    function place() { return caret ? caret.page : 0 }

    readonly property real gap: Theme.px(18)
    readonly property var tops: { const t = []; let y = Theme.px(8); for (const s of pages) { t.push(Math.round(y)); y += s[1] * zoom + gap } t.push(y); return t }
    readonly property real areaW: Math.max(view.width, widest * zoom + commentsW + Theme.px(48))
    // in the middle; no further to the left than the comments beside it need
    readonly property real mid: Math.max(widest * zoom / 2 + Theme.px(16), Math.min(areaW / 2, areaW - commentsW - Theme.px(16) - widest * zoom / 2))
    function leftOf(i) { return Math.round(mid - (pages[i] ? pages[i][0] : widest) * zoom / 2) }

    // ── the caret stays in view when it moves
    Timer {
        id: follow
        interval: 0
        onTriggered: {
            if (view.height < Theme.px(120) || !p.caret || drag.pressed || p.caret.page === undefined || !p.pages[p.caret.page]) return;
            const y = p.tops[p.caret.page] + p.caret.y * p.zoom, h = p.caret.h * p.zoom, m = Theme.px(56);
            const max = Math.max(0, view.contentHeight - view.height);
            if (y < view.contentY + Theme.px(12)) scroll.scrollBy(0, (y + h < view.height * 0.7 ? 0 : y - m) - view.contentY);
            else if (y + h > view.contentY + view.height - Theme.px(12)) scroll.scrollBy(0, Math.min(max, y + h + m - view.height) - view.contentY);
        }
    }
    onCaretChanged: { blink.restart(); caretMark.lit = true; follow.restart() }

    function at(mx, my) {       // the page under a point of the area, and where on it
        let i = 0;
        while (i < count - 1 && my >= tops[i + 1] - gap / 2) i++;
        return { page: i, x: (mx - leftOf(i)) / zoom, y: (my - tops[i]) / zoom };
    }
    function leaveTool() {
        if (writing) { writing = false; typing.forceActiveFocus(); return true }
        if (app.doc.painter) { app.run("edit.formatPainter", {}); return true }
        if (!typing.activeFocus) return false;
        if (app.inEquation || app.doc.header || !sel.empty) { office.ask("key", { key: "Escape" }); return true }
        return false;
    }

    Pinch { view: view; onZoomed: (by, at) => p.zoomBy(by, at) }
    Flickable {
        id: view
        anchors.fill: parent
        anchors.topMargin: ruler.height
        contentWidth: p.areaW
        contentHeight: p.tops[p.tops.length - 1] || 0
        boundsBehavior: Flickable.StopAtBounds
        interactive: false              // the mouse chooses text; the wheel and the fingers scroll
        clip: true
        SmoothScroll { id: scroll; flickable: view; onCtrlWheel: (e, at) => p.zoomBy(zoomOf(e), at) }
        C.ScrollBar.vertical: Scroll {}
        C.ScrollBar.horizontal: Scroll {}

        MouseArea {
            id: drag
            width: p.areaW
            height: Math.max(view.height, view.contentHeight)
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            property int clicks: 0
            property real last: 0
            property point from
            property bool far: false
            readonly property var here: p.at(mouseX, mouseY)
            cursorShape: {
                const s = p.pages[here.page];
                return s && here.x >= 0 && here.x <= s[0] ? Qt.IBeamCursor : Qt.ArrowCursor;
            }
            onPressed: (m) => {
                typing.forceActiveFocus();
                if (m.button === Qt.RightButton) { p.offer(m.x, m.y); return }
                if (m.button === Qt.MiddleButton) { m.accepted = true; return }
                const now = Date.now();
                clicks = now - last < 400 && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 8 ? clicks % 3 + 1 : 1;
                last = now; from = Qt.point(m.x, m.y); far = false;
                const w = p.at(m.x, m.y);
                if (m.modifiers & Qt.ControlModifier)
                    office.ask("link", w, (url, e) => { if (url) Os.openUrl(url) });
                office.ask("press", Object.assign(w, { count: clicks, shift: (m.modifiers & Qt.ShiftModifier) !== 0 }));
            }
            onPositionChanged: (m) => {
                if (!(m.buttons & Qt.LeftButton)) return;
                if (!far && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 4) return;
                far = true;
                office.ask("drag", p.at(m.x, m.y));
            }
            onReleased: { if (far && app.doc.painter) app.run("edit.pasteFormat", {}); edge.stop() }
            onDoubleClicked: {}
            // dragged past the edge: the pages go on
            Timer {
                id: edge
                interval: 30; repeat: true
                running: drag.pressed && drag.far && (drag.mouseY < view.contentY || drag.mouseY > view.contentY + view.height)
                onTriggered: {
                    const d = drag.mouseY < view.contentY ? drag.mouseY - view.contentY : drag.mouseY - view.contentY - view.height;
                    view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + d * 0.3));
                }
            }
        }

        Repeater {
            model: p.count
            delegate: Item {
                id: page
                required property int index
                readonly property var size: p.pages[index] || [612, 792, 1]
                x: p.leftOf(index)
                y: p.tops[index] || 0
                width: Math.round(size[0] * p.zoom)
                height: Math.round(size[1] * p.zoom)
                readonly property bool near: y < view.contentY + view.height * 1.6 && y + height > view.contentY - view.height * 0.6
                Rectangle { anchors.fill: parent; color: p.dark ? "#1d1d1b" : (office.state.doc || {}).paper === "white" ? "white" : "#f5f4ee" }
                Loader {
                    anchors.fill: parent
                    active: page.near && p.drawn > 0
                    sourceComponent: Shot { office: page.engine; key: "page:" + page.index; arg: ({ page: page.index, scale: p.drawn }) }
                }
                readonly property var engine: office
            }
        }

        // ── over the pages, in points: (page, x, y, w, h)
        component Mark: Rectangle {
            property var r: null
            property real out: 0
            visible: r !== null && r !== undefined && p.pages[r[0]] !== undefined
            x: visible ? p.leftOf(r[0]) + r[1] * p.zoom - out : 0
            y: visible ? p.tops[r[0]] + r[2] * p.zoom - out : 0
            width: visible ? r[3] * p.zoom + 2 * out : 0
            height: visible ? r[4] * p.zoom + 2 * out : 0
        }
        Mark {      // the paragraph the caret is in
            r: typing.activeFocus && office.state.words > 0 && !p.sel.object && !/^(Heading|Title)/.test(p.app.fmt.style || "") && !(p.caret && p.caret.equation) ? (office.state.para || {}).frame || null : null
            out: Theme.px(7)
            color: Theme.soft(p.mark, 0.035)
            border.width: 1
            border.color: Theme.soft(p.mark, 0.26)
            radius: Theme.px(4)
        }
        Mark { r: p.caret && p.caret.equation ? p.caret.equation : null; out: Theme.px(5); color: Theme.soft(p.mark, 0.06); border.width: 1; border.color: p.mark; radius: Theme.px(2) }
        Repeater { model: (office.state.find || {}).marks || []; delegate: Mark { required property var modelData; r: modelData; color: Theme.soft(Theme.yellow, 0.42) } }
        Repeater { model: p.sel.rects || []; delegate: Mark { required property var modelData; r: modelData; color: Theme.soft(p.mark, 0.28) } }

        Rectangle {
            id: caretMark
            property bool lit: true
            visible: p.caret !== null && p.caret.page !== undefined && p.pages[p.caret.page] !== undefined && typing.activeFocus && p.sel.empty !== false && !p.sel.object
            opacity: lit ? 1 : 0
            x: visible ? Math.round(p.leftOf(p.caret.page) + p.caret.x * p.zoom) : 0
            y: visible ? p.tops[p.caret.page] + p.caret.y * p.zoom : 0
            width: Math.max(1, Theme.px(2))
            height: visible ? p.caret.h * p.zoom : 0
            color: p.mark
            Timer { id: blink; interval: 550; repeat: true; running: caretMark.visible; onTriggered: caretMark.lit = !caretMark.lit }
            // what an input method is still making
            Rectangle { visible: typing.preedit.length > 0; x: 0; width: pre.implicitWidth + Theme.px(4); height: parent.height; color: Theme.panelSolid; Text { id: pre; anchors.centerIn: parent; text: typing.preedit; color: Theme.textPrimary; font.pixelSize: parent.height * 0.75; font.underline: true } }
        }

        // ── a picture's or shape's frame: its corners size it, inside moves one that floats
        Mark {
            id: frame
            readonly property var o: p.sel.object
            property var live: null
            r: live || (o ? o.rect : null)
            color: "transparent"
            border.width: Math.max(1, Theme.px(1))
            border.color: p.mark
            function finish() {
                if (!live) return;
                const w = live, was = o.rect;
                const params = {};
                if (Math.abs(w[3] - was[3]) > 0.3 || Math.abs(w[4] - was[4]) > 0.3) { params.width = w[3]; params.height = w[4] }
                if (o.wrap !== "inline" && (Math.abs(w[1] - was[1]) > 0.3 || Math.abs(w[2] - was[2]) > 0.3)) { params.x = w[1]; params.y = w[2]; params.page = w[0] }
                if (Object.keys(params).length) app.run("arrange.bounds", params, () => frame.live = null); else live = null;
            }
            onOChanged: live = null
            MouseArea {
                anchors.fill: parent
                enabled: frame.o !== null && frame.o.wrap !== "inline"
                cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
                property point from
                onPressed: (m) => from = mapToItem(view.contentItem, m.x, m.y)
                onPositionChanged: (m) => { const q = mapToItem(view.contentItem, m.x, m.y), r = frame.o.rect; frame.live = [r[0], r[1] + (q.x - from.x) / p.zoom, r[2] + (q.y - from.y) / p.zoom, r[3], r[4]] }
                onReleased: frame.finish()
            }
            Repeater {
                model: [[0, 0], [0.5, 0], [1, 0], [1, 0.5], [1, 1], [0.5, 1], [0, 1], [0, 0.5]]
                delegate: Rectangle {
                    required property var modelData
                    visible: frame.visible
                    width: Theme.px(8); height: width
                    x: frame.width * modelData[0] - width / 2
                    y: frame.height * modelData[1] - height / 2
                    color: p.dark ? "#1d1d1b" : "#f5f4ee"
                    border.width: 1; border.color: p.mark
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -Theme.px(4)
                        readonly property real hx: parent.modelData[0]
                        readonly property real hy: parent.modelData[1]
                        cursorShape: hx === 0.5 ? Qt.SizeVerCursor : hy === 0.5 ? Qt.SizeHorCursor : hx === hy ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                        property point from
                        onPressed: (m) => from = mapToItem(view.contentItem, m.x, m.y)
                        onPositionChanged: (m) => {
                            const q = mapToItem(view.contentItem, m.x, m.y), r = frame.o.rect;
                            const dx = (q.x - from.x) / p.zoom * (hx === 0 ? -1 : hx === 1 ? 1 : 0), dy = (q.y - from.y) / p.zoom * (hy === 0 ? -1 : hy === 1 ? 1 : 0);
                            let w = Math.max(6, r[3] + dx), h = Math.max(6, r[4] + dy);
                            // from a corner a picture keeps its shape, unless Shift is held
                            if (hx !== 0.5 && hy !== 0.5 && !(m.modifiers & Qt.ShiftModifier)) { const s = Math.max(w / r[3], h / r[4]); w = r[3] * s; h = r[4] * s }
                            const floats = frame.o.wrap !== "inline";
                            frame.live = [r[0], floats && hx === 0 ? r[1] + r[3] - w : r[1], floats && hy === 0 ? r[2] + r[4] - h : r[2], w, h];
                        }
                        onReleased: frame.finish()
                    }
                }
            }
        }

        // ── the comments, each as near its line as the ones above it leave room for
        Item {
            id: margin
            visible: p.commentsW > 0
            x: p.mid + p.widest * p.zoom / 2 + Theme.px(16)
            width: p.commentsW - Theme.px(16)
            function lay() {
                let y = 0;
                const cards = [];
                for (const c of children) if (c.lined !== undefined && c.visible) cards.push(c);
                cards.sort((a, b) => a.lined - b.lined);
                for (const c of cards) { c.y = Math.max(c.lined, y); y = c.y + c.height + Theme.px(8) }
            }
            Timer { id: laid; interval: 0; onTriggered: margin.lay() }
            Repeater {
                model: p.commentsW > 0 ? p.threads : []
                delegate: CommentCard {
                    required property var modelData
                    app: p.app
                    thread: modelData
                    width: margin.width
                    readonly property real lined: (p.tops[modelData.page || 0] || 0) + (modelData.y || 0) * p.zoom - Theme.px(6)
                    onLinedChanged: laid.restart()
                    onHeightChanged: laid.restart()
                    Component.onCompleted: laid.restart()
                    Component.onDestruction: laid.restart()
                }
            }
            CommentCard {
                visible: p.writing
                app: p.app
                fresh: true
                width: margin.width
                readonly property real lined: p.caret && p.caret.page !== undefined ? (p.tops[p.caret.page] || 0) + p.caret.y * p.zoom - Theme.px(6) : 0
                onVisibleChanged: { laid.restart(); if (visible) begin() }
                onHeightChanged: laid.restart()
                onDone: { p.writing = false; typing.forceActiveFocus() }
            }
        }
    }
    // right click: on what is chosen, or on the word there
    function offerHere() { offer(caretMark.x, caretMark.y + caretMark.height / 2) }
    function offer(mx, my) {
        const on = (sel.rects || []).some(r => { const w = at(mx, my); return r[0] === w.page && w.x >= r[1] && w.x <= r[1] + r[3] && w.y >= r[2] && w.y <= r[2] + r[4] });
        if (!on && !sel.object) office.ask("press", Object.assign(at(mx, my), { count: 1 }));
        office.run("review.suggestions", {}, (v) => {
            const wrong = v && v.kind === "spelling" ? v : null, some = on || !!sel.object, inTable = !!office.state.table;
            app.menu.show(drag, mx, my, [
                ...(wrong ? wrong.suggestions.slice(0, 5).map(w => ({ text: w, raw: true, run: () => app.run("review.applySuggestion", { text: w }) })) : []),
                ...(wrong ? [{ text: "add to dictionary", icon: "check", run: () => { app.learn(wrong.text); app.run("review.addToDictionary", { word: wrong.text }) } }, null] : []),
                { text: "cut", icon: "scissors", key: "Ctrl+X", enabled: some, run: () => app.copy(true) },
                { text: "copy", icon: "copy", key: "Ctrl+C", enabled: some, run: () => app.copy(false) },
                { text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => app.paste() },
                { text: "paste as plain text", key: "Ctrl+Shift+V", run: () => app.paste(true) },
                null,
                { text: "comment", icon: "chat-circle", key: "Ctrl+Alt+M", run: () => comment() },
                { text: "link…", icon: "link", key: "Ctrl+K", run: () => app.showTool("insert") },
                { text: "footnote", icon: "asterisk", key: "Ctrl+Alt+F", run: () => app.run("references.footnote", {}) },
                ...(inTable ? [null, { text: "row below", icon: "rows-plus-bottom", run: () => app.run("table.insertRowBelow") }, { text: "column right", icon: "columns-plus-right", run: () => app.run("table.insertColumnRight") }, { text: "delete row", icon: "trash", run: () => app.run("table.deleteRow") }, { text: "delete column", run: () => app.run("table.deleteColumn") }] : [])
            ]);
        });
    }
    readonly property var threads: {
        const all = office.state.comments || [];
        return all.filter(c => c.parent === null && !c.resolved && c.page !== null).map(c => Object.assign({}, c, { replies: all.filter(r => r.parent === c.id) }));
    }
    property bool writing: false
    function comment() {
        writing = true;
        if (commentsW <= 0) { writing = false; app.showTool("review") }
    }

    Ruler { id: ruler; app: p.app; paper: p; scrollX: view.contentX; width: parent.width }

    // written in the header or the footer: how to get out again
    Loader {
        active: p.app.doc.header === true
        anchors.horizontalCenter: parent.horizontalCenter
        y: ruler.height + Theme.s3
        sourceComponent: Frost {
            source: view
            implicitWidth: hf.implicitWidth + Theme.s3 * 2; implicitHeight: Theme.px(36); radius: Theme.rControl
            Row {
                id: hf
                anchors.centerIn: parent
                spacing: Theme.s2
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Header and footer"; font.weight: Theme.wStrong }
                Button { compact: true; text: "page number"; onClicked: p.app.run("insert.pageField") }
                Button { compact: true; kind: "primary"; text: "done"; tip: "Esc"; onClicked: { p.app.run("insert.closeHeader"); typing.forceActiveFocus() } }
            }
        }
    }
    Typing {
        id: typing
        focus: true
        anchors.fill: view
        z: -1
        caret: Qt.rect(caretMark.x - view.contentX, caretMark.y - view.contentY, caretMark.width, caretMark.height)
        onTyped: (t) => office.ask("type", { text: t })
        onPressed: (k, ctrl, shift, alt) => office.ask("key", { key: k, ctrl: ctrl, shift: shift, alt: alt })
        Accessible.role: Accessible.EditableText
        Accessible.name: "Document"
    }
}
