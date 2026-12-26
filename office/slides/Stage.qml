import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The slide as the engine draws it, and over it what is chosen: frames and their handles, the caret,
// guides, what is being drawn. The engine decides what the mouse does; here it is only told.
Item {
    id: s
    required property var app
    property real notesH: 0
    readonly property alias typing: typing
    readonly property var size: app.deck.size || [960, 540]
    readonly property var sel: app.sel
    readonly property var tool: office.state.tool || ({ kind: { kind: "select" }, guides: [], ink: [], path: [] })
    readonly property bool drawing: tool.kind && tool.kind.kind !== "select"

    property real chosen: 0
    readonly property real gap: Theme.px(28)
    readonly property real fit: Math.max(0.1, Math.min((width - 2 * gap) / size[0], (height - notesH - 2 * gap) / size[1]))
    readonly property real zoom: chosen > 0 ? chosen : fit
    property real drawn: 0
    onZoomChanged: again.restart()
    Timer { id: again; interval: 90; onTriggered: s.drawn = s.zoom * Screen.devicePixelRatio }
    Component.onCompleted: drawn = zoom * Screen.devicePixelRatio
    // about a point of the window, which stays on the same spot of the slide
    function zoomBy(by, at) {
        const p = at || Qt.point(view.width / 2, view.height / 2), was = zoom, to = Math.max(0.15, Math.min(8, was * by));
        if (Math.abs(to - was) < 0.0005) return;
        const sx = (view.contentX + p.x - paper.x) / was, sy = (view.contentY + p.y - paper.y) / was;
        scroll.stop();
        chosen = to;
        view.contentX = scroll.clampX(paper.x + sx * to - p.x);
        view.contentY = scroll.clampY(paper.y + sy * to - p.y);
    }
    function leaveTool() {
        if (drawing) { office.ask("tool", { kind: "select" }); return true }
        if (app.fmt.painter) { app.run("format.painter", { on: false }); return true }
        if (typing.activeFocus && (sel.text || sel.boxes.length || tool.points)) { office.ask("key", { key: "Escape" }); return true }
        return false;
    }
    function draw(kind, more) { office.ask("tool", Object.assign({ kind: kind }, more || {})); typing.forceActiveFocus() }

    Pinch { view: view; onZoomed: (by, at) => s.zoomBy(by, at) }
    Flickable {
        id: view
        width: parent.width
        height: parent.height - s.notesH
        contentWidth: Math.max(width, s.size[0] * s.zoom + 2 * s.gap)
        contentHeight: Math.max(height, s.size[1] * s.zoom + 2 * s.gap)
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        clip: true
        // with the whole slide in view the wheel goes through the slides
        SmoothScroll { id: scroll; flickable: view; enabled: view.contentHeight > view.height + 1 || view.contentWidth > view.width + 1; onCtrlWheel: (e, at) => s.zoomBy(zoomOf(e), at) }
        WheelHandler {
            enabled: view.contentHeight <= view.height + 1 && view.contentWidth <= view.width + 1
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedModifiers: Qt.KeyboardModifierMask
            property real sum: 0
            onWheel: (e) => {
                if (e.modifiers & Qt.ControlModifier) { s.zoomBy(scroll.zoomOf(e), Qt.point(e.x - view.contentX, e.y - view.contentY)); return }
                sum += e.angleDelta.y;
                if (Math.abs(sum) < 120) return;
                const to = s.app.slide.index + (sum > 0 ? -1 : 1);
                sum = 0;
                if (to >= 0 && to < s.app.slides.length) s.app.toSlide(to);
            }
        }
        C.ScrollBar.vertical: Scroll {}
        C.ScrollBar.horizontal: Scroll {}

        MouseArea {
            id: mouse
            width: view.contentWidth; height: view.contentHeight
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property int clicks: 0
            property real last: 0
            property point from
            function at(m, more) { return Object.assign({ x: (m.x - paper.x) / s.zoom, y: (m.y - paper.y) / s.zoom, tol: 6 / s.zoom, shift: (m.modifiers & Qt.ShiftModifier) !== 0, ctrl: (m.modifiers & Qt.ControlModifier) !== 0, alt: (m.modifiers & Qt.AltModifier) !== 0 }, more || {}) }
            readonly property var hover: s.tool.hover
            cursorShape: {
                if (s.drawing) return Qt.CrossCursor;
                const h = hover, k = h ? h.kind : "";
                if (k === "resize") { const b = s.sel.boxes.find(b => b.id === h.id), turn = Math.round(((b ? b.angle : 0) % 180) / 45); return [Qt.SizeFDiagCursor, Qt.SizeVerCursor, Qt.SizeBDiagCursor, Qt.SizeHorCursor][(h.handle + turn) % 4] }
                if (k === "rotate") return Qt.PointingHandCursor;
                if (k === "text") return Qt.IBeamCursor;
                return k.length && k !== "slide" && k !== "none" && k !== "background" ? Qt.SizeAllCursor : Qt.ArrowCursor;
            }
            onPressed: (m) => {
                typing.forceActiveFocus();
                s.app.slidesLast = false;
                if (m.button === Qt.RightButton) { office.ask("press", at(m, { right: true, count: 1 })); s.offer(m.x, m.y); return }
                const now = Date.now();
                clicks = now - last < 400 && Math.abs(m.x - from.x) + Math.abs(m.y - from.y) < 8 ? clicks % 3 + 1 : 1;
                last = now; from = Qt.point(m.x, m.y);
                office.ask("press", at(m, { count: clicks }));
            }
            onPositionChanged: (m) => office.ask(m.buttons & Qt.LeftButton ? "drag" : "hover", at(m))
            onReleased: (m) => { if (m.button === Qt.LeftButton) office.ask("release", at(m)) }
            onDoubleClicked: {}
        }

        Item {
            id: paper
            enabled: false          // the mouse is the area's under it
            x: Math.round((view.contentWidth - width) / 2)
            y: Math.round((view.contentHeight - height) / 2)
            width: Math.round(s.size[0] * s.zoom); height: Math.round(s.size[1] * s.zoom)
            Rectangle { anchors.fill: parent; color: s.app.slide.background && s.app.slide.background.charAt(0) === "#" ? s.app.slide.background : "white"; visible: !shot.ready }
            Shot { id: shot; anchors.fill: parent; office: s.engine; key: "slide"; arg: ({ what: "slide", scale: s.drawn || 1 }) }
            Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: Theme.primary }

            Repeater { model: s.tool.guides || []; delegate: Rectangle { required property var modelData; readonly property bool up: modelData[0]; x: (up ? modelData[1] : modelData[2]) * s.zoom; y: (up ? modelData[2] : modelData[1]) * s.zoom; width: up ? 1 : (modelData[3] - modelData[2]) * s.zoom; height: up ? (modelData[3] - modelData[2]) * s.zoom : 1; color: s.mark } }
            Repeater {      // the text that is chosen
                model: s.sel.marks || []
                delegate: Rectangle { required property var modelData; readonly property var a: modelData[0]; readonly property var b: modelData[1]; readonly property var d: modelData[3]
                    x: a[0] * s.zoom; y: a[1] * s.zoom; width: Math.hypot(b[0] - a[0], b[1] - a[1]) * s.zoom; height: Math.hypot(d[0] - a[0], d[1] - a[1]) * s.zoom; transformOrigin: Item.TopLeft; rotation: Math.atan2(b[1] - a[1], b[0] - a[0]) * 180 / Math.PI; color: Theme.soft(s.mark, 0.3) }
            }
            Repeater {
                model: s.sel.boxes || []
                delegate: Item {
                    id: box
                    required property var modelData
                    readonly property bool writing: s.sel.text === modelData.id
                    Rectangle { x: box.modelData.x * s.zoom; y: box.modelData.y * s.zoom; width: box.modelData.w * s.zoom; height: box.modelData.h * s.zoom; rotation: box.modelData.angle; color: "transparent"; border.width: 1; border.color: s.mark; opacity: box.writing ? 0.6 : 1 }
                    Rectangle { visible: turn.visible; readonly property var n: box.modelData.handles[1]; readonly property var t: box.modelData.turn; x: n[0] * s.zoom; y: n[1] * s.zoom; width: 1; height: Math.hypot(t[0] - n[0], t[1] - n[1]) * s.zoom; transformOrigin: Item.Top; rotation: Math.atan2(n[0] - t[0], t[1] - n[1]) * 180 / Math.PI; color: s.mark }
                    Rectangle { id: turn; visible: !box.modelData.locked && s.sel.boxes.length === 1 && !s.tool.points; width: Theme.px(9); height: width; radius: width / 2; x: box.modelData.turn[0] * s.zoom - width / 2; y: box.modelData.turn[1] * s.zoom - width / 2; color: "white"; border.width: 1; border.color: s.mark }
                    Repeater { model: box.modelData.locked || s.tool.points ? [] : box.modelData.handles; delegate: Rectangle { required property var modelData; width: Theme.px(7); height: width; x: modelData[0] * s.zoom - width / 2; y: modelData[1] * s.zoom - width / 2; rotation: box.modelData.angle; color: "white"; border.width: 1; border.color: s.mark } }
                }
            }
            Repeater { model: s.points; delegate: Rectangle { required property var modelData; width: Theme.px(8); height: width; x: modelData[0] * s.zoom - width / 2; y: modelData[1] * s.zoom - width / 2; color: s.mark; border.width: 1; border.color: "white" } }
            Repeater { model: [s.tool.marquee, s.tool.preview].filter(r => !!r); delegate: Rectangle { required property var modelData; x: Math.min(modelData[0], modelData[0] + modelData[2]) * s.zoom; y: Math.min(modelData[1], modelData[1] + modelData[3]) * s.zoom; width: Math.abs(modelData[2]) * s.zoom; height: Math.abs(modelData[3]) * s.zoom; color: Theme.soft(s.mark, 0.12); border.width: 1; border.color: s.mark } }
            Canvas {        // what the pen has drawn so far
                anchors.fill: parent
                readonly property var line: (s.tool.ink || []).length ? s.tool.ink : s.tool.path || []
                visible: line.length > 1
                onLineChanged: requestPaint()
                onPaint: { const c = getContext("2d"); c.reset(); if (line.length < 2) return; const ink = (s.tool.ink || []).length > 0; c.strokeStyle = ink ? s.pen.color : s.mark; c.lineWidth = ink ? s.pen.width * s.zoom : 1.5; c.lineCap = "round"; c.lineJoin = "round"; c.globalAlpha = ink && s.pen.mode === "highlighter" ? 0.45 : 1; c.beginPath(); c.moveTo(line[0][0] * s.zoom, line[0][1] * s.zoom); for (const p of line) c.lineTo(p[0] * s.zoom, p[1] * s.zoom); c.stroke() }
            }
            Repeater {      // comments, where they were put
                model: (office.state.comments || []).filter(c => !c.resolved)
                delegate: Rectangle { required property var modelData; x: modelData.x * s.zoom - width / 2; y: modelData.y * s.zoom - height / 2; width: Theme.px(18); height: width; radius: width / 2; color: Theme.solidRaised; border.width: 1; border.color: Theme.primary; Icon { anchors.centerIn: parent; name: "chat-circle"; size: Theme.px(11); color: Theme.primary } }
            }
            Rectangle {
                id: caretMark
                readonly property var c: s.sel.caret
                property bool lit: true
                visible: !!c && s.sel.text !== null && !s.sel.range && typing.activeFocus
                opacity: lit ? 1 : 0
                x: c ? c[0] * s.zoom - width / 2 : 0; y: c ? c[1] * s.zoom : 0
                width: Math.max(1, Theme.px(2)); height: c ? Math.hypot(c[2] - c[0], c[3] - c[1]) * s.zoom : 0
                transformOrigin: Item.Top
                rotation: c ? Math.atan2(c[0] - c[2], c[3] - c[1]) * 180 / Math.PI : 0
                color: s.mark
                onCChanged: { lit = true; blink.restart() }
                Timer { id: blink; interval: 550; repeat: true; running: caretMark.visible; onTriggered: caretMark.lit = !caretMark.lit }
                Rectangle { visible: typing.preedit.length > 0; width: pre.implicitWidth + Theme.px(4); height: parent.height; color: Theme.solidRaised; Text { id: pre; anchors.centerIn: parent; text: typing.preedit; color: Theme.textPrimary; font.pixelSize: parent.height * 0.75; font.underline: true } }
            }
        }
    }
    readonly property var engine: office
    property var pen: ({ mode: "pen", color: "#e0483a", width: 3 })
    // the accent as it can be seen on a slide, whatever its ground
    readonly property color mark: {
        const b = String(app.slide.background || "#fff"), c = b.charAt(0) === "#" ? Qt.color(b) : Qt.color("white");
        return Qt.hsla(Math.max(0, Theme.primary.hslHue), Math.min(0.75, Theme.primary.hslSaturation), c.hslLightness > 0.5 ? 0.38 : 0.72, 1);
    }
    // the corners of the outline that is being changed
    property var points: []
    readonly property string pointsOf: tool.points ? JSON.stringify([tool.points, sel.one ? sel.one.geom : 0, sel.boxes]) : ""
    onPointsOfChanged: if (pointsOf.length) office.run("shape.points", { id: tool.points }, (v) => s.points = v ? [].concat.apply([], v.paths) : []); else points = []

    function offerHere() { const b = sel.boxes[0]; offer(paper.x + (b ? b.x + b.w / 2 : size[0] / 2) * zoom, paper.y + (b ? b.y + b.h / 2 : size[1] / 2) * zoom) }
    function offer(mx, my) {
        const n = sel.boxes.length > 0, run = (id, p) => () => app.run(id, p || {});
        // (what the press chose is known a moment later)
        Qt.callLater(() => office.ask("run", { id: "format.state" }, () => {
            const b = s.sel.boxes, one = s.sel.one;
            app.menu.show(mouse, mx, my, b.length ? [
                { text: "cut", icon: "scissors", key: "Ctrl+X", run: () => app.copy(true) },
                { text: "copy", icon: "copy", key: "Ctrl+C", run: () => app.copy(false) },
                { text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => app.paste() },
                { text: "duplicate", icon: "copy-simple", key: "Ctrl+D", run: run("edit.duplicate") },
                null,
                { text: "bring to front", icon: "arrow-line-up", run: run("arrange.bringToFront") },
                { text: "send to back", icon: "arrow-line-down", run: run("arrange.sendToBack") },
                ...(b.length > 1 ? [{ text: "group", icon: "=group", key: "Ctrl+G", run: run("arrange.group") }] : one && one.kind === "group" ? [{ text: "ungroup", icon: "=ungroup", key: "Ctrl+Shift+G", run: run("arrange.ungroup") }] : []),
                ...(one && one.kind === "shape" ? [{ text: "edit points", icon: "=editpath", run: run("shape.editPoints") }] : []),
                { text: "lock", icon: "lock", run: run("shape.lock") },
                null,
                { text: "animate", icon: "sparkle", run: () => app.showTool("motion") },
                { text: "comment", icon: "chat-circle", key: "Ctrl+Alt+M", run: () => app.showTool("comment") },
                { text: "delete", icon: "trash", key: "Delete", run: run("edit.delete") }
            ] : [
                { text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => app.paste() },
                { text: "select all", icon: "selection-all", key: "Ctrl+A", run: run("edit.selectAll") },
                null,
                { text: "new slide", icon: "plus", key: "Ctrl+M", run: run("slide.new") },
                { text: "layout", icon: "layout", run: () => app.showTool("layout") },
                { text: "comment", icon: "chat-circle", key: "Ctrl+Alt+M", run: () => app.showTool("comment") }
            ]);
        }));
    }

    Typing {
        id: typing
        focus: true
        anchors.fill: view
        z: -1
        caret: Qt.rect(paper.x + caretMark.x - view.contentX, paper.y + caretMark.y - view.contentY, caretMark.width, caretMark.height)
        onTyped: (t) => office.ask("type", { text: t })
        onPressed: (k, ctrl, shift, alt) => {
            const n = s.app.slides.length, i = s.app.slide.index;
            // nothing chosen: the arrows go through the slides
            if (!s.sel.boxes.length && !s.sel.text && !ctrl) {
                if (k === "Down" || k === "Right" || k === "PageDown") { if (i < n - 1) s.app.toSlide(i + 1); return }
                if (k === "Up" || k === "Left" || k === "PageUp") { if (i > 0) s.app.toSlide(i - 1); return }
                if (k === "Home" || k === "End") { s.app.toSlide(k === "Home" ? 0 : n - 1); return }
                if ((k === "Delete" || k === "Backspace") && s.app.slidesLast && n > 1) { s.app.run("slide.delete"); return }
            }
            office.ask("key", { key: k, ctrl: ctrl, shift: shift, alt: alt });
        }
        Accessible.role: Accessible.EditableText
        Accessible.name: "Slide " + (s.app.slide.index + 1) + (s.app.slide.title ? ", " + s.app.slide.title : "")
    }
}
