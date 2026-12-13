import QtQuick
import Shade

// The sun's day as an arc from sunrise to sunset over a horizon line, the sun where it is now
// (below the line at night, on the dotted continuation).
Canvas {
    id: s
    property real frac: 0.5        // 0 sunrise, 1 sunset; outside: night
    onFracChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        const w = width, h = height, base = h * 0.72, rx = w / 2 - 10, ry = base - 8, cx = w / 2;
        // horizon
        c.strokeStyle = Theme.line; c.lineWidth = 1;
        c.beginPath(); c.moveTo(0, base + 0.5); c.lineTo(w, base + 0.5); c.stroke();
        // the night's path below, dotted
        c.setLineDash([2, 4]);
        c.strokeStyle = Theme.tick;
        c.beginPath();
        for (let i = 0; i <= 40; i++) { const t = i / 40, x = cx + rx * Math.cos(Math.PI * t), y = base + (h - base - 4) * Math.sin(Math.PI * t); i ? c.lineTo(x, y) : c.moveTo(x, y); }
        c.stroke();
        c.setLineDash([]);
        // the day's arc, lit up to now
        const day = Math.max(0, Math.min(1, frac));
        c.lineWidth = 2;
        c.strokeStyle = Theme.soft(Theme.yellow, 0.35);
        c.beginPath();
        for (let i = 0; i <= 60; i++) { const t = i / 60, x = cx - rx * Math.cos(Math.PI * t), y = base - ry * Math.sin(Math.PI * t); i ? c.lineTo(x, y) : c.moveTo(x, y); }
        c.stroke();
        if (frac > 0) {
            c.strokeStyle = Theme.yellow;
            c.beginPath();
            for (let i = 0; i <= 60 * day; i++) { const t = i / 60, x = cx - rx * Math.cos(Math.PI * t), y = base - ry * Math.sin(Math.PI * t); i ? c.lineTo(x, y) : c.moveTo(x, y); }
            c.stroke();
        }
        // the sun
        let sx, sy;
        if (frac >= 0 && frac <= 1) { sx = cx - rx * Math.cos(Math.PI * frac); sy = base - ry * Math.sin(Math.PI * frac); }
        else { const t = frac > 1 ? Math.min(1, (frac - 1) / Math.max(0.001, nightLen)) : 1 - Math.min(1, -frac / Math.max(0.001, nightLen)); sx = cx + rx * Math.cos(Math.PI * t); sy = base + (h - base - 4) * Math.sin(Math.PI * t); }
        c.fillStyle = frac >= 0 && frac <= 1 ? Theme.yellow : Theme.textFaint;
        c.beginPath(); c.arc(sx, sy, 6, 0, 2 * Math.PI); c.fill();
    }
    property real nightLen: 1      // the night's length in days' lengths (for the sun below)
}
