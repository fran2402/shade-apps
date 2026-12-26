import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The picture and everything done on it. `origin`: the canvas point in the corner here, `zoom`: how
// large one of its pixels is.
Item {
    id: b
    required property var app
    readonly property var doc: app.doc
    property real zoom: 1
    property point origin: Qt.point(0, 0)
    property bool fitted: true              // as large as fits, also when the window changes
    // turned or mirrored on the screen only. `plane` is what is turned: large enough to fill the corners,
    // and origin is the canvas point in its corner
    property real turn: 0
    property bool flipped: false
    property bool before: false             // the picture as it was at first, left of a line
    readonly property bool turned: turn !== 0 || flipped
    readonly property real pw: turn !== 0 ? Math.ceil(Math.hypot(width, height)) : width
    readonly property real ph: turn !== 0 ? pw : height
    readonly property point middle: Qt.point(origin.x + pw / 2 / zoom, origin.y + ph / 2 / zoom)
    function turnTo(v) { const m = Qt.point(middle.x, middle.y); turn = v; lookAt(m.x, m.y) }
    function lookAt(x, y) { origin = Qt.point(x - pw / 2 / zoom, y - ph / 2 / zoom); fitted = false }
    property bool space: false              // held: the hand, whatever the tool
    readonly property alias typing: typing
    readonly property bool busy: area.pressed
    readonly property bool hand: space || app.tool === "hand" || area.panning
    readonly property var kind: Tools.all[app.tool] || ({})
    readonly property real trailSize: Number((app.options || {}).size) || 1
    clip: true

    function openNote(i) { pins.open(i) }
    function clampZoom(z) { return Math.max(0.02, Math.min(64, z)) }
    // the artboards, or the canvas when there are none; what lies around them is the pasteboard
    readonly property var boards: doc.boards || []
    // (a new artboard is brought into sight)
    property int count: 0
    onBoardsChanged: {
        const m = boards.length > count && count > 0 ? boards.find(m => m.id === doc.board) : null;
        count = boards.length;
        if (m && (m.box[0] < origin.x || m.box[1] < origin.y || m.box[0] + m.box[2] > origin.x + pw / zoom || m.box[1] + m.box[3] > origin.y + ph / zoom)) Qt.callLater(fit);
    }
    readonly property var papers: !doc.open ? [] : boards.length ? boards.map(p => p.box) : [[0, 0, doc.w, doc.h]]
    readonly property var all: papers.length ? papers.reduce((a, p) => { const x = Math.min(a[0], p[0]), y = Math.min(a[1], p[1]); return [x, y, Math.max(a[0] + a[2], p[0] + p[2]) - x, Math.max(a[1] + a[3], p[1] + p[3]) - y] }) : [0, 0, 1, 1]
    readonly property real ruled: app.rulers && !turned ? Theme.px(18) : 0      // how much the rulers take
    onRuledChanged: if (fitted) fit(one)
    // on the artwork, not on the interface: seen on any picture, whatever colors the theme has
    readonly property color markColor: "#d6207f"       // Smart Guides
    readonly property color guideColor: "#0093b3"      // the guides from the rulers
    readonly property alias pointer: ring.at
    readonly property alias chosen: marks.chosen
    readonly property bool pointed: area.containsMouse
    property bool one: false                // fitted to the artboard that is chosen, not to all of them
    function fit(alone) {
        if (!doc.open || width < 10 || height < 10) return;
        one = alone === true && boards.some(p => p.id === doc.board);
        const m = Theme.px(28), left = ruled, top = ruled + (boards.length ? Theme.px(14) : 0), r = one ? boards.find(p => p.id === doc.board).box : all;
        const a = turn * Math.PI / 180, c = Math.abs(Math.cos(a)), s = Math.abs(Math.sin(a));
        zoom = clampZoom(Math.min((width - 2 * m - left) / (r[2] * c + r[3] * s), (height - 2 * m - top) / (r[2] * s + r[3] * c)));
        origin = Qt.point(r[0] + r[2] / 2 - (pw + left) / 2 / zoom, r[1] + r[3] / 2 - (ph + top) / 2 / zoom);
        fitted = true;
    }
    function zoomTo(z, x, y) {
        z = clampZoom(z);
        if (x === undefined) { x = pw / 2; y = ph / 2 }
        const at = toCanvas(x, y);
        zoom = z;
        origin = Qt.point(at.x - x / z, at.y - y / z);
        fitted = false;
    }
    readonly property var steps: [0.02, 0.03, 0.05, 0.0625, 0.0833, 0.125, 0.1667, 0.25, 0.3333, 0.5, 0.6667, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 32, 64]
    function zoomStep(by, x, y) { const l = by > 0 ? steps.find(z => z > zoom * 1.01) : steps.slice().reverse().find(z => z < zoom / 1.01); if (l) zoomTo(l, x, y) }
    function pan(dx, dy) {
        // as far as the pasteboard goes: once the size of what lies on it, to every side
        const r = all, keep = Theme.px(60) / zoom, within = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
        if (turn !== 0) { const m = middle; lookAt(within(m.x - dx / zoom, r[0] - r[2], r[0] + 2 * r[2]), within(m.y - dy / zoom, r[1] - r[3], r[1] + 2 * r[3])); return }
        origin = Qt.point(within(origin.x - dx / zoom, r[0] - r[2] + keep - width / zoom, r[0] + 2 * r[2] - keep), within(origin.y - dy / zoom, r[1] - r[3] + keep - height / zoom, r[1] + 2 * r[3] - keep));
        fitted = false;
    }
    function toCanvas(x, y) { return Qt.point(origin.x + x / zoom, origin.y + y / zoom) }
    onWidthChanged: if (fitted) fit(one)
    onHeightChanged: if (fitted) fit(one)
    // (artboards come and go without the view jumping; another canvas is shown whole)
    readonly property string which: !doc.open ? "" : boards.length ? "boards" : doc.w + "x" + doc.h
    property string had: ""
    onWhichChanged: { if (which.length && (!had.length || had !== "boards" && which !== "boards")) fit(); had = which }
    // the document grew to the left or up: what is seen stays where it is
    readonly property string grown: (doc.corner || [0, 0]).join()
    property point corner: Qt.point(0, 0)
    onGrownChanged: { const c = doc.corner || [0, 0], dx = c[0] - corner.x, dy = c[1] - corner.y; corner = Qt.point(c[0], c[1]); if (!app.changing) origin = Qt.point(origin.x + dx, origin.y + dy) }
    onZoomChanged: app.engine.ask("view", { scale: zoom })
    Component.onCompleted: fit()

    Item {
    id: holder
    anchors.fill: parent
    Item {
    id: plane
    anchors.centerIn: parent
    width: b.pw; height: b.ph
    rotation: b.turn
    transform: Scale { origin.x: b.pw / 2; xScale: b.flipped ? -1 : 1 }
    Paper { anchors.fill: parent; visible: b.doc.open === true; board: b; papers: b.papers; ready: easel.ready; grounds: easel.grounds }
    Easel { id: easel; anchors.fill: parent; papers: b.papers; visible: b.doc.open === true; office: b.app.engine; origin: b.origin; corner: b.corner; zoom: b.zoom }
    Easel {
        id: ants
        anchors.fill: parent
        what: "ants"
        visible: b.doc.open === true && b.app.picked !== null
        office: b.app.engine; origin: b.origin; corner: b.corner; zoom: b.zoom
        Timer { interval: 110; repeat: true; running: ants.visible && b.app.active; onTriggered: ants.phase = (ants.phase + 1) % 8 }
    }
    // (Quick Mask: what is not selected is under a red film)
    Easel { anchors.fill: parent; what: "veil"; visible: b.doc.open === true && b.doc.masking === true; office: b.app.engine; origin: b.origin; corner: b.corner; zoom: b.zoom }
    Marks {
        id: marks
        anchors.fill: parent
        visible: b.doc.open === true && b.app.tool !== "crop" && !b.app.pull
        office: b.app.engine; origin: b.origin; zoom: b.zoom
        unit: Theme.px(10) / 10
        accent: Theme.primary; ink: "#ffffff"
        guide: b.markColor; guideInk: "#ffffff"
        font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
        trail: b.trailSize
    }

    // the artboards' names, over them
    Repeater {
        model: b.boards.length
        delegate: Item {
            id: tag
            required property int index
            readonly property var m: b.boards[index] || ({ id: -1, name: "", box: [0, 0, 0, 0] })
            readonly property bool on: b.doc.board === m.id
            x: Math.round((m.box[0] - b.origin.x) * b.zoom); y: Math.round((m.box[1] - b.origin.y) * b.zoom)
            width: Math.round(m.box[2] * b.zoom); height: Math.round(m.box[3] * b.zoom)
            Rectangle { visible: tag.on; anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: Theme.textMuted }
            Item {
                visible: tag.width > Theme.px(24)
                y: -height; width: Math.min(tag.width, nm.implicitWidth + Theme.px(4)); height: Theme.px(20)
                Txt { id: nm; anchors.verticalCenter: parent.verticalCenter; width: parent.width; elide: Text.ElideRight; text: tag.m.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; color: tag.on || ta.containsMouse ? Theme.textPrimary : Theme.textMuted }
                MouseArea { id: ta; anchors.fill: parent; z: 1; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.app.chooseBoard(tag.m.id) }
            }
        }
    }
    Guides { z: 1; chosen: marks.chosen; anchors.fill: parent; visible: b.doc.open === true && b.app.tool !== "crop"; app: b.app; board: b }

    Typing {
        id: typing
        anchors.fill: parent
        caret: marks.caret
        readonly property bool wanted: b.app.engine.state.typing === true
        onWantedChanged: if (wanted) forceActiveFocus(); else focus = false
        onTyped: (t) => b.app.engine.ask("type", { text: t })
        onPressed: (key, ctrl, shift, alt) => b.app.engine.ask("key", { key: key, ctrl: ctrl, shift: shift, alt: alt })
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: b.doc.open === true && b.app.tool !== "crop"
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        property bool panning: false
        property bool drawing: false
        property real closer: 0             // the zoom when the Zoom tool was pressed
        property int count: 1
        property point last
        cursorShape: {
            if (b.app.tool === "board") return ({ move: Qt.SizeAllCursor, "size-h": Qt.SizeHorCursor, "size-v": Qt.SizeVerCursor, "size-f": Qt.SizeFDiagCursor, "size-b": Qt.SizeBDiagCursor })[b.app.engine.state.cursor] || Qt.CrossCursor;
            if (b.hand) return pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor;
            if (b.kind.ring) return ring.small ? Qt.CrossCursor : Qt.BlankCursor;
            if (b.app.tool === "move" || b.kind.art || b.app.tool === "node")
                return ({ move: Qt.SizeAllCursor, "size-h": Qt.SizeHorCursor, "size-v": Qt.SizeVerCursor, "size-f": Qt.SizeFDiagCursor, "size-b": Qt.SizeBDiagCursor,
                          turn: Qt.PointingHandCursor, point: Qt.PointingHandCursor, text: Qt.IBeamCursor, cross: Qt.CrossCursor })[b.app.engine.state.cursor] || Qt.ArrowCursor;
            return Qt.CrossCursor;
        }
        function what(m, more) {
            const p = b.toCanvas(m.x, m.y);
            return Object.assign({ x: p.x, y: p.y, c: [b.corner.x, b.corner.y], pick: b.app.picking, shift: !!(m.modifiers & Qt.ShiftModifier), ctrl: !!(m.modifiers & Qt.ControlModifier), alt: !!(m.modifiers & Qt.AltModifier), tol: Theme.px(8) / b.zoom }, more || {});
        }
        onPressed: (m) => {
            b.app.back(true);
            b.app.settleFilter();
            last = Qt.point(m.x, m.y);
            count = 1;
            if (m.button === Qt.RightButton) { const q = mapToItem(b, m.x, m.y); b.app.offerHere(b, q.x, q.y, what(m)); return }
            if (m.button === Qt.MiddleButton || b.hand) { panning = true; return }
            if (b.app.tool === "zoom") { closer = b.zoom; return }
            const p = what(m);
            if (b.app.tool === "picker") { b.app.pickAt(p); return }
            drawing = true;
            b.app.engine.ask("press", Object.assign(p, pen.active ? { at: b.lean(p), p: pen.force } : { at: [p.x, p.y] }));
        }
        onDoubleClicked: count = 2
        onPositionChanged: (m) => {
            ring.at = Qt.point(m.x, m.y);
            if (closer) { b.zoomTo(closer * Math.pow(1.01, m.x - last.x), last.x, last.y); return }
            if (panning) { b.pan(m.x - last.x, m.y - last.y); last = Qt.point(m.x, m.y); return }
            if (drawing) { const p = what(m); b.app.engine.ask(b.kind.ink ? "ink" : "drag", b.kind.ink ? Object.assign(p, pen.active ? { at: [b.lean(p)], p: pen.force } : { at: [[p.x, p.y]] }) : p) }
            else if (pressed && b.app.tool === "picker") b.app.pickAt(what(m));
            else if (!pressed && b.app.tool !== "zoom") b.app.engine.ask("hover", what(m));
        }
        function end(m) { if (closer && Math.abs(b.zoom / closer - 1) < 0.02) b.zoomStep(m.modifiers & Qt.AltModifier ? -1 : 1, last.x, last.y); closer = 0; if (drawing) b.app.engine.ask("release", what(m, { count: Math.hypot(m.x - last.x, m.y - last.y) < Theme.px(5) ? count : 1 }), b.app.answer()); drawing = panning = false }
        onReleased: (m) => end(m)
        onCanceled: { if (drawing) b.app.engine.ask("drop"); closer = 0; drawing = panning = false }
        onWheel: (w) => {
            const fine = w.pixelDelta.x !== 0 || w.pixelDelta.y !== 0;
            const sx = fine ? w.pixelDelta.x : w.angleDelta.x / 2, sy = fine ? w.pixelDelta.y : w.angleDelta.y / 2;
            if (w.modifiers & Qt.AltModifier) { b.turnTo(Math.round((b.turn + (sy || sx) / 8 + 540) % 360 - 180)); return }
            // (which way is right there, when it is turned)
            const a = b.turn * Math.PI / 180, fx = b.flipped ? -sx : sx, dx = fx * Math.cos(a) + sy * Math.sin(a), dy = sy * Math.cos(a) - fx * Math.sin(a);
            if (w.modifiers & Qt.ControlModifier) b.zoomTo(b.zoom * Math.pow(1.0025, fine ? sy * 2 : w.angleDelta.y), w.x, w.y);
            else if (w.modifiers & Qt.ShiftModifier && !b.turned) b.pan(dy || dx, 0);
            else b.pan(dx, dy);
        }
    }
    // how large the brush is
    Rectangle {
        id: ring
        property point at
        readonly property real d: b.trailSize * b.zoom
        readonly property bool small: d < Theme.px(6)
        visible: b.kind.ring === true && area.containsMouse && !b.hand && !small && area.enabled
        x: at.x - d / 2; y: at.y - d / 2
        width: d; height: d; radius: d / 2
        color: "transparent"
        border.width: 1; border.color: "white"
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.7) }
    }

    Loader {
        active: b.app.tool === "crop" && b.doc.open === true
        anchors.fill: parent
        sourceComponent: CropOverlay { app: b.app; board: b }
    }

    Pins { visible: b.doc.open === true; anchors.fill: parent; app: b.app; board: b }
    Notes { id: pins; visible: b.doc.open === true && b.app.notes; anchors.fill: parent; app: b.app; board: b }
    Loader { active: b.app.pull !== null && b.doc.open === true; anchors.fill: parent; sourceComponent: Pull { app: b.app; board: b } }

    // as it was at first, left of a line that can be dragged
    Item {
        id: past
        property real cut: 0.5
        visible: b.before && b.doc.open === true
        width: Math.round(parent.width * cut); height: parent.height
        clip: true
        Rectangle { x: Math.max(0, -b.origin.x * b.zoom); y: Math.max(0, -b.origin.y * b.zoom); width: Math.min(b.pw, (b.doc.w - b.origin.x) * b.zoom) - x; height: Math.min(b.ph, (b.doc.h - b.origin.y) * b.zoom) - y; color: Theme.panelSolid }
        Easel { width: b.pw; height: b.ph; what: "before"; office: b.app.engine; origin: b.origin; corner: b.corner; zoom: b.zoom }
    }
    Item {
        visible: past.visible
        x: past.width - width / 2; width: Theme.px(24); height: parent.height
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(2); height: parent.height; color: Theme.primary }
        Rectangle { anchors.centerIn: parent; width: Theme.px(24); height: Theme.px(40); radius: Theme.rControl; color: Theme.panelSolid; border.width: Theme.px(2); border.color: Theme.primary; Icon { anchors.centerIn: parent; name: "arrows-horizontal"; size: Theme.px(14) } }
        MouseArea { id: line; anchors.fill: parent; hoverEnabled: true; preventStealing: true; cursorShape: Qt.SplitHCursor; onPositionChanged: (m) => { if (pressed) past.cut = Math.max(0.02, Math.min(0.98, mapToItem(plane, m.x, 0).x / plane.width)) } }
        Tip { target: line; text: "Left: before. Right: after" }
    }
    }
    }

    // (a pen's strokes come as the mouse's do; how hard it presses is read here)
    PointHandler { id: pen; target: null; acceptedDevices: PointerDevice.Stylus; readonly property real force: active && point.pressure > 0 ? point.pressure : 1 }
    PinchHandler {
        id: pinch
        enabled: b.doc.open === true
        target: null
        property real from: 1
        onActiveChanged: if (active) from = b.zoom
        onActiveScaleChanged: if (active) { const q = plane.mapFromItem(b, centroid.position.x, centroid.position.y); b.zoomTo(from * activeScale, q.x, q.y) }
    }

    function lean(p) { const t = b.app.pen.tilt; return [p.x, p.y, pen.force, t.x, t.y] }

    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: (d) => { if (d.urls.length) b.app.dropped(d.urls.map(u => decodeURIComponent(u.toString().replace(/^file:\/\//, "")))) }
        Rectangle { visible: parent.containsDrag; anchors.fill: parent; color: Theme.soft(Theme.primary, 0.08); radius: Theme.rounding; border.width: Theme.selOutline; border.color: Theme.primary }
    }

    Overview { visible: b.doc.open === true && b.app.overview; source: b.turned ? holder : easel; z: 2; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.s3; app: b.app; board: b }
    TaskBar { source: easel; z: 2; app: b.app; board: b }
    InsideBar { source: b.turned ? holder : easel; z: 2; anchors.horizontalCenter: parent.horizontalCenter; y: b.app.rulers ? Theme.px(28) : Theme.s3; app: b.app }
}
