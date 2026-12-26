import QtQuick
import Shade

// How large letters are, on a slider: close steps where text is read, wide ones where it is a title.
// Its track is the letters themselves. A size between the steps can be typed. With `looks: ""` and a `unit`
// it is any amount whose small steps matter most, as seconds.
SlideLine {
    id: s
    property var sizes: [6, 7, 8, 9, 10, 10.5, 11, 12, 13, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 48, 60, 72, 96]
    property var size: null                 // points, or null: several
    property string unit: " pt"
    property real least: 1
    property real most: 400
    property var set: null                  // (points) => [command, params]
    function place(pt) { const n = sizes.length; if (pt <= sizes[0]) return 0; for (let i = 1; i < n; i++) if (pt <= sizes[i]) return i - 1 + (pt - sizes[i - 1]) / (sizes[i] - sizes[i - 1]); return n - 1 }
    function points(p) { const i = Math.max(0, Math.min(sizes.length - 2, Math.floor(p))), v = sizes[i] + (sizes[i + 1] - sizes[i]) * (p - i); return Math.round(v * 10) / 10 }
    property bool several: size === null || size === undefined
    name: "size"
    looks: "size"
    from: 0
    to: sizes.length - 1
    step: 1
    value: several ? place(12) : place(size)
    format: (p) => several && !slide.pressed ? "–" : (Math.abs(p - value) < 1e-6 && size ? +Number(size).toFixed(unit === " s" ? 2 : 1) : points(p)) + unit
    // (larger than the track goes, too)
    parse: (n) => { if (!n.length) return NaN; const pt = Math.max(least, Math.min(most, n[0])); if (pt > sizes[sizes.length - 1]) { const a = set(pt); app.live(a[0], a[1], true); return NaN } return place(pt) }
    act: (p) => set(points(p))
}
