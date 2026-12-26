import QtQuick

// Wheel scrolling for a Flickable or ListView: a mouse wheel glides (eased), a touchpad follows the
// fingers 1:1 and coasts on after they lift; Shift turns the wheel sideways. Ctrl+wheel doesn't
// scroll: it goes out as ctrlWheel, for a view that zooms by zoomOf(event). Declare it inside the view:
//     SmoothScroll { flickable: list }
WheelHandler {
    id: h
    required property Flickable flickable
    property real notch: Theme.px(110)               // pixels per wheel notch
    signal ctrlWheel(var event, point at)
    // how much larger one Ctrl+wheel event makes things: a tenth per notch, and as much less as it is less than one
    function zoomOf(e) { return Math.pow(1.1, (e.angleDelta.y || e.pixelDelta.y * 4) / 120) }

    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    acceptedModifiers: Qt.KeyboardModifierMask

    readonly property real minY: flickable.originY - flickable.topMargin
    readonly property real maxY: Math.max(minY, flickable.originY + flickable.contentHeight + flickable.bottomMargin - flickable.height)
    readonly property real minX: flickable.originX - flickable.leftMargin
    readonly property real maxX: Math.max(minX, flickable.originX + flickable.contentWidth + flickable.rightMargin - flickable.width)
    function clampY(y) { return Math.max(minY, Math.min(maxY, y)) }
    function clampX(x) { return Math.max(minX, Math.min(maxX, x)) }

    // eased scroll by (dx, dy) pixels; successive calls add to the running target
    function scrollBy(dx, dy) {
        flickable.cancelFlick();
        if (dy !== 0) {
            const from = glideY.running ? glideY.to : flickable.contentY;
            glideY.stop();
            glideY.to = clampY(from + dy);
            glideY.start();
        }
        if (dx !== 0) {
            const from = glideX.running ? glideX.to : flickable.contentX;
            glideX.stop();
            glideX.to = clampX(from + dx);
            glideX.start();
        }
    }
    function stop() { glideX.stop(); glideY.stop(); flickable.cancelFlick(); }

    property NumberAnimation glideY: NumberAnimation { target: h.flickable; property: "contentY"; duration: 220; easing.type: Easing.OutCubic }
    property NumberAnimation glideX: NumberAnimation { target: h.flickable; property: "contentX"; duration: 220; easing.type: Easing.OutCubic }

    // touchpad: move with the fingers, then coast with the speed they had when they lifted
    property var samples: []
    function follow(dx, dy) {
        stop();
        flickable.contentX = clampX(flickable.contentX + dx);
        flickable.contentY = clampY(flickable.contentY + dy);
        const now = Date.now();
        samples = samples.filter(o => now - o.t < 90).concat([{ t: now, dx: dx, dy: dy }]);
        coast.restart();
    }
    property Timer coast: Timer {
        interval: 60          // no touchpad event this long: the fingers have lifted
        onTriggered: {
            const s = h.samples;
            h.samples = [];
            if (s.length < 3) return;
            const dt = Math.max(16, s[s.length - 1].t - s[0].t) / 1000;
            let dx = 0, dy = 0;
            for (const o of s) { dx += o.dx; dy += o.dy; }
            const vx = dx / dt, vy = dy / dt;
            if (Math.abs(vy) > 250 || Math.abs(vx) > 250) h.flickable.flick(-vx, -vy);
        }
    }

    // fingers that go only sideways: a WheelHandler hears one direction, and says nothing of these
    property WheelHandler across: WheelHandler {
        parent: h.parent
        target: null
        enabled: h.enabled && h.maxX > h.minX + 1
        orientation: Qt.Horizontal
        acceptedDevices: h.acceptedDevices
        acceptedModifiers: Qt.KeyboardModifierMask
        onWheel: (e) => {
            if (e.pixelDelta.y !== 0 || e.angleDelta.y !== 0 || e.modifiers & Qt.ControlModifier) { e.accepted = false; return }   // h has it
            if (e.pixelDelta.x !== 0) h.follow(-e.pixelDelta.x, 0); else h.scrollBy(-e.angleDelta.x * h.notch / 120, 0);
        }
    }

    onWheel: (e) => {
        if (e.modifiers & Qt.ControlModifier) {
            h.ctrlWheel(e, h.flickable.mapFromItem(h.parent, point.position.x, point.position.y));
            return;
        }
        const sideways = e.modifiers & Qt.ShiftModifier;
        if (e.pixelDelta.x !== 0 || e.pixelDelta.y !== 0) {          // touchpad: pixels
            const dx = -(sideways ? e.pixelDelta.y : e.pixelDelta.x);
            const dy = sideways ? 0 : -e.pixelDelta.y;
            h.follow(dx, dy);
        } else if (e.angleDelta.x !== 0 || e.angleDelta.y !== 0) {    // wheel: notches
            const line = h.notch / 120;
            const dx = -(sideways ? e.angleDelta.y : e.angleDelta.x) * line;
            const dy = sideways ? 0 : -e.angleDelta.y * line;
            h.scrollBy(dx, dy);
        }
    }
}
