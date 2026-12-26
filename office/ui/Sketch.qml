import QtQuick
import Shade

// A choice as a small drawing: `draw` is [kind, …], as in the list under it. Drawn in the panel's own ink,
// what the choice is about in the accent.
Canvas {
    id: c
    property var draw: []
    property bool on: false
    readonly property color ink: Theme.textMuted
    readonly property color faint: Theme.soft(Theme.textFaint, 0.45)
    readonly property color hot: Theme.primary
    onDrawChanged: requestPaint()
    onHotChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const g = getContext("2d");
        g.reset();
        const f = kinds[draw[0]];
        if (f && width > 0 && height > 0) f(g, width, height, draw);
    }
    function box(g, x, y, w, h, color, line) { if (line) { g.strokeStyle = color; g.lineWidth = line; g.strokeRect(Math.round(x) + 0.5, Math.round(y) + 0.5, Math.round(w) - 1, Math.round(h) - 1) } else { g.fillStyle = color; g.fillRect(Math.round(x), Math.round(y), Math.round(w), Math.max(1, Math.round(h))) } }
    function seg(g, x1, y1, x2, y2, color, w) { g.strokeStyle = color; g.lineWidth = w || 1; g.beginPath(); g.moveTo(x1, y1); g.lineTo(x2, y2); g.stroke() }
    // lines of text in a box, the last one shorter
    function words(g, x, y, w, h, n, color) { const p = h / n, t = Math.max(1, Math.round(p * 0.34)); for (let i = 0; i < n; i++) box(g, x, y + i * p + (p - t) / 2, w * (i === n - 1 ? 0.62 : 1), t, color) }
    // a sheet of paper of these proportions, in the middle; its place
    function paper(g, w, h, ratio) { let ph = h - 4, pw = ph * ratio; if (pw > w - 6) { pw = w - 6; ph = pw / ratio } const r = [(w - pw) / 2, (h - ph) / 2, pw, ph]; box(g, r[0], r[1], r[2], r[3], Theme.soft(Theme.textPrimary, 0.09)); box(g, r[0], r[1], r[2], r[3], ink, 1); return r }
    readonly property var kinds: ({
        // ["paper", w / h, lines]
        paper: (g, w, h, d) => { const p = paper(g, w, h, d[1]); words(g, p[0] + p[2] * 0.18, p[1] + p[3] * 0.18, p[2] * 0.64, p[3] * 0.6, d[2] || 5, faint) },
        // ["margins", share of the width, share of the height]
        margins: (g, w, h, d) => { const p = paper(g, w, h, 0.72), x = p[2] * d[1], y = p[3] * d[2]; box(g, p[0] + x, p[1] + y, p[2] - 2 * x, p[3] - 2 * y, Theme.soft(hot, 0.35)); words(g, p[0] + x, p[1] + y, p[2] - 2 * x, p[3] - 2 * y, 6, hot) },
        // ["columns", n]
        columns: (g, w, h, d) => { const p = paper(g, w, h, 0.86), n = d[1], m = p[2] * 0.12, gap = 4, cw = (p[2] - 2 * m - gap * (n - 1)) / n; for (let i = 0; i < n; i++) words(g, p[0] + m + i * (cw + gap), p[1] + p[3] * 0.12, cw, p[3] * 0.76, 7, i % 2 ? faint : ink) },
        // ["break", page | column | nextPage | continuous]
        "break": (g, w, h, d) => {
            const side = d[1] !== "continuous", ph = h - 6, pw = Math.min(w * 0.36, ph * 0.76), x = side ? w / 2 - pw - 3 : (w - pw * 1.5) / 2, y = 3;
            const sheet = (x, w) => { box(g, x, y, w, ph, Theme.soft(Theme.textPrimary, 0.09)); box(g, x, y, w, ph, ink, 1) };
            if (d[1] === "column") { const q = pw * 1.7, a = (w - q) / 2; sheet(a, q); words(g, a + 4, y + 4, q / 2 - 7, ph * 0.4, 3, ink); seg(g, a + 4, y + ph * 0.6, a + q / 2 - 3, y + ph * 0.6, hot, 1.5); words(g, a + q / 2 + 3, y + 4, q / 2 - 7, ph * 0.6, 4, ink); return }
            if (!side) { const q = pw * 1.5; sheet(x, q); words(g, x + 4, y + 4, q - 8, ph * 0.32, 2, ink); g.setLineDash([2, 2]); seg(g, x + 3, y + ph * 0.5, x + q - 3, y + ph * 0.5, hot, 1.5); g.setLineDash([]); words(g, x + 4, y + ph * 0.6, q / 2 - 6, ph * 0.32, 3, ink); words(g, x + q / 2 + 2, y + ph * 0.6, q / 2 - 6, ph * 0.32, 3, ink); return }
            sheet(x, pw); sheet(w / 2 + 3, pw);
            words(g, x + 4, y + 4, pw - 8, ph * 0.4, 3, ink); seg(g, x + 4, y + ph * 0.6, x + pw - 4, y + ph * 0.6, hot, 1.5);
            if (d[1] === "nextPage") { words(g, w / 2 + 7, y + 4, pw / 2 - 5, ph * 0.6, 4, hot); words(g, w / 2 + 5 + pw / 2, y + 4, pw / 2 - 6, ph * 0.6, 4, hot) } else words(g, w / 2 + 7, y + 4, pw - 8, ph * 0.6, 4, ink);
        },
        // ["borders", all | outside | inside | none | top | bottom | left | double, cells]
        borders: (g, w, h, d) => {
            const k = d[1], n = d[2] || 2, bw = Math.min(w - 10, h * 1.5), bh = h - 12, x = Math.round((w - bw) / 2), y = 6, at = (i) => x + bw * i / n, down = (i) => y + bh * i / n;
            const l = (x1, y1, x2, y2, on) => { if (on) seg(g, Math.round(x1) + 0.5, Math.round(y1) + 0.5, Math.round(x2) + 0.5, Math.round(y2) + 0.5, hot, 1.5); else { g.setLineDash([1.5, 2.5]); seg(g, Math.round(x1) + 0.5, Math.round(y1) + 0.5, Math.round(x2) + 0.5, Math.round(y2) + 0.5, faint, 1); g.setLineDash([]) } };
            const out = k === "all" || k === "outside", inn = k === "all" || k === "inside";
            for (let i = 1; i < n; i++) { l(at(i), y, at(i), y + bh, inn); l(x, down(i), x + bw, down(i), inn) }
            l(x, y, x + bw, y, out || k === "top"); l(x, y, x, y + bh, out || k === "left"); l(x + bw, y, x + bw, y + bh, out || k === "right"); l(x, y + bh, x + bw, y + bh, out || k === "bottom" || k === "double");
            if (k === "double") l(x, y + bh - 3, x + bw, y + bh - 3, true);
            if (n === 1) words(g, x + 6, y + 4, bw - 12, bh - 8, 3, faint);
        },
        // ["list", "1.", "2.", "3.", indents…]
        list: (g, w, h, d) => {
            const l = d.slice(1, 4), into = d[4] || [0, 0, 0], p = (h - 8) / 3, size = Math.round(p * 0.86);
            g.font = "600 " + size + "px '" + Theme.font + "'"; g.textBaseline = "middle";
            for (let i = 0; i < 3; i++) { const x = 8 + into[i] * w * 0.1, y = 4 + p * (i + 0.5); g.fillStyle = hot; g.fillText(l[i], x, y + 0.5); const tx = x + Math.max(size, l[i].length * size * 0.62) + 5; box(g, tx, y - 1, Math.max(6, w - tx - 8 - (i === 1 ? 8 : 0)), 2, ink) }
        },
        // ["chart", kind, clustered | stacked | percentStacked]
        chart: (g, w, h, d) => {
            const k = d[1], m = 5, x0 = m + 2, y0 = h - m, W = w - 2 * m - 4, H = h - 2 * m, a = [0.42, 0.68, 0.5, 0.88], b = [0.6, 0.36, 0.72, 0.46], two = Theme.tertiary;
            const cx = w / 2, cy = h / 2, r = Math.min(w, h) / 2 - m + 1;
            const axis = () => { seg(g, x0 - 1.5, y0 - H, x0 - 1.5, y0 + 0.5, faint, 1); seg(g, x0 - 2, y0 + 0.5, x0 + W, y0 + 0.5, faint, 1) };
            const line = (v, color, fill) => { g.beginPath(); v.forEach((n, i) => { const x = x0 + W * i / (v.length - 1), y = y0 - H * n; i ? g.lineTo(x, y) : g.moveTo(x, y) }); if (fill) { g.lineTo(x0 + W, y0); g.lineTo(x0, y0); g.closePath(); g.fillStyle = Theme.soft(color, 0.45); g.fill() } else { g.strokeStyle = color; g.lineWidth = 1.8; g.lineJoin = "round"; g.stroke() } };
            const bars = (flat) => { const s = d[2] || "clustered", L = flat ? H : W, T = flat ? W : H, n = 3, p = L / n; for (let i = 0; i < n; i++) { let u = a[i], v = b[i]; const put = (at, thick, from, len, color) => flat ? box(g, x0 + from * T, y0 - H + at, len * T, thick, color) : box(g, x0 + at, y0 - (from + len) * T, thick, len * T, color); if (s === "clustered") { put(i * p + p * 0.14, p * 0.35, 0, u, hot); put(i * p + p * 0.5, p * 0.35, 0, v, two) } else { const k = s === "stacked" ? 0.68 : 1 / (u + v); put(i * p + p * 0.2, p * 0.6, 0, u * k, hot); put(i * p + p * 0.2, p * 0.6, u * k, v * k, two) } } };
            if (k === "column") { axis(); bars(false) } else if (k === "bar") { axis(); bars(true) }
            else if (k === "line") { axis(); const s = d[2] || "clustered"; line(s === "clustered" ? a : a.map(n => n * 0.6), hot); line(s === "clustered" ? b : s === "stacked" ? a.map((n, i) => n * 0.6 + b[i] * 0.5) : [1, 1, 1, 1], two) }
            else if (k === "area") { axis(); const s = d[2] || "clustered"; line(s === "clustered" ? b : s === "stacked" ? a.map((n, i) => n * 0.6 + b[i] * 0.5) : [1, 1, 1, 1], two, true); line(s === "clustered" ? a : a.map(n => n * 0.6), hot, true) }
            else if (k === "scatter") { axis(); [[0.12, 0.2], [0.28, 0.42], [0.4, 0.34], [0.55, 0.62], [0.7, 0.55], [0.88, 0.86]].forEach((p, i) => { g.beginPath(); g.arc(x0 + W * p[0], y0 - H * p[1], 2.2, 0, 7); g.fillStyle = i % 2 ? two : hot; g.fill() }) }
            else if (k === "histogram") { axis(); [0.18, 0.44, 0.82, 0.96, 0.62, 0.3, 0.12].forEach((v, i) => box(g, x0 + W * i / 7, y0 - H * v, W / 7 - 1, H * v, hot)) }
            else if (k === "pie" || k === "doughnut") { let t = -Math.PI / 2; [[0.46, hot], [0.32, two], [0.22, Theme.secondary]].forEach(s => { const e = t + s[0] * Math.PI * 2; g.beginPath(); if (k === "pie") g.moveTo(cx, cy); g.arc(cx, cy, r, t, e, false); if (k === "doughnut") g.arc(cx, cy, r * 0.55, e, t, true); g.closePath(); g.fillStyle = s[1]; g.fill(); g.strokeStyle = Theme.solidRaised; g.lineWidth = 1; g.stroke(); t = e }) }
            else if (k === "radar") { const poly = (f, color, fill) => { g.beginPath(); for (let i = 0; i < 5; i++) { const t = -Math.PI / 2 + i * Math.PI * 0.4, q = r * f(i); i ? g.lineTo(cx + Math.cos(t) * q, cy + Math.sin(t) * q) : g.moveTo(cx + Math.cos(t) * q, cy + Math.sin(t) * q) } g.closePath(); if (fill) { g.fillStyle = Theme.soft(color, 0.35); g.fill() } g.strokeStyle = color; g.lineWidth = fill ? 1.6 : 1; g.stroke() }; poly(() => 1, faint); poly(() => 0.5, faint); poly((i) => [0.9, 0.5, 0.75, 0.6, 0.85][i], hot, true) }
        },
        // ["spark", line | column | winLoss]
        spark: (g, w, h, d) => { const v = [0.3, 0.55, 0.4, 0.8, 0.62, 0.95], n = v.length, x = 6, y = h - 7, W = w - 12, H = h - 14; if (d[1] === "line") { g.beginPath(); v.forEach((k, i) => i ? g.lineTo(x + W * i / (n - 1), y - H * k) : g.moveTo(x, y - H * k)); g.strokeStyle = hot; g.lineWidth = 1.8; g.lineJoin = "round"; g.stroke() } else if (d[1] === "column") v.forEach((k, i) => box(g, x + W * i / n + 1, y - H * k, W / n - 2, H * k, hot)); else [1, 1, 0, 1, 0, 1].forEach((up, i) => box(g, x + W * i / n + 1, up ? h / 2 - H * 0.42 : h / 2 + 1, W / n - 2, H * 0.42, up ? hot : Theme.red)) },
        // ["wrap", inline | square | tight | topAndBottom | behindText | inFrontOfText]
        wrap: (g, w, h, d) => {
            const k = d[1], n = 6, x = 5, W = w - 10, p = (h - 6) / n, pw = W * 0.34, px = (w - pw) / 2, a = 1, b = 5;
            const pic = (alpha) => { if (k === "tight") { g.beginPath(); g.arc(w / 2, 3 + p * 3, p * 1.9, 0, 7); g.fillStyle = Theme.soft(hot, alpha); g.fill() } else if (k === "inline") box(g, x + W * 0.3, 3 + p * 1.2, W * 0.24, p * 1.7, Theme.soft(hot, alpha)); else box(g, px, 3 + p * a, pw, p * (b - a), Theme.soft(hot, alpha)) };
            if (k === "behindText") pic(0.45);
            for (let i = 0; i < n; i++) {
                const y = 3 + p * (i + 0.5) - 1, mid = i >= a && i < b;
                if (k === "inline" && i === 1) continue;
                if (k === "inline" && i === 2) { box(g, x, y, W * 0.27, 2, ink); box(g, x + W * 0.57, y, W * 0.43, 2, ink); continue }
                if (mid && k === "topAndBottom") continue;
                if (mid && (k === "square" || k === "tight")) { const half = k === "square" ? pw / 2 + 4 : Math.sqrt(Math.max(0, Math.pow(p * 1.9, 2) - Math.pow(p * (i + 0.5) - p * 3, 2))) + 4; box(g, x, y, w / 2 - half - x, 2, ink); box(g, w / 2 + half, y, w - 5 - w / 2 - half, 2, ink); continue }
                box(g, x, y, W * (i === n - 1 ? 0.6 : 1), 2, ink);
            }
            if (k !== "behindText") pic(k === "inFrontOfText" ? 1 : 0.85);
        },
        // ["table", { head, one, two, line, edge }]: a table in its own colors
        table: (g, w, h, d) => {
            const s = d[1] || {}, n = 5, x = 5, y = 5, W = w - 10, p = (h - 10) / n;
            if (!s.dark) box(g, x, y, W, h - 10, "#ffffff");
            for (let i = 0; i < n; i++) { const f = i === 0 ? s.head : i % 2 ? s.one : s.two; if (f) box(g, x, y + i * p, W, p + 0.5, f); for (let c = 0; c < 3; c++) box(g, x + W * c / 3 + 3, y + i * p + p / 2 - 1, W / 3 - (c ? 9 : 6), 2, i === 0 ? s.headInk || "#000000" : s.dark ? ink : "rgba(0,0,0,0.42)") }
            if (s.line) for (let i = 1; i < n; i++) seg(g, x, Math.round(y + i * p) + 0.5, x + W, Math.round(y + i * p) + 0.5, s.line, 1);
            if (s.edge) box(g, x, y, W, h - 10, s.edge, 1);
        },
        // ["cell", Left | Center | Right, Top | Center | Bottom]: where in its cell a value stands
        cell: (g, w, h, d) => { const x = 5, y = 4, W = w - 10, H = h - 8, tw = W * 0.4, th = 3; box(g, x, y, W, H, faint, 1); box(g, d[1] === "Left" ? x + 4 : d[1] === "Right" ? x + W - tw - 4 : x + (W - tw) / 2, d[2] === "Top" ? y + 4 : d[2] === "Bottom" ? y + H - th - 4 : y + (H - th) / 2, tw, th, on ? hot : ink) },
        // ["anchor", top | middle | bottom], ["fit", none | shrink | resize]
        anchor: (g, w, h, d) => { box(g, 6, 4, w - 12, h - 8, ink, 1); const t = h * 0.3, y = d[1] === "top" ? 7 : d[1] === "middle" ? (h - t) / 2 : h - 7 - t; words(g, w * 0.24, y, w * 0.52, t, 2, hot) },
        fit: (g, w, h, d) => { const k = d[1], y = k === "resize" ? 4 : h * 0.24, bh = h - 2 * y; box(g, w * 0.2, y, w * 0.6, bh, k === "resize" ? hot : ink, 1); if (k === "shrink") words(g, w * 0.27, y + 3, w * 0.46, bh - 6, 5, hot); else words(g, w * 0.27, k === "resize" ? y + 4 : y + 4, w * 0.46, h * 0.74, 4, k === "resize" ? ink : hot) },
        // ["under", single | double | thick | dotted | dash | wave | words]: a word with that line under it
        under: (g, w, h, d) => {
            const k = d[1], y = Math.round(h * 0.74) + 0.5, x = w * 0.2, W = w * 0.6, c = on ? hot : ink;
            g.font = "600 " + Math.round(h * 0.42) + "px '" + Theme.font + "'"; g.textBaseline = "alphabetic"; g.textAlign = "center"; g.fillStyle = Theme.textPrimary; g.fillText(k === "words" ? "a b" : "ab", w / 2, h * 0.58); g.textAlign = "start";
            if (k === "wave") { g.beginPath(); for (let i = 0; i <= W; i++) { const v = y + Math.sin(i * 0.9) * 1.6; i ? g.lineTo(x + i, v) : g.moveTo(x, v) } g.strokeStyle = c; g.lineWidth = 1.2; g.stroke(); return }
            if (k === "words") { seg(g, x + W * 0.08, y, x + W * 0.38, y, c, 1.4); seg(g, x + W * 0.62, y, x + W * 0.92, y, c, 1.4); return }
            g.setLineDash(k === "dotted" ? [1.5, 2.5] : k === "dash" ? [5, 3] : []); seg(g, x, y, x + W, y, c, k === "thick" ? 3 : 1.4); g.setLineDash([]); if (k === "double") seg(g, x, y + 3, x + W, y + 3, c, 1.4);
        },
        // ["drop", none | dropped | margin], ["tab", left | center | right | decimal | bar], ["lead", none | dot | hyphen | underscore]
        drop: (g, w, h, d) => { const k = d[1], x = w * 0.2, W = w * 0.62, y = 5, H = h - 10; if (k !== "none") box(g, k === "margin" ? x - 11 : x, y, 9, H * 0.55, hot); for (let i = 0; i < 5; i++) { const in_ = k === "dropped" && i < 3 ? 13 : 0; box(g, x + in_, y + i * H / 5, W - in_, 2, ink) } },
        tab: (g, w, h, d) => { const k = d[1], m = Math.round(w / 2) + 0.5; g.setLineDash([2, 2]); seg(g, m, 3, m, h - 3, hot, 1); g.setLineDash([]); if (k === "bar") { seg(g, m, 3, m, h - 3, hot, 1.6); return } for (let i = 0; i < 3; i++) { const L = w * [0.3, 0.22, 0.34][i], y = 6 + i * (h - 12) / 3, x = k === "left" ? m : k === "right" ? m - L : k === "center" ? m - L / 2 : m - L * 0.6; box(g, x, y, L, 2, ink) } },
        lead: (g, w, h, d) => { const y = Math.round(h / 2) + 0.5; box(g, 5, y - 1, w * 0.2, 2, ink); box(g, w - 5 - w * 0.12, y - 1, w * 0.12, 2, ink); if (d[1] === "none") return; g.setLineDash(d[1] === "dot" ? [1.5, 2.5] : d[1] === "hyphen" ? [4, 3] : []); seg(g, 5 + w * 0.24, y, w - 8 - w * 0.12, y, hot, 1.4); g.setLineDash([]) },
        // ["frame", none | box | double | dashed | dotted | thick | wave…]: a page in that line
        frame: (g, w, h, d) => { const p = paper(g, w, h, 0.76), k = d[1]; words(g, p[0] + p[2] * 0.24, p[1] + p[3] * 0.24, p[2] * 0.52, p[3] * 0.5, 4, faint); if (k === "none") return; const m = 3.5; g.setLineDash(k === "dashed" ? [4, 2.5] : k === "dotted" ? [1.5, 2] : []); g.strokeStyle = hot; g.lineWidth = k === "thick" ? 2.6 : 1.2; g.strokeRect(p[0] + m, p[1] + m, p[2] - 2 * m, p[3] - 2 * m); g.setLineDash([]); if (k === "double") g.strokeRect(p[0] + m + 2.5, p[1] + m + 2.5, p[2] - 2 * m - 5, p[3] - 2 * m - 5) },
        // ["place", 0 … 2 across, 0 … 2 down]: a box on a page; ["stand", top | center | justify | bottom]: the text on it
        place: (g, w, h, d) => { const p = paper(g, w, h, 0.76), bw = p[2] * 0.4, bh = p[3] * 0.26; box(g, p[0] + 3 + (p[2] - bw - 6) * d[1] / 2, p[1] + 3 + (p[3] - bh - 6) * d[2] / 2, bw, bh, on ? hot : Theme.soft(hot, 0.7)) },
        stand: (g, w, h, d) => { const p = paper(g, w, h, 0.76), k = d[1], x = p[0] + p[2] * 0.18, W = p[2] * 0.64, H = p[3] * 0.4, t = p[1] + 4, f = p[3] - 8; if (k === "justify") words(g, x, t, W, f, 4, hot); else words(g, x, k === "top" ? t : k === "center" ? t + (f - H) / 2 : t + f - H, W, H, 4, hot) },
        // ["gap", 0 … 1]: room between paragraphs
        gap: (g, w, h, d) => { const x = 8, W = w - 16, G = 3 + d[1] * 9; let y = 5; for (let p = 0; p < 3 && y < h - 8; p++) { for (let i = 0; i < 2 && y < h - 3; i++) { box(g, x, y, W * (i ? 0.6 : 1), 2, i ? ink : hot); y += 4.5 } y += G } },
        // ["dash", solid | dash | dot], ["ends", 0 | 1 | 2]
        dash: (g, w, h, d) => { g.setLineDash(d[1] === "dash" ? [4, 3] : d[1] === "dot" ? [1, 2] : []); seg(g, 8, h / 2, w - 8, h / 2, on ? hot : ink, 2.5); g.setLineDash([]) },
        ends: (g, w, h, d) => { const y = h / 2, tip = (x, s) => { g.beginPath(); g.moveTo(x, y); g.lineTo(x - s * 7, y - 4.5); g.lineTo(x - s * 7, y + 4.5); g.closePath(); g.fillStyle = hot; g.fill() }; seg(g, d[1] === 2 ? 14 : 8, y, d[1] ? w - 14 : w - 8, y, ink, 2); if (d[1]) tip(w - 8, 1); if (d[1] === 2) tip(8, -1) },
        // ["rule", bars | scale | signs | twice | top | low | mean | errors]
        rule: (g, w, h, d) => {
            const v = [0.35, 0.9, 0.6, 0.75], n = 4, p = (h - 8) / n, x = 8, W = w - 16, k = d[1];
            for (let i = 0; i < n; i++) {
                const y = 4 + i * p, fill = (c) => box(g, x, y + 1, W, p - 2, c), text = (c) => box(g, x + W * 0.55, y + p / 2 - 1, W * 0.36, 2, c || ink);
                box(g, x, y + 1, W, p - 2, Theme.soft(Theme.textFaint, 0.14));
                if (k === "bars") { box(g, x, y + 1, W * v[i], p - 2, Theme.soft(hot, 0.7)); continue }
                if (k === "scale") { fill(["#d9806a", "#7fbf7a", "#e0c060", "#a9c06a"][i]); text("rgba(0,0,0,0.5)"); continue }
                if (k === "signs") { const up = v[i] > 0.7, dn = v[i] < 0.5, cy = y + p / 2; g.beginPath(); if (up || dn) { const s = up ? -1 : 1; g.moveTo(x + 4, cy - s * 3); g.lineTo(x + 12, cy - s * 3); g.lineTo(x + 8, cy + s * 4) } else g.rect(x + 4, cy - 1.5, 8, 3); g.closePath(); g.fillStyle = up ? Theme.green : dn ? Theme.red : Theme.yellow; g.fill(); text(); continue }
                const hit = k === "twice" ? i === 0 || i === 2 : k === "top" ? i === 1 : k === "low" ? i === 0 : k === "mean" ? v[i] > 0.65 : k === "errors" && i === 2;
                if (hit) fill(k === "low" || k === "errors" ? Theme.soft(Theme.red, 0.75) : k === "twice" ? Theme.soft(Theme.yellow, 0.8) : Theme.soft(Theme.green, 0.75));
                if (k === "top" || k === "low" || k === "mean") box(g, x + 4, y + p / 2 - 1, W * 0.86 * v[i], 2, hit ? "rgba(0,0,0,0.6)" : ink); else text(hit ? "rgba(0,0,0,0.6)" : ink);
            }
        },
        // ["sort", up | down]: from the smallest, or from the largest
        sort: (g, w, h, d) => { const n = 5, p = (h - 8) / n; for (let i = 0; i < n; i++) box(g, 10, 4 + i * p + 1, (w - 20) * (d[1] === "up" ? i + 1 : n - i) / n, p - 2, on ? hot : Theme.soft(hot, 0.75)) },
        // ["tidy", twice | commas | spaces | like | down]: what is there, an arrow, what becomes of it
        tidy: (g, w, h, d) => {
            const k = d[1], n = 3, p = (h - 10) / n, m = w / 2, W = m - 16, L = 8, R = m + 8, bar = (x, i, part, c) => box(g, x, 5 + i * p + 1, W * part, p - 2, c || Theme.soft(ink, 0.6)), acc = Theme.soft(hot, 0.8);
            seg(g, m - 4, h / 2, m + 3, h / 2, ink, 1); seg(g, m, h / 2 - 3, m + 3, h / 2, ink, 1); seg(g, m, h / 2 + 3, m + 3, h / 2, ink, 1);
            if (k === "twice") { bar(L, 0, 1); bar(L, 1, 1, Theme.soft(Theme.red, 0.7)); bar(L, 2, 0.6); bar(R, 0, 1); bar(R, 1, 0.6); return }
            if (k === "down") { bar(L, 0, 1, acc); for (let i = 1; i < n; i++) box(g, L, 5 + i * p + 1, W, p - 2, faint, 1); for (let i = 0; i < n; i++) bar(R, i, 1, acc); return }
            if (k === "like") { bar(L, 0, 1, acc); for (let i = 1; i < n; i++) box(g, L, 5 + i * p + 1, W, p - 2, faint, 1); for (let i = 0; i < n; i++) bar(R, i, [1, 0.6, 0.8][i], acc); return }
            for (let i = 0; i < n; i++) { bar(L, i, 0.42); box(g, L + W * 0.58, 5 + i * p + 1, W * 0.42, p - 2, acc); if (k === "commas") box(g, L + W * 0.48, 5 + (i + 1) * p - 4, 2, 4, ink); bar(R, i, 0.42); box(g, R + W * 0.58, 5 + i * p + 1, W * 0.42, p - 2, acc) }
            seg(g, Math.round(R + W / 2) + 0.5, 3, Math.round(R + W / 2) + 0.5, h - 3, ink, 1);
        },
        // ["freeze", row | column | both | none]
        freeze: (g, w, h, d) => { const bw = w - 14, bh = h - 10, x = 7, y = 5, k = d[1], c = 4, r = 4; if (k === "row" || k === "both") box(g, x, y, bw, bh / r, Theme.soft(hot, 0.55)); if (k === "column" || k === "both") box(g, x, y, bw / c, bh, Theme.soft(hot, 0.55)); for (let i = 0; i <= c; i++) seg(g, Math.round(x + bw * i / c) + 0.5, y, Math.round(x + bw * i / c) + 0.5, y + bh, faint, 1); for (let i = 0; i <= r; i++) seg(g, x, Math.round(y + bh * i / r) + 0.5, x + bw, Math.round(y + bh * i / r) + 0.5, faint, 1) },
        // ["photo", what is round it, gray]: a picture, in the theme's colors as everything that is only an example
        photo: (g, w, h, d) => {
            const k = d[1], low = k === "reflected", bh = low ? h * 0.56 : h - (k === "turned" ? 18 : 12), bw = Math.min(w - 14, (h - 12) * 1.45), x = (w - bw) / 2, y = 6 + (k === "turned" ? 3 : 0), gray = d[2] === true;
            const shade = (c, f) => gray ? Qt.rgba(f, f, f, 1) : c;
            g.save();
            if (k === "turned") { g.translate(w / 2, h / 2); g.rotate(-0.13); g.translate(-w / 2, -h / 2) }
            if (k === "shadow") { g.save(); g.shadowColor = "rgba(0,0,0,0.85)"; g.shadowBlur = 6; g.shadowOffsetX = 2; g.shadowOffsetY = 3; g.fillStyle = "#000"; g.fillRect(x, y, bw, bh); g.restore() }
            const scene = (y, bh) => {
                const s = g.createLinearGradient(0, y, 0, y + bh); s.addColorStop(0, shade(Qt.darker(Theme.primary, 2.6), 0.35)); s.addColorStop(1, shade(Theme.primary, 0.75)); g.fillStyle = s; g.fillRect(x, y, bw, bh);
                g.fillStyle = shade(Qt.lighter(Theme.primary, 1.25), 0.93); g.beginPath(); g.arc(x + bw * 0.72, y + bh * 0.32, Math.abs(bh) * 0.12, 0, 7); g.fill();
                g.fillStyle = shade(Qt.darker(Theme.green, 2.2), 0.25); g.beginPath(); g.moveTo(x, y + bh); g.lineTo(x + bw * 0.32, y + bh * 0.42); g.lineTo(x + bw * 0.55, y + bh * 0.76); g.lineTo(x + bw * 0.7, y + bh * 0.58); g.lineTo(x + bw, y + bh); g.closePath(); g.fill();
            };
            g.save(); g.beginPath();
            if (k === "rounded" || low) g.roundedRect(x, y, bw, bh, 7, 7); else if (k === "oval") g.ellipse(x, y, bw, bh); else g.rect(x, y, bw, bh);
            g.clip(); scene(y, bh);
            if (k === "softEdge" || k === "oval") for (let i = 0; i < 7; i++) { g.strokeStyle = Qt.rgba(0.12, 0.12, 0.12, 0.16); g.lineWidth = (i + 1) * 2; if (k === "oval") { g.beginPath(); g.ellipse(x, y, bw, bh); g.stroke() } else g.strokeRect(x, y, bw, bh) }
            g.restore();
            if (low) { const m = y + bh + 2, r = h - m - 4; g.save(); g.beginPath(); g.rect(x, m, bw, r); g.clip(); g.globalAlpha = 0.35; scene(m + bh, -bh); g.restore() }
            const frame = (c, t) => { g.strokeStyle = c; g.lineWidth = t; g.strokeRect(x, y, bw, bh) };
            if (k === "simpleFrame") box(g, x - 1, y - 1, bw + 2, bh + 2, Theme.textPrimary, 1);
            if (k === "thickFrame" || k === "turned") frame(Theme.textPrimary, 3.5);
            if (k === "blackFrame") { frame(Theme.textFaint, 5); frame("#000", 3.5) }
            if (k === "metal") { const m = g.createLinearGradient(x, y, x + bw, y + bh); m.addColorStop(0, Theme.textPrimary); m.addColorStop(0.5, Theme.textFaint); m.addColorStop(1, Theme.textPrimary); frame(m, 4); box(g, x + 2, y + 2, bw - 4, bh - 4, "#000", 1) }
            if (k === "raised") { g.lineWidth = 3; g.strokeStyle = Qt.rgba(1, 1, 1, 0.6); g.beginPath(); g.moveTo(x + 1, y + bh - 1); g.lineTo(x + 1, y + 1); g.lineTo(x + bw - 1, y + 1); g.stroke(); g.strokeStyle = Qt.rgba(0, 0, 0, 0.6); g.beginPath(); g.moveTo(x + bw - 1, y + 1); g.lineTo(x + bw - 1, y + bh - 1); g.lineTo(x + 1, y + bh - 1); g.stroke() }
            g.restore();
        },
        // ["legend", none | top | right | bottom | left]
        legend: (g, w, h, d) => { const k = d[1], x = 6, y = 5, W = w - 12, H = h - 10, s = 7; let r = [x, y, W, H]; if (k === "top") r = [x, y + s, W, H - s]; if (k === "bottom") r = [x, y, W, H - s]; if (k === "left") r = [x + s * 1.6, y, W - s * 1.6, H]; if (k === "right") r = [x, y, W - s * 1.6, H]; box(g, r[0], r[1], r[2], r[3], faint, 1); [0.5, 0.8, 0.6].forEach((v, i) => box(g, r[0] + 4 + i * (r[2] - 8) / 3, r[1] + r[3] - 2 - (r[3] - 5) * v, (r[2] - 8) / 3 - 2, (r[3] - 5) * v, ink)); if (k === "top" || k === "bottom") for (let i = 0; i < 2; i++) box(g, w / 2 - 12 + i * 14, k === "top" ? y + 1 : y + H - 3, 10, 3, hot); if (k === "left" || k === "right") for (let i = 0; i < 2; i++) box(g, k === "left" ? x : x + W - 7, h / 2 - 5 + i * 7, 7, 3, hot) },
        // ["slide", w / h]: the shape of a slide
        slide: (g, w, h, d) => { let bh = h - 10, bw = bh * d[1]; if (bw > w - 10) { bw = w - 10; bh = bw / d[1] } const x = (w - bw) / 2, y = (h - bh) / 2; box(g, x, y, bw, bh, Theme.soft(Theme.textPrimary, 0.09)); box(g, x, y, bw, bh, ink, 1); box(g, x + bw * 0.12, y + bh * 0.2, bw * 0.5, 2.5, hot); words(g, x + bw * 0.12, y + bh * 0.4, bw * 0.76, bh * 0.42, 3, faint) }
    })
}
