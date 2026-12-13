import QtQuick
import Shade

// The moon as seen from the north: the lit part by the phase (0 new, 0.5 full), lit from the right
// while waxing.
Canvas {
    id: m
    property real phase: 0
    onPhaseChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        const r = Math.min(width, height) / 2 - 1, x = width / 2, y = height / 2;
        c.fillStyle = Theme.line;
        c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); c.fill();
        const k = Math.cos(2 * Math.PI * phase), waxing = phase < 0.5;
        c.save();
        c.translate(x, y);
        if (!waxing) c.scale(-1, 1);
        c.fillStyle = Theme.textPrimary;
        c.beginPath();
        c.arc(0, 0, r, -Math.PI / 2, Math.PI / 2, false);          // the lit half's rim
        c.save();
        c.scale(Math.max(0.001, Math.abs(k)), 1);
        // the terminator back up: towards the lit side for a crescent, away for a gibbous moon
        if (k > 0) c.arc(0, 0, r, Math.PI / 2, -Math.PI / 2, true);
        else c.arc(0, 0, r, Math.PI / 2, Math.PI * 3 / 2, false);
        c.restore();
        c.closePath();
        c.fill();
        c.restore();
    }
}
