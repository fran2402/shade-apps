import QtQuick
import Shade
import ShadeOffice

// The film from left to right, its tracks over each other. The tools say what dragging a clip does;
// a drag shows where it leads and becomes one step of the engine when let go.
Item {
    id: tl
    required property var app
    readonly property var seq: app.seq
    readonly property var tools: [
        { name: "select", key: "V", icon: "cursor", tip: "select and move clips, or trim their edges. Ctrl: ripple. Alt: duplicate" },
        { name: "forward", key: "A", icon: "arrow-line-right", tip: "select track forward" },
        { name: "ripple", key: "B", icon: "arrows-in-line-horizontal", tip: "ripple edit" },
        { name: "roll", key: "N", icon: "arrows-horizontal", tip: "rolling edit" },
        { name: "rate", key: "R", icon: "gauge", tip: "rate stretch" },
        { name: "razor", key: "C", icon: "scissors", tip: "razor. Shift: cut all tracks" },
        { name: "slip", key: "Y", icon: "swap", tip: "slip clip" },
        { name: "slide", key: "U", icon: "arrows-out-line-horizontal", tip: "slide clip" },
        { name: "pen", key: "P", icon: "pen-nib", tip: "pen: add volume keyframes" }]
    readonly property string tool: app.tool

    // ── what is where
    property real zoom: 60                  // pixels a second
    property real west: 0                   // the time at the left edge
    readonly property real perPx: app.second / zoom
    readonly property real headW: Theme.px(176)
    readonly property real metersW: Theme.px(34)
    readonly property real lanesW: Math.max(1, lanes.width)
    readonly property real end: seq ? seq.end : 0
    function xOf(t) { return (t - west) / perPx }
    function timeAt(x) { return west + x * perPx }
    function frameAt(x) { return Math.max(0, app.snapFrame(timeAt(x))) }
    function scrollTo(t) { west = Math.max(0, Math.min(Math.max(0, end - lanesW * perPx * 0.4), t)) }
    function fit() { if (!lanes.width) return; zoom = end > 0 ? Math.max(0.02, Math.min(400, (lanes.width - Theme.px(48)) / (end / app.second))) : 24; west = 0 }
    function zoomAt(k, x) { const t = timeAt(x); zoom = Math.max(0.02, Math.min(app.second / app.fd * 40, zoom * k)); west = Math.max(0, t - x * perPx) }
    function zoomBy(k) { const x = xOf(app.now); zoomAt(k, x >= 0 && x <= lanesW ? x : lanesW / 2) }
    property bool fitted: false
    onSeqChanged: { if (!fitted && seq && seq.end > 0 && lanes.width) { fitted = true; fit() } again.restart() }
    readonly property string which: seq ? String(seq.id) : ""
    property var places: ({})               // where each sequence was looked at
    property string shown_: ""
    onWhichChanged: {
        if (shown_.length) places[shown_] = [zoom, west];
        shown_ = which;
        if (places[which]) { zoom = places[which][0]; west = places[which][1] } else { fitted = false; Qt.callLater(() => { if (tl.end > 0) { tl.fitted = true; tl.fit() } }) }
    }

    property var tall: ({})
    property real tallVideo: Store.number("film/tallVideo", 62)
    property real tallAudio: Store.number("film/tallAudio", 54)
    function setTall(row, h) { const n = Object.assign({}, tall); n[row.t.id] = Math.max(Theme.px(24), Math.min(Theme.px(220), h)); tall = n }
    readonly property real capH: Theme.px(26)
    readonly property var rows: {
        if (!seq) return [];
        const out = [];
        let y = 0;
        for (const t of seq.captions) { out.push({ kind: "captions", t: t, y: y, h: capH }); y += capH + 2 }
        for (let i = seq.video.length - 1; i >= 0; i--) { const t = seq.video[i], h = tall[t.id] || Theme.px(tallVideo); out.push({ kind: "video", t: t, n: i, y: y, h: h }); y += h + 2 }
        y += Theme.px(5);
        for (let i = 0; i < seq.audio.length; i++) { const t = seq.audio[i], h = tall[t.id] || Theme.px(tallAudio); out.push({ kind: "audio", t: t, n: i, y: y, h: h }); y += h + 2 }
        return out;
    }
    readonly property real allH: rows.length ? rows[rows.length - 1].y + rows[rows.length - 1].h : 0
    property real down: 0                   // scrolled down by
    readonly property real maxDown: Math.max(0, allH - lanes.height + Theme.px(8))
    onMaxDownChanged: down = Math.min(down, maxDown)
    readonly property var chosen: new Set(Array.from(app.sel.clips))
    readonly property var chosenFades: new Set(Array.from(app.sel.fades))
    readonly property var chosenCaptions: new Set(Array.from(app.sel.captions))
    readonly property var allClips: { const l = []; for (const r of rows) if (r.kind !== "captions") for (const c of r.t.clips) l.push({ c: c, r: r }); return l }

    // playing takes the view along, a page at a time
    readonly property real now: app.now
    onNowChanged: if (app.playing && !field.pressed) { const x = xOf(now); if (x > lanesW - Theme.px(20) || x < 0) west = Math.max(0, now - lanesW * perPx * 0.08) }

    // ── levels: a volume line's height, a meter's
    function levelY(db, h) { const f = db <= -60 ? 0 : db > 0 ? 0.7 + 0.3 * Math.min(1, db / 15) : 0.7 * Math.pow(10, db / 40); return (h - 6) * (1 - f) + 3 }
    function levelAt(y, h) { const f = Math.max(0, Math.min(1, 1 - (y - 3) / (h - 6))); return f <= 0.02 ? -90 : f > 0.7 ? (f - 0.7) / 0.3 * 15 : Math.max(-60, 40 * Math.log10(f / 0.7)) }
    function meterOf(v) { return v <= 0.001 ? 0 : Math.max(0, Math.min(1, 1 + 20 * Math.log10(v) / 60)) }
    function dbText(v) { return v <= -60 ? "−∞ dB" : (v > 0 ? "+" : "") + v.toFixed(1) + " dB" }

    // ── what is under the mouse
    // a track's color: the one chosen for it, else its turn
    function inkOf(r) { return r.t && r.t.color ? app.tone(r.t.color) : app.trackInk(r.kind, r.n + 1) }
    function rowAt(y) { const v = y + down; for (const r of rows) if (v >= r.y && v < r.y + r.h + 2) return r; return null }
    function hit(x, y) {
        const r = rowAt(y);
        if (!r) return { r: null };
        const t = timeAt(x), near = Theme.px(6) * perPx, v = y + down - r.y;
        if (r.kind === "captions") {
            for (const k of r.t.items) if (t >= k.s - near / 2 && t < k.s + k.d + near / 2) return { r: r, cap: k, edge: k.d > near * 3 && Math.abs(t - k.s) < near ? "in" : k.d > near * 3 && Math.abs(t - k.s - k.d) < near ? "out" : "" };
            return { r: r };
        }
        for (const f of r.t.fades) if (t >= f.s - near / 2 && t < f.s + f.d + near / 2 && (r.h < Theme.px(34) ? v < Theme.px(20) : v > Theme.px(16) && v < Theme.px(33))) return { r: r, fade: f, edge: Math.abs(t - f.s) < near * 0.7 ? "in" : Math.abs(t - f.s - f.d) < near * 0.7 ? "out" : "" };
        let best = null, far = near;
        const cs = r.t.clips;
        for (const c of cs) {
            if (c.s > t + near) break;
            if (c.s + c.d < t - near) continue;
            const reach = Math.min(near, c.d / 3), inside = t >= c.s && t < c.s + c.d;
            for (const e of [["in", Math.abs(t - c.s)], ["out", Math.abs(t - c.s - c.d)]]) if (e[1] < (inside ? reach : near) && e[1] - (inside ? 0.01 * near : 0) < far) { far = e[1]; best = { r: r, c: c, edge: e[0] } }
            if (inside && (!best || best.c !== c && far > reach)) best = { r: r, c: c, edge: "" };
        }
        if (!best) return { r: r };
        // the line of its volume
        const c = best.c, top = r.h >= Theme.px(34) ? Theme.px(16) : r.h;
        if (r.kind === "audio" && c.vol && r.h > top + Theme.px(8) && !best.edge.length && v > top) {
            const h = r.h - top, sp = Math.abs(c.speed || 1), mt = c.rev ? c["in"] + (c.s + c.d - t) * sp : c["in"] + (t - c.s) * sp;
            for (const q of c.vol.keys) if (Math.abs(q[0] - mt) / sp < near && Math.abs(levelY(q[1], h) - (v - top)) < Theme.px(7)) { best.key = q; return best }
            if (Math.abs(levelY(levelOf(c, mt), h) - (v - top)) < Theme.px(4)) best.line = true;
        }
        return best;
    }
    function levelOf(c, mt) {
        const k = c.vol.keys;
        if (!k.length) return c.vol.db;
        if (mt <= k[0][0]) return k[0][1];
        for (let i = 1; i < k.length; i++) if (mt < k[i][0]) return k[i - 1][1] + (k[i][1] - k[i - 1][1]) * (mt - k[i - 1][0]) / (k[i][0] - k[i - 1][0]);
        return k[k.length - 1][1];
    }
    function draggedLevel(c) { return mode === "level" && g.ids.has(c.id) ? Math.max(-90, Math.min(15, c.vol.db + dy)) : c.vol.db }
    function draggedKeys(c) {
        if (mode === "key" && g.c.id === c.id) return c.vol.keys.map(q => q[0] === g.key[0] ? [g.to, g.db] : q);
        if (mode === "level" && g.ids.has(c.id)) return c.vol.keys.map(q => [q[0], Math.max(-90, Math.min(15, q[1] + dy))]);
        return c.vol.keys;
    }

    // ── snapping: to the cuts, the playhead, markers, in and out
    property real snapped: -1
    function points(without) {
        const l = [0, app.now];
        for (const x of allClips) if (!without || !without.has(x.c.id)) l.push(x.c.s, x.c.s + x.c.d);
        for (const c of seq.captions) for (const k of c.items) l.push(k.s, k.s + k.d);
        for (const m of seq.markers) { l.push(m.s); if (m.d) l.push(m.s + m.d) }
        if (seq["in"] !== null) l.push(seq["in"]);
        if (seq.out !== null) l.push(seq.out + app.fd);
        return l;
    }
    // how far `ends` have to go so that one of them lies on something
    function pull(ends, pts, off) {
        snapped = -1;
        if (!app.switches.snap || off) return 0;
        let best = Theme.px(8) * perPx, by = 0;
        for (const e of ends) for (const p of pts) if (Math.abs(p - e) < best) { best = Math.abs(p - e); by = p - e; snapped = p }
        return by;
    }

    // ── a drag
    property string mode: ""
    property var g: ({})                    // what it began with
    property real dt: 0                     // so far, in ticks
    property real dy: 0                     // in decibels, for a level
    property int shift: 0                   // tracks up or down
    property bool copying: false
    property bool inserting: false
    property bool sent: false               // let go: what is drawn stays until the engine has done it
    function clear() { app.slipping = null; mode = ""; dt = 0; dy = 0; shift = 0; snapped = -1; copying = false; inserting = false; sent = false }
    function send(id, params) { sent = true; app.engine.ask("run", { id: id, params: params }, (v, e) => { tl.clear(); if (e.length) app.say(app.plain(e), "warn") }) }
    function edgeLimits(c, edge, ripple) {
        const sp = Math.abs(c.speed || 1), free = !c.len || c.kind === "still" || c.kind === "title" || c.kind === "adjustment" || c.kind === "generated";
        const head = free ? 1e18 : c["in"] / sp, tail = free ? 1e18 : Math.max(0, (c.len - c["in"]) / sp - c.d), one = c.d - app.fd;
        return edge === "in" ? [-Math.min(head, ripple ? 1e18 : c.s), one] : [-one, tail];
    }
    function clamp(v, l) { return Math.max(l[0], Math.min(l[1], v)) }
    // where a clip is while it is dragged: [start, length] or null for as it is
    function moved(c, r) {
        if (!mode.length) return null;
        if (mode === "trim" || mode === "rate") {
            const on = g.c.id === c.id || g.linked.has(c.id);
            if (g.ripple) {
                if (on) return g.edge === "in" ? [c.s, c.d - dt] : [c.s, c.d + dt];
                const by = g.edge === "in" ? -dt : dt;
                return (g.r === r || r.t.sync) && c.s >= g.at ? [c.s + by, c.d] : null;
            }
            return on ? (g.edge === "in" ? [c.s + dt, c.d - dt] : [c.s, c.d + dt]) : null;
        }
        if (mode === "roll") return g.left && c.id === g.left.id ? [c.s, c.d + dt] : g.right && c.id === g.right.id ? [c.s + dt, c.d - dt] : null;
        if (mode === "slide") { if (c.id === g.c.id) return [c.s + dt, c.d]; if (g.before && c.id === g.before.id) return [c.s, c.d + dt]; if (g.after && c.id === g.after.id) return [c.s + dt, c.d - dt] }
        return null;
    }
    readonly property string told: {
        if (!mode.length) return "";
        const sign = (v) => (v >= 0 ? "+" : "−") + app.long(Math.abs(v));
        if (mode === "level") return dbText(Math.max(-90, Math.min(15, g.db + dy)));
        if (mode === "key") return dbText(g.db);
        if (mode === "rate") return Math.round(Math.abs(g.c.speed || 1) * g.c.d / Math.max(1, g.c.d + (g.edge === "in" ? -dt : dt)) * 1000) / 10 + "%";
        if (mode === "trim") return sign(dt) + "   " + app.long(g.c.d + (g.edge === "in" ? -dt : dt));
        if (/^(move|roll|slip|slide|cap|captrim|fade)$/.test(mode)) return sign(dt) + (copying ? "   copy" : "") + (inserting ? "   insert" : "");
        return "";
    }

    function press(e, x, y) {
        const h = hit(x, y), a = app, t = timeAt(x);
        const mod = e.modifiers, ctrl = mod & Qt.ControlModifier, shift_ = mod & Qt.ShiftModifier, alt = mod & Qt.AltModifier;
        g = { x: x, y: y, h: h, r: h.r, c: h.c, edge: h.edge, t: t, live: false };
        if (!h.r) { mode = "box"; return }
        if (h.r.kind === "captions") {
            if (h.cap) { if (!chosenCaptions.has(h.cap.id)) a.run("captions.select", { captions: [h.cap.id], add: !!shift_ }); mode = h.edge ? "captrim" : "cap"; g.cap = h.cap; g.pts = points(); return }
            mode = "box"; return;
        }
        if (h.fade) { a.run("timeline.select", { clips: [], transitions: [h.fade.id], add: !!shift_ }); a.page = "clip"; mode = "fade"; g.f = h.fade; return }
        if (tool === "razor") { if (h.c || shift_) { const at = razorAt(x); a.run("timeline.razor", shift_ ? { time: at } : { time: at, clip: h.c.id }) } return }
        if (tool === "forward") { a.run("timeline.select", { clips: allClips.filter(q => q.c.s + q.c.d > t && (!shift_ || q.r === h.r)).map(q => q.c.id), linked: false }); return }
        if (!h.c) { mode = "box"; return }
        if (h.r.t.locked) { a.say(h.r.t.tag + " is locked", "info"); return }
        const c = h.c;
        if ((h.key || h.line) && (tool === "select" || tool === "pen")) {
            const at = a.snapFrame(t);
            if (h.key && alt) { a.run("effects.deleteKeyframe", { clip: c.id, effect: "volume", param: "level", mediaTime: h.key[0] }); return }
            if (h.key) { mode = "key"; g.key = h.key; g.to = h.key[0]; g.db = h.key[1]; return }
            if (tool === "pen" || ctrl) { a.run("effects.addKeyframe", { clip: c.id, effect: "volume", param: "level", time: at }); return }
            mode = "level"; g.db = levelOf(c, c["in"] + (t - c.s) * Math.abs(c.speed || 1));
            g.ids = new Set(chosen.has(c.id) ? allClips.filter(q => chosen.has(q.c.id) && q.c.vol).map(q => q.c.id) : [c.id]);
            return;
        }
        if (tool === "pen") return;
        const mates = a.switches.linked && !alt && c.link ? allClips.filter(q => q.c.link === c.link && q.c.id !== c.id).map(q => q.c) : [];
        g.linked = new Set(mates.filter(m => Math.abs((h.edge === "in" ? m.s - c.s : m.s + m.d - c.s - c.d)) < app.fd).map(m => m.id));
        const cs = Array.from(h.r.t.clips), i = cs.findIndex(k => k.id === c.id);
        const before = cs[i - 1] && Math.abs(cs[i - 1].s + cs[i - 1].d - c.s) < 1 ? cs[i - 1] : null, after = cs[i + 1] && Math.abs(cs[i + 1].s - c.s - c.d) < 1 ? cs[i + 1] : null;
        g.pts = points(new Set([c.id]));
        if (tool === "slip") { mode = "slip"; return }
        if (tool === "slide") { mode = "slide"; g.before = before; g.after = after; return }
        if (h.edge.length && tool === "roll" || h.edge.length && tool === "select" && ctrl && alt) { g.left = h.edge === "in" ? before : c; g.right = h.edge === "in" ? c : after; if (g.left && g.right) { mode = "roll"; return } }
        if (h.edge.length) { mode = tool === "rate" ? "rate" : "trim"; g.ripple = tool === "ripple" || tool === "select" && !!ctrl; g.at = c.s + c.d - 1; g.limits = tool === "rate" ? [h.edge === "in" ? -1e18 : -(c.d - a.fd), h.edge === "in" ? c.d - a.fd : 1e18] : edgeLimits(c, h.edge, g.ripple); return }
        // the clip itself
        if (shift_ || ctrl && !chosen.has(c.id)) { a.run("timeline.select", { clips: [c.id], toggle: true }); return }
        g.fresh = !chosen.has(c.id);
        if (g.fresh) a.run("timeline.select", alt ? { clips: [c.id], linked: false } : { clips: [c.id] });
        mode = "move";
    }
    function gather() {
        // the choice may have grown by what belongs together
        const l = allClips.filter(q => chosen.has(q.c.id));
        g.held = l.some(q => q.c.id === g.c.id) ? l : allClips.filter(q => q.c.id === g.c.id || g.linked.has(q.c.id));
        g.ids = new Set(g.held.map(q => q.c.id));
        g.pts = points(copying ? null : g.ids);
        g.first = Math.min.apply(null, g.held.map(q => q.c.s));
        g = Object.assign({}, g);
    }
    function drag(e, x, y) {
        if (!mode.length || sent) return;
        const raw = timeAt(x) - g.t, mod = e.modifiers, off = false;
        if (!g.live) { if (Math.hypot(x - g.x, y - g.y) < Theme.px(4)) return; g.live = true; if (mode === "move") gather(); if (mode === "box") { box.keep = mod & (Qt.ShiftModifier | Qt.ControlModifier) ? Array.from(chosen) : []; app.run("edit.deselectAll") } }
        const f = (v) => app.snapFrame(v);
        if (mode === "move") {
            copying = !!(mod & Qt.AltModifier); inserting = !!(mod & Qt.ControlModifier);
            let d = Math.max(-g.first, f(raw));
            d = f(d + pull([g.c.s + d, g.c.s + g.c.d + d], g.pts, off));
            dt = Math.max(-g.first, d);
            const r = rowAt(y);
            if (r && r.kind === g.r.kind) { const s = r.n - g.r.n, low = Math.min.apply(null, g.held.filter(q => q.r.kind === g.r.kind).map(q => q.r.n)); shift = Math.max(-low, s) }
            else if (!r && y + down < 0 && g.r.kind === "video") shift = seq.video.length - g.r.n;
            else if (y + down > allH && g.r.kind === "audio") shift = seq.audio.length - g.r.n;
        } else if (mode === "trim" || mode === "rate") {
            const at = g.edge === "in" ? g.c.s : g.c.s + g.c.d, d = f(raw);
            dt = clamp(f(d + pull([at + d], g.pts, off)), g.limits);
        } else if (mode === "roll") {
            const at = g.right.s, d = f(raw), a = edgeLimits(g.left, "out"), b = edgeLimits(g.right, "in", true);
            dt = clamp(f(d + pull([at + d], g.pts, off)), [Math.max(a[0], b[0]), Math.min(a[1], b[1])]);
        } else if (mode === "slip") {
            const c = g.c, sp = Math.abs(c.speed || 1);
            dt = clamp(f(raw), c.len ? [-((c.len - c["in"]) / sp - c.d), c["in"] / sp] : [0, 0]);
            app.slipping = { clip: c.id, delta: Math.round(-dt) };
        } else if (mode === "slide") {
            const a = g.before ? edgeLimits(g.before, "out") : [-g.c.s, 1e18], b = g.after ? edgeLimits(g.after, "in", true) : [-1e18, 1e18], d = f(raw);
            dt = clamp(f(d + pull([g.c.s + d, g.c.s + g.c.d + d], g.pts, off)), [Math.max(a[0], b[0]), Math.min(a[1], b[1])]);
        } else if (mode === "fade") dt = g.edge === "in" ? Math.min(g.f.d - app.fd, f(raw)) : g.edge === "out" ? Math.max(app.fd - g.f.d, f(raw)) : 0;
        else if (mode === "cap" || mode === "captrim") { const k = g.cap, d = f(raw), ends = mode === "cap" ? [k.s + d, k.s + k.d + d] : [(g.edge === "in" ? k.s : k.s + k.d) + d]; dt = Math.max(mode === "cap" || g.edge === "in" ? -k.s : app.fd - k.d, f(d + pull(ends, g.pts.filter(p => p !== k.s && p !== k.s + k.d), off))) }
        else if (mode === "level") { const h = g.r.h - Theme.px(16); dy = levelAt(Math.max(3, Math.min(h - 3, levelY(g.db, h) + y - g.y)), h) - g.db; if (Math.abs(g.db + dy) < 0.4) dy = -g.db }
        else if (mode === "key") {
            const c = g.c, h = g.r.h - Theme.px(16), sp = Math.abs(c.speed || 1) * (c.rev ? -1 : 1);
            let db = levelAt(Math.max(3, Math.min(h - 3, levelY(g.key[1], h) + y - g.y)), h);
            if (Math.abs(db) < 0.4) db = 0;
            g = Object.assign({}, g, { db: db, to: Math.max(c["in"], Math.min(c["in"] + c.d * Math.abs(sp), Math.round(g.key[0] + (mod & Qt.ShiftModifier ? 0 : f(raw) * sp)))) });
        }
        else if (mode === "box") { box.x1 = x; box.y1 = y + down; box.look() }
    }
    function release(e, x, y) {
        snapped = -1;
        if (!mode.length || sent) return;
        const a = app;
        if (!g.live) {
            const h = g.h;
            if (mode === "box") {
                const r = h.r;
                a.run("edit.deselectAll");
                if (r && r.kind !== "captions" && r.t.clips.some(c => c.s > g.t)) a.look("timeline.selectGap", { track: r.t.id, time: Math.round(g.t) });
            }
            else if (mode === "move" && !g.fresh && !(e.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) && chosen.size > 1) a.run("timeline.select", { clips: [g.c.id] });
            else if ((mode === "trim" || mode === "roll")) a.run("trim.selectEditPoint", { clip: g.c.id, edge: g.edge, kind: mode === "roll" ? "roll" : g.ripple ? "ripple" : "trim", add: !!(e.modifiers & Qt.ShiftModifier) });
            clear();
            return;
        }
        if (mode === "box") { clear(); return }
        const m = mode, c = g.c, d = Math.round(dt);
        if (m === "move") {
            if (!d && !shift) { clear(); return }
            const tr = (q) => { if (q.r.kind !== g.r.kind || !shift) return q.r.t.id; const n = q.r.n + shift, l = seq[g.r.kind]; return n < l.length ? l[n].id : "new" };
            send("timeline.move", { moves: g.held.map(q => ({ clip: q.c.id, track: tr(q), time: Math.max(0, Math.round(q.c.s + d)) })), insert: inserting, copy: copying, linked: false });
        }
        else if (m === "level") { if (!dy) { clear(); return } const l = []; for (const q of allClips) if (g.ids.has(q.c.id)) { if (q.c.vol.keys.length) for (const k of q.c.vol.keys) l.push({ clip: q.c.id, mediaTime: k[0], value: Math.max(-90, Math.min(15, k[1] + dy)) }); else l.push({ clip: q.c.id, value: Math.max(-90, Math.min(15, q.c.vol.db + dy)) }) } send("effects.setVolumes", { levels: l }) }
        else if (m === "key") send("effects.moveKeyframe", { clip: c.id, effect: "volume", param: "level", mediaTime: g.key[0], to: g.to, value: g.db });
        else if (!d) clear();
        else if (m === "trim") send("timeline.trim", { clip: c.id, edge: g.edge, mode: g.ripple ? "ripple" : "regular", delta: d, linked: !!a.switches.linked && !(e.modifiers & Qt.AltModifier) });
        else if (m === "rate") send("timeline.rateStretch", { clip: c.id, edge: g.edge, delta: d, linked: !!a.switches.linked && !(e.modifiers & Qt.AltModifier) });
        else if (m === "roll") send("timeline.roll", { left: g.left.id, right: g.right.id, delta: d, followLinks: !!a.switches.linked && !(e.modifiers & Qt.AltModifier) });
        else if (m === "slip") send("timeline.slip", { clip: c.id, delta: -d });
        else if (m === "slide") send("timeline.slide", { clip: c.id, delta: d });
        else if (m === "fade") { if (!g.edge.length) { clear(); return } send("sequence.setTransition", g.edge === "in" ? { transition: g.f.id, start: Math.round(g.f.s + d), duration: Math.round(g.f.d - d) } : { transition: g.f.id, start: Math.round(g.f.s), duration: Math.round(g.f.d + d) }) }
        else if (m === "cap") send("captions.move", { captions: chosenCaptions.size ? Array.from(chosenCaptions) : [g.cap.id], delta: d });
        else if (m === "captrim") send("captions.trim", { caption: g.cap.id, edge: g.edge, delta: d });
        else clear();
    }
    function razorAt(x) { const t = frameAt(x); return Math.round(app.snapFrame(t + (seq ? pull([t], points(), false) : 0))) }

    // ── something from elsewhere in the window let go here
    function spot(at) {
        const p = lanes.mapFromItem(tl, at.x, at.y), h = hit(p.x, p.y);
        let t = frameAt(p.x);
        t = Math.round(app.snapFrame(t + (seq ? pull([t], points(), false) : 0)));
        return { h: h, t: t, y: p.y };
    }
    function take(c, at) {
        const a = app;
        if (!seq) {
            if (c.kind === "files") a.bringIn(c.paths, null, (l) => a.run("file.newSequenceFromClip", { items: l }));
            else if (c.kind === "item") a.run("file.newSequenceFromClip", { items: c.ids });
            return;
        }
        const s = spot(at), h = s.h;
        snapped = -1;
        // the half that isn't aimed at anything never lands on what is there: the track of the same
        // number if it is free for as long, else the next that is, else a new one
        const free = (tracks, n) => {
            const end = c.kind === "item" && c.ids.length === 1 && c.d ? s.t + c.d : Infinity;
            const l = tracks.slice(n).concat(tracks.slice(0, n)).find(t => !t.locked && !Array.from(t.clips).some(k => k.s < end && k.s + k.d > s.t));
            return l ? l.id : "new";
        };
        const place = (ids) => {
            const p = { items: ids, time: s.t, insert: false };
            if (h.r && h.r.kind === "video") { p.track = h.r.t.id; p.audioTrack = free(Array.from(seq.audio), h.r.n) }
            else if (h.r && h.r.kind === "audio") { if (c.video === false) p.track = h.r.t.id; else { p.audioTrack = h.r.t.id; p.track = free(Array.from(seq.video), h.r.n) } } else if (s.y + down < 0 || !h.r && s.y + down < allH / 2) p.track = "new";
            a.run("timeline.place", p);
        };
        if (c.kind === "item") place(c.ids);
        else if (c.kind === "files") a.bringIn(c.paths, null, place);
        else if (c.kind === "template") a.run("graphics.template.apply", Object.assign({ template: c.id, time: s.t }, h.r && h.r.kind === "video" ? { track: h.r.n } : {}));
        else if (c.kind === "effect" || c.kind === "preset") {
            if (!h.c) { a.say("Drop the effect on a clip", "info"); return }
            const ids = chosen.has(h.c.id) ? Array.from(chosen) : [h.c.id];
            if (c.kind === "preset") a.run("presets.apply", { preset: c.id, clips: ids }); else a.run("effects.apply", { effect: c.id, clips: ids });
            if (!chosen.has(h.c.id)) a.run("timeline.select", { clips: [h.c.id] });
        }
        else if (c.kind === "fade") {
            if (!h.c) { a.say("Drop the transition on a cut or clip edge", "info"); return }
            const p = lanes.mapFromItem(tl, at.x, at.y), edge = h.edge.length ? h.edge : timeAt(p.x) < h.c.s + h.c.d / 2 ? "in" : "out";
            a.run(c.video ? "sequence.applyVideoTransition" : "sequence.applyAudioTransition", { clip: h.c.id, effect: c.id, edge: edge });
        }
    }
    readonly property var coming: {        // where what is carried would land
        const c = app.carry;
        if (!c || !seq || !/^(item|template|effect|preset|fade)$/.test(c.kind)) return null;
        const p = tl.mapFromItem(null, app.carryAt.x, app.carryAt.y);
        if (p.x < headW || p.y < lanes.y || p.x > tl.width - metersW || p.y > lanes.y + lanes.height) return null;
        const h = hit(p.x - headW, p.y - lanes.y);
        if (c.kind === "item" || c.kind === "template") {
            const r = h.r && h.r.kind !== "captions" ? h.r : null, v = r || rows.find(q => q.kind === "video");
            return { x: xOf(frameAt(p.x - headW)), w: Math.max(4, (c.d || app.second * 3) / perPx), y: r ? r.y : p.y - lanes.y + down < 0 ? -Theme.px(20) : v ? v.y : 0, h: r ? r.h : v ? v.h : Theme.px(40) };
        }
        if (!h.c) return null;
        const x = xOf(h.c.s), w = h.c.d / perPx;
        if (c.kind !== "fade") return { x: x, w: w, y: h.r.y, h: h.r.h };
        const e = h.edge.length ? h.edge : p.x - headW < x + w / 2 ? "in" : "out", fw = Math.min(w / 2, app.second / perPx);
        return { x: e === "in" ? x : x + w - fw, w: fw, y: h.r.y, h: h.r.h };
    }

    // ── what can be done, by the right button
    function menu(x, y) {
        const h = hit(x, y), a = app, at = (l) => a.menuAt(lanes, x, y, l), t = Math.round(frameAt(x));
        if (h.cap) {
            if (!chosenCaptions.has(h.cap.id)) a.run("captions.select", { captions: [h.cap.id] });
            const id = h.cap.id;
            at([{ text: "edit text", icon: "pencil-simple", run: () => a.rename(h.cap.text, (s) => a.run("captions.setText", { caption: id, text: s })) }, { text: "split at playhead", icon: "scissors", run: () => a.run("captions.split", { caption: id, time: t }) }, { text: "convert to title", icon: "text-t", run: () => a.run("graphics.upgradeCaption") }, { text: "duplicate", icon: "copy", run: () => a.run("captions.duplicate", { captions: [id], delta: h.cap.d }) }, null, { text: "delete", icon: "trash", key: "Del", run: () => a.run("edit.clear") }]);
            return;
        }
        if (h.fade) {
            const f = h.fade, vid = h.r.kind === "video";
            a.run("timeline.select", { clips: [], transitions: [f.id] });
            at([{ text: "transition settings", icon: "sliders-horizontal", run: () => { a.page = "clip"; a.showPanel = true } }, { text: "set duration…", icon: "clock", run: () => a.rename(a.long(f.d), (s) => { const v = a.readTime(s, 0, { fd: a.fd, base: seq.base, startFrame: 0 }); if (v > 0) a.run("sequence.setTransition", { transition: f.id, duration: Math.round(v) }) }) }, { text: "reverse", icon: "arrows-left-right", run: () => a.run("sequence.setTransition", { transition: f.id, reverse: !f.reverse }) }, { text: "replace transition…", icon: "magic-wand", run: () => { a.library = "effects"; a.showLibrary = true; Store.setValue("film/effects", vid ? "videoFade" : "audioFade") } }, null, { text: "delete", icon: "trash", key: "Del", run: () => a.run("edit.clear") }]);
            return;
        }
        if (h.c) {
            const c = h.c, vid = h.r.kind === "video", many = chosen.has(c.id) ? chosen.size : 1;
            if (!chosen.has(c.id)) a.run("timeline.select", { clips: [c.id] });
            const more = () => Qt.callLater(() => at([
                a.item("speed and duration…", "gauge", "clip.speedDuration", undefined, { run: () => a.fill("clip.speedDuration") }),
                vid ? a.item("freeze frame", "snowflake", "clip.frameHold", { clips: [c.id], time: t }) : undefined,
                vid ? a.item("insert freeze frame", "pause", "clip.insertFrameHoldSegment", { clip: c.id, time: t }) : undefined,
                vid ? a.item("scale to fill", "arrows-out", "clip.fillFrame") : undefined,
                vid ? a.item("scale to fit", "arrows-in", "clip.fitToFrame") : undefined,
                vid ? a.item("detect scene cuts…", "scissors", "clip.sceneEditDetection", undefined, { run: () => a.fill("clip.sceneEditDetection") }) : undefined,
                vid ? a.item("field options…", "rows", "clip.fieldOptions", undefined, { run: () => a.fill("clip.fieldOptions") }) : undefined,
                c.kind === "sequence" ? a.item("reveal in media", "crosshair", "sequence.revealNested") : undefined,
                !vid ? a.item("normalize audio", "speaker-high", "clip.audioGain", { mode: "normalizeMax", db: 0 }) : undefined,
                !vid ? a.item("audio gain…", "speaker-high", "clip.audioGain", undefined, { run: () => a.fill("clip.audioGain") }) : undefined,
                !vid ? a.item("remix duration…", "music-notes", "clip.remix.properties", undefined, { run: () => a.fill("clip.remix.properties") }) : undefined,
                c.cam ? a.item("flatten multicam", "squares-four", "clip.multicamFlatten") : undefined,
                null,
                a.item("replace from source monitor", "swap", "clip.replaceFromSource", undefined, { enabled: a.hasSource }),
                a.item("replace from source monitor, match frame", "swap", "clip.replaceFromSourceMatchFrame", undefined, { enabled: a.hasSource }),
                a.item("replace with selected media", "swap", "clip.replaceFromBin", undefined, { enabled: a.sel.items.length === 1, run: () => a.run("clip.replaceFromBin", { clips: Array.from(a.sel.clips), item: a.sel.items[0] }) }),
                a.item("synchronize by audio…", "arrows-in-line-horizontal", "clip.synchronize", undefined, { enabled: many > 1, run: () => a.fill("clip.synchronize", { method: "audio" }) }),
                a.item("paste attributes…", "=pastestyle", "edit.pasteAttributes", undefined, { run: () => a.fill("edit.pasteAttributes") }),
                a.item("remove attributes…", "eraser", "edit.removeAttributes", undefined, { run: () => a.fill("edit.removeAttributes") }),
                a.item("apply default transitions", "magic-wand", "trim.applyDefaultTransition"),
                a.item("reveal in media", "crosshair", "clip.revealInProject", { clip: c.id })]));
            const alike = () => Qt.callLater(() => at([
                { text: "all uses of this clip", icon: "film-strip", run: () => a.run("edit.selectAllMatching") },
                { text: "same label color", icon: "tag", run: () => tl.chooseInk(h.r, c) },
                { text: "all on track", icon: "rows", run: () => a.run("timeline.select", { clips: Array.from(h.r.t.clips).map(k => k.id), linked: false }) },
                { text: "all clips after this", icon: "arrow-line-right", run: () => a.run("timeline.select", { clips: tl.rows.filter(r => r.kind !== "captions").reduce((l, r) => l.concat(Array.from(r.t.clips).filter(k => k.s + k.d > t).map(k => k.id)), []), linked: false }) }]));
            at([a.item("cut", "scissors", "edit.cut"), a.item("copy", "copy", "edit.copy"), a.item("duplicate", "cards", "edit.duplicate"), a.item("delete", "trash", "edit.clear"), a.item("ripple delete", "arrows-in-line-horizontal", "edit.rippleDelete"), null,
                { text: "split at playhead", icon: "split-horizontal", run: () => a.run("timeline.razor", { time: t, clip: c.id }) },
                a.item(c.on === false ? "enable" : "disable", c.on === false ? "eye" : "eye-slash", "clip.enable"),
                a.item(c.link ? "unlink" : "join", "link", "clip.link"),
                a.item(c.group ? "ungroup" : "group", c.group ? "=ungroup" : "=group", c.group ? "clip.ungroup" : "clip.group", undefined, { enabled: !!c.group || many > 1 }),
                a.item("nest…", "stack", "clip.nest", undefined, { run: () => a.rename("Nested", (n) => a.run("clip.nest", { name: n })) }), null,
                { text: "rename", icon: "pencil-simple", run: () => a.rename(c.name, (n) => a.run("clip.rename", { clip: c.id, name: n })) },
                { text: "color label", icon: "tag", run: () => Qt.callLater(() => at(a.inkMenu("track color", (n) => a.run("edit.label", { label: n || (vid ? "Iris" : "Caribbean") }), c.color.slice(1), c.kind === "title").concat([null, { text: "another color…", icon: "palette", run: () => a.pickColor(tl, "", false, (v, last) => { if (last !== false) a.run("edit.label", { label: v }) }) }]))) },
                { text: "select similar…", icon: "=similar", run: alike }, { text: "more…", icon: "dots-three", run: more }]);
            return;
        }
        if (!seq) { at([{ text: "new sequence…", icon: "plus", run: () => a.fill("file.newSequence") }]); return }
        at([a.item("paste", "clipboard", "edit.paste"), a.item("paste insert", "clipboard", "edit.pasteInsert"),
            h.r && h.r.kind !== "captions" ? { text: "close gap", icon: "arrows-in-line-horizontal", run: () => a.run("sequence.closeGap", { track: h.r.t.id, time: t }) } : undefined, null,
            { text: "add video track", icon: "plus", run: () => a.run("sequence.addTracks", { video: 1 }) },
            { text: "add audio track", icon: "plus", run: () => a.run("sequence.addTracks", { video: 0, audio: 1 }) },
            { text: "add caption track…", icon: "subtitles", run: () => a.fill("captions.newTrack") }, null,
            { text: "add title at playhead", icon: "text-t", run: () => { a.seek(t); a.run("graphics.newText") } },
            { text: "zoom to fit", icon: "arrows-out-line-horizontal", key: "\\", run: () => tl.fit() }]);
    }
    // the clips that show the same color as this one
    function chooseInk(row, c) {
        const of = (r, k) => String(k.color ? app.tone(k.color) : inkOf(r)), want = of(row, c), l = [];
        for (const r of rows) if (r.kind !== "captions") for (const k of r.t.clips) if (of(r, k) === want) l.push(k.id);
        app.run("timeline.select", { clips: l, linked: false });
    }
    // picture and sound that begin or end apart
    function splitMarks(x, y) {
        const a = app, w = { target: "program" }, e = [["VideoIn", "set video in", "arrow-line-left"], ["VideoOut", "set video out", "arrow-line-right"], ["AudioIn", "set audio in", "arrow-line-left"], ["AudioOut", "set audio out", "arrow-line-right"]];
        a.menuAt(ruler, x, y, e.map(m => ({ text: m[1] + " at playhead", icon: m[2], run: () => a.run("markers.markSplit" + m[0], { target: "program", time: Math.round(frameAt(x)) }) })).concat([null], e.map(m => ({ text: "go to " + m[1], icon: "crosshair", run: () => a.run("markers.goToSplit" + m[0], w) }))));
    }
    // frames that are in the film more than once
    function twice(from) {
        const a = app;
        a.look("sequence.duplicateFrames", {}, (v) => {
            const by = {}; for (const r of rows) if (r.t.clips) for (const k of r.t.clips) by[k.id] = k;
            const l = Array.from(v || []).filter(d => by[d.clip]).slice(0, 24);
            if (!l.length) { a.say("No duplicate frames", "done"); return }
            a.menuAt(from, 0, from.height, l.map(d => ({ text: by[d.clip].name + "  " + a.tc(d.ranges[0].start), raw: true, icon: "film-strip", run: () => { a.run("timeline.select", { clips: [d.clip] }); a.seek(d.ranges[0].start) } })));
        });
    }
    function rulerMenu(x, y) {
        const a = app, t = Math.round(frameAt(x)), m = markerAt(x);
        if (m) { a.menuAt(ruler, x, y, [{ text: "edit", icon: "pencil-simple", run: () => { a.page = "markers"; a.showPanel = true; a.seek(m.s) } }, { text: "color", icon: "tag", run: () => Qt.callLater(() => a.menuAt(ruler, x, y, a.inkMenu("", (n) => a.run("markers.edit", { target: "program", marker: m.id, color: n }), m.colorName))) }, null, { text: "delete", icon: "trash", run: () => a.run("markers.delete", { target: "program", marker: m.id }) }]); return }
        a.menuAt(ruler, x, y, [{ text: "set in point", icon: "arrow-line-left", key: a.keyOf("markers.markIn"), run: () => a.run("markers.markIn", { target: "program", time: t }) }, { text: "set out point", icon: "arrow-line-right", key: a.keyOf("markers.markOut"), run: () => a.run("markers.markOut", { target: "program", time: t }) }, a.item("mark clip", "brackets-square", "markers.markClip"), a.item("mark selection", "brackets-square", "markers.markSelection", undefined, { enabled: a.sel.clips.length > 0 }), { text: "split in and out points…", icon: "split-vertical", run: () => Qt.callLater(() => tl.splitMarks(x, y)) },
            seq["in"] !== null ? a.item("clear in", "x", "markers.clearIn", { target: "program" }) : undefined, seq.out !== null ? a.item("clear out", "x", "markers.clearOut", { target: "program" }) : undefined, seq["in"] !== null && seq.out !== null ? a.item("clear in and out", "x", "markers.clearInOut", { target: "program" }) : undefined, null,
            { text: "add marker", icon: "bookmark-simple", key: a.keyOf("markers.add"), run: () => a.run("markers.add", { target: "program", time: t }) }, { text: "add marker with duration…", icon: "bookmark-simple", run: () => a.fill("markers.addRange", { time: t }) }, seq["in"] !== null && seq.out !== null ? a.item("add marker from in to out", "bookmark-simple", "markers.addRangeInOut") : undefined, { text: "add chapter marker…", icon: "book-open", run: () => a.rename("Chapter", (n) => a.run("markers.addChapter", { time: t, name: n })) }, a.item("delete all markers", "trash", "markers.clearAll", { target: "program" }), null,
            a.item("render in to out", "gauge", "sequence.renderEffectsInToOut"), a.item("delete previews from in to out", "trash", "sequence.deleteRenderFilesInToOut")]);
    }
    function markerAt(x) { if (!seq) return null; let b = null, far = Theme.px(6); for (const m of seq.markers) { const d = Math.abs(xOf(m.s) - x); if (d < far) { far = d; b = m } } return b }

    property var ahead: []                  // what is drawn already, what will stutter
    Timer { id: again; interval: 300; onTriggered: if (tl.seq && tl.visible) tl.app.look("sequence.renderBar", {}, (v) => tl.ahead = v && v.segments || []) }

    // ── the strip over it: tools, how it behaves, how close
    Item {
        id: strip
        width: parent.width; height: Theme.px(32)
        Row {
            spacing: Theme.px(1)
            Repeater { model: tl.tools; delegate: IconButton { required property var modelData; compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: modelData.icon; tip: modelData.tip + " (" + modelData.key + ")"; checked: tl.tool === modelData.name; onClicked: tl.app.tool = modelData.name } }
            Rectangle { width: 1; height: Theme.px(16); anchors.verticalCenter: parent.verticalCenter; color: Theme.line }
            Item { width: Theme.px(4); height: 1 }
            IconButton { compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: "magnet"; checked: tl.app.switches.snap === true; tip: tl.app.tipOf("snapping", "sequence.snap"); onClicked: tl.app.run("sequence.snap") }
            IconButton { compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: "link"; checked: tl.app.switches.linked === true; tip: "linked selection"; onClicked: tl.app.run("sequence.linkedSelection") }
            IconButton { compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: "split-horizontal"; enabled: tl.seq !== null; tip: tl.app.tipOf("split at playhead", "sequence.addEdit"); onClicked: tl.app.run("sequence.addEdit") }
            IconButton {
                id: how
                compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: "dots-three"; enabled: tl.seq !== null; tip: "timeline settings"
                onClicked: { const a = tl.app, w = a.switches, on = (t, v, id, p) => a.item(t, v ? "check" : "", id, p); a.menuAt(how, 0, height, [
                    on("selection follows playhead", w.follow, "sequence.selectionFollowsPlayhead"), on("insert sequences as nests", w.nests, "sequence.nestSequences"), on("show through edits", w.throughs, "sequence.showThroughEdits"), on("show duplicate frames", w.duplicates, "sequence.showDuplicateFrameMarkers"), on("show work area", w.workBar, "sequence.workAreaBar", { show: !w.workBar }), null,
                    { text: "find duplicate frames…", icon: "copy", run: () => Qt.callLater(() => tl.twice(how)) },
                    a.item("split all tracks", "split-horizontal", "sequence.addEditAllTracks"), a.item("lift in to out", "minus", "sequence.lift"), a.item("extract in to out", "arrows-in-line-horizontal", "sequence.extract"), null,
                    w.workBar ? a.item("set work area start", "arrow-line-left", "sequence.setWorkAreaIn") : undefined, w.workBar ? a.item("set work area end", "arrow-line-right", "sequence.setWorkAreaOut") : undefined,
                    a.item("render selection", "gauge", "sequence.renderSelection"), a.item("delete previews", "trash", "sequence.deleteRenderFiles")]) }
            }
            IconButton { compact: true; width: Theme.px(32); height: Theme.px(28); iconSize: Theme.px(16); icon: "bookmark-simple"; enabled: tl.seq !== null; tip: "add marker (M)"; onClicked: tl.app.run("markers.add", { target: "program" }) }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
            height: Theme.px(28)
            spacing: Theme.px(2)
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "magnifying-glass-minus"; tip: "zoom out (-)"; onClicked: tl.zoomBy(1 / 1.4) }
            Slide {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(130); trackH: Theme.px(14); bare: true
                from: 0; to: 100; step: 0.1; discrete: false; format: () => ""
                readonly property real lo: Math.log(0.05)
                readonly property real hi: Math.log(tl.app.second / tl.app.fd * 40)
                Binding on value { value: (Math.log(tl.zoom) - Math.log(0.05)) / (Math.log(tl.app.second / tl.app.fd * 40) - Math.log(0.05)) * 100 }
                onMoved: (v) => tl.zoomBy(Math.exp(lo + (hi - lo) * v / 100) / tl.zoom)
            }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "magnifying-glass-plus"; tip: "zoom in (=)"; onClicked: tl.zoomBy(1.4) }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "arrows-out-line-horizontal"; tip: "zoom to fit (\\)"; onClicked: tl.fit() }
        }
    }

    Rectangle {
        id: board
        anchors.fill: parent; anchors.topMargin: strip.height; anchors.rightMargin: tl.metersW
        radius: Theme.rounding
        color: Qt.rgba(0, 0, 0, 0.24)
        border.width: 1; border.color: Theme.hair
    }

    // ── the ruler
    Item {
        id: ruler
        x: tl.headW; y: strip.height
        width: board.width - tl.headW; height: Theme.px(28)
        clip: true
        readonly property real step: {      // ticks between two times written
            const f = tl.app.fd, base = tl.seq ? tl.seq.base : 25, want = Theme.px(96) * tl.perPx;
            for (const n of [1, 2, 5, 10]) if (n < base && n * f >= want) return n * f;
            for (const s of [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200]) if (s * base * f >= want) return s * base * f;
            return 14400 * base * f;
        }
        readonly property int first: Math.floor(tl.west / step)
        Repeater {
            model: Math.ceil(ruler.width / Math.max(1, ruler.step / tl.perPx)) + 2
            delegate: Item {
                required property int index
                readonly property real t: (ruler.first + index) * ruler.step
                x: Math.round(tl.xOf(t)); height: ruler.height
                Rectangle { y: parent.height - Theme.px(9); width: 1; height: Theme.px(9); color: Theme.tick }
                Txt { x: Theme.px(4); y: Theme.px(3); text: tl.app.tc(parent.t); font.pixelSize: Theme.fsMicro; color: Theme.textMuted }
                Repeater { model: 4; delegate: Rectangle { required property int index; x: Math.round((index + 1) * ruler.step / tl.perPx / 5); y: ruler.height - Theme.px(4); width: 1; height: Theme.px(4); color: Theme.line } }
            }
        }
        // between in and out
        Rectangle {
            visible: tl.seq !== null && (tl.seq["in"] !== null || tl.seq.out !== null)
            readonly property real a: ruler.inX; readonly property real b: ruler.outX
            x: a; width: Math.max(2, b - a); height: parent.height
            color: Theme.soft(Theme.primary, 0.16)
            Rectangle { visible: tl.seq !== null && tl.seq["in"] !== null; width: Theme.px(2); height: parent.height; color: Theme.primary }
            Rectangle { visible: tl.seq !== null && tl.seq.out !== null; anchors.right: parent.right; width: Theme.px(2); height: parent.height; color: Theme.primary }
        }
        property string held: ""
        property var heldMarker: null
        property real heldAt: 0
        readonly property real inX: tl.seq ? tl.xOf(held === "in" ? heldAt : tl.seq["in"] !== null ? tl.seq["in"] : 0) : 0
        readonly property real outX: tl.seq ? tl.xOf(held === "out" ? heldAt : tl.seq.out !== null ? tl.seq.out + tl.app.fd : tl.end) : 0
        // drawn already, or not yet
        Repeater { model: tl.ahead; delegate: Rectangle { required property var modelData; x: tl.xOf(modelData.start); width: (modelData.end - modelData.start) / tl.perPx; y: ruler.height - Theme.px(2); height: Theme.px(2); color: modelData.state === "green" ? Theme.green : modelData.state === "red" ? Theme.red : Theme.yellow; opacity: 0.8 } }
        Repeater {
            model: tl.seq ? tl.seq.markers.length : 0
            delegate: Item {
                required property int index
                readonly property var m: tl.seq && tl.seq.markers[index] || ({ s: 0, d: 0, color: "", name: "", id: 0 })
                readonly property real at: ruler.heldMarker && ruler.heldMarker.id === m.id ? ruler.heldAt : m.s
                x: tl.xOf(at)
                Rectangle { visible: parent.m.d > 0; y: Theme.px(15); width: parent.m.d / tl.perPx; height: Theme.px(9); color: Theme.soft(tl.app.tone(parent.m.color), 0.4) }
                Icon { x: -width / 2; y: Theme.px(12); name: "bookmark-simple"; size: Theme.px(13); color: tl.app.tone(parent.m.color) }
                Txt { visible: parent.m.name.length > 0 && tl.zoom > 4; x: Theme.px(8); y: Theme.px(13); text: parent.m.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsMicro; color: Theme.textBody; elide: Text.ElideRight; width: Math.min(implicitWidth, Theme.px(110)) }
            }
        }
        MouseArea {
            id: rm
            anchors.fill: parent
            enabled: tl.seq !== null
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            readonly property string over: { if (!containsMouse || !tl.seq) return ""; const n = Theme.px(5); return tl.markerAt(mouseX) && mouseY > Theme.px(10) ? "marker" : tl.seq["in"] !== null && Math.abs(mouseX - ruler.inX) < n ? "in" : tl.seq.out !== null && Math.abs(mouseX - ruler.outX) < n ? "out" : "" }
            cursorShape: ruler.held === "in" || ruler.held === "out" || over === "in" || over === "out" ? Qt.SplitHCursor : over === "marker" ? Qt.PointingHandCursor : Qt.ArrowCursor
            function at(x, own) { const t = tl.frameAt(x); return own ? Math.max(0, tl.app.snapFrame(t + tl.pull([t], tl.points().filter(p => p !== own), false))) : t }
            property bool moved: false
            onPressed: (e) => {
                tl.app.back(true);
                moved = false;
                if (e.button === Qt.RightButton) { tl.rulerMenu(e.x, e.y); return }
                const o = over;
                if (o === "marker") { ruler.heldMarker = tl.markerAt(e.x); ruler.heldAt = ruler.heldMarker.s; ruler.held = "marker" }
                else if (o.length) { ruler.held = o; ruler.heldAt = o === "in" ? tl.seq["in"] : tl.seq.out + tl.app.fd }
                else { ruler.held = "time"; if (tl.app.playing) tl.app.stop(); tl.app.seek(at(e.x)) }
            }
            onPositionChanged: (e) => { if (!pressed || !ruler.held.length) return; moved = true; if (ruler.held === "time") { tl.app.seek(at(Math.max(0, e.x))); if (e.x > width) tl.scrollTo(tl.west + (e.x - width) * tl.perPx * 0.3); else if (e.x < 0) tl.scrollTo(tl.west + e.x * tl.perPx * 0.3) } else ruler.heldAt = at(e.x, 1) }
            onReleased: {
                const h = ruler.held, t = Math.round(ruler.heldAt), a = tl.app;
                tl.snapped = -1;
                const done = () => { ruler.held = ""; ruler.heldMarker = null };
                if (h === "marker" && !moved) { a.seek(ruler.heldMarker.s); a.page = "markers"; done() }
                else if (h === "marker") a.run("markers.edit", { target: "program", marker: ruler.heldMarker.id, time: t }, done);
                else if (h === "in" && moved) a.run("markers.markIn", { target: "program", time: t }, done);
                else if (h === "out" && moved) a.run("markers.markOut", { target: "program", time: Math.round(t - a.fd) }, done);
                else done();
            }
            onWheel: (w) => field.wheeled(w)
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hair }
    }

    // ── the beginnings of the tracks
    Item {
        id: heads
        y: lanes.y; width: tl.headW; height: lanes.height
        clip: true
        Repeater { model: tl.rows.length; delegate: TrackHead { required property int index; app: tl.app; line: tl; row: tl.rows[index] || ({ kind: "video", t: null, y: 0, h: 0 }); y: row.y - tl.down; width: tl.headW; height: row.h } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; onWheel: (w) => tl.down = Math.max(0, Math.min(tl.maxDown, tl.down - w.angleDelta.y / 2)) }
    }
    Rectangle { x: tl.headW - 1; y: board.y + 1; width: 1; height: board.height - 2; color: Theme.hair }

    // ── the tracks
    Item {
        id: lanes
        x: tl.headW; y: ruler.y + ruler.height
        width: board.width - tl.headW - 1; height: Math.max(0, board.height - ruler.height - bottom.height)
        clip: true
        onWidthChanged: if (!tl.fitted && tl.end > 0 && width > 10) { tl.fitted = true; tl.fit() }
        Repeater {
            model: tl.rows.length
            delegate: Item {
                id: lane
                required property int index
                readonly property var r: tl.rows[index] || ({ kind: "video", t: ({ id: 0, clips: [], fades: [], items: [] }), y: 0, h: 0 })
                readonly property bool cap: r.kind === "captions"
                y: r.y - tl.down; width: lanes.width; height: r.h
                Rectangle { anchors.fill: parent; color: lane.r.t.target ? Theme.soft(Theme.textPrimary, 0.045) : Theme.soft(Theme.textPrimary, 0.022) }
                Repeater {
                    model: lane.cap ? 0 : lane.r.t.clips.length
                    delegate: Loader {
                        id: slot
                        required property int index
                        readonly property var k: lane.r.t.clips[index] || ({ id: 0, s: 0, d: 0 })
                        readonly property var m: tl.mode.length ? tl.moved(k, lane.r) : null
                        readonly property real s: m ? m[0] : k.s
                        readonly property real d: m ? m[1] : k.d
                        x: tl.xOf(s); width: Math.max(2, d / tl.perPx); height: lane.height
                        visible: active
                        active: x < lanes.width && x + width > 0
                        opacity: tl.mode === "move" && tl.g.live && !tl.copying && tl.g.ids && tl.g.ids.has(k.id) ? 0.3 : 1
                        sourceComponent: Clip {
                            app: tl.app; line: tl; row: lane.r
                            k: {
                                // while it is trimmed or slipped its frames go with it
                                if (!tl.mode.length || !slot.m && tl.mode !== "slip") return slot.k;
                                const c = slot.k, sp = Math.abs(c.speed || 1);
                                if (tl.mode === "slip") return c.id === tl.g.c.id ? Object.assign({}, c, { "in": c["in"] - tl.dt * sp }) : c;
                                const head = tl.mode === "rate" ? 0 : tl.mode === "trim" && tl.g.edge === "in" && slot.d !== c.d ? tl.dt : tl.mode === "roll" && tl.g.right.id === c.id || tl.mode === "slide" && tl.g.after && tl.g.after.id === c.id ? tl.dt : 0;
                                return Object.assign({}, c, { s: slot.s, d: slot.d, "in": c["in"] + head * sp, speed: tl.mode === "rate" && slot.d !== c.d ? sp * c.d / slot.d : c.speed });
                            }
                            x: 0; width: slot.width; height: slot.height
                            lx: slot.x
                            video: lane.r.kind === "video"
                            on: tl.chosen.has(slot.k.id)
                        }
                    }
                }
                Repeater {
                    model: lane.cap ? 0 : lane.r.t.fades.length
                    delegate: Rectangle {
                        required property int index
                        readonly property var f: lane.r.t.fades[index] || ({ id: 0, s: 0, d: 0, name: "" })
                        readonly property bool held: tl.mode === "fade" && !!tl.g.f && tl.g.f.id === f.id
                        readonly property bool on: tl.chosenFades.has(f.id)
                        x: tl.xOf(f.s + (held && tl.g.edge === "in" ? tl.dt : 0)); width: Math.max(3, (f.d + (held ? (tl.g.edge === "in" ? -tl.dt : tl.dt) : 0)) / tl.perPx)
                        visible: x < lanes.width && x + width > 0
                        y: parent.height < Theme.px(34) ? 0 : Theme.px(17)
                        height: Math.min(parent.height, Theme.px(16))
                        radius: Theme.px(3)
                        color: Theme.soft(Theme.base, 0.82)
                        border.width: on ? Theme.selOutline : 1; border.color: on ? Theme.primary : Theme.soft(Theme.textPrimary, 0.55)
                        Rectangle { anchors.fill: parent; anchors.margins: parent.border.width; radius: Theme.px(2); opacity: 0.5; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Theme.textMuted } } }
                        Icon { visible: !fadeName.visible && parent.width > Theme.px(14); anchors.centerIn: parent; name: "intersect"; size: Theme.px(11); color: Theme.textPrimary }
                        Txt { id: fadeName; visible: implicitWidth < parent.width - Theme.px(10); anchors.centerIn: parent; text: parent.f.name; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
                    }
                }
                Repeater {
                    model: lane.cap ? lane.r.t.items.length : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property var k: lane.r.t.items[index] || ({ id: 0, s: 0, d: 0, text: "" })
                        readonly property bool on: tl.chosenCaptions.has(k.id)
                        readonly property bool held: (tl.mode === "cap" && (on || tl.g.cap.id === k.id)) || tl.mode === "captrim" && tl.g.cap.id === k.id
                        x: tl.xOf(k.s + (held && (tl.mode === "cap" || tl.g.edge === "in") ? tl.dt : 0)); width: Math.max(3, (k.d + (held && tl.mode === "captrim" ? (tl.g.edge === "in" ? -tl.dt : tl.dt) : 0)) / tl.perPx) - 1
                        visible: x < lanes.width && x + width > 0
                        y: 1; height: parent.height - 2; radius: Theme.px(3)
                        opacity: lane.r.t.on === false ? 0.42 : 1
                        color: tl.app.blend(Theme.base, tl.inkOf(lane.r), 0.4)
                        border.width: on ? Theme.selOutline : 0; border.color: Theme.primary
                        Txt { x: Theme.px(5) + Math.max(0, -parent.x); width: parent.width - x - Theme.px(5); visible: width > Theme.px(12); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: parent.k.text.replace(/\n/g, " "); textFormat: Text.PlainText; font.pixelSize: Theme.fsCaption }
                    }
                }
                Rectangle { visible: lane.r.t.locked === true; anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.35) }
            }
        }
        // a chosen gap, chosen cuts
        Rectangle {
            readonly property var gap: tl.app.sel.gap || null
            readonly property var r: gap ? tl.rows.find(q => q.t.id === gap.track) || null : null
            visible: r !== null
            x: gap ? tl.xOf(gap.s) : 0; width: gap ? gap.d / tl.perPx : 0; y: r ? r.y - tl.down : 0; height: r ? r.h : 0
            color: Theme.selBg; border.width: Theme.selOutline; border.color: Theme.primary; radius: Theme.px(3)
        }
        Repeater {
            model: tl.app.sel.edits || []
            delegate: Rectangle {
                required property var modelData
                readonly property var q: tl.allClips.find(q => q.c.id === modelData.clip) || null
                visible: q !== null
                x: q ? tl.xOf(modelData.edge === "in" ? q.c.s : q.c.s + q.c.d) - (modelData.kind === "roll" ? width / 2 : modelData.edge === "in" ? 0 : width) : 0
                y: q ? q.r.y - tl.down : 0; width: Theme.px(4); height: q ? q.r.h : 0; radius: Theme.px(1)
                color: modelData.kind === "ripple" ? Theme.yellow : modelData.kind === "roll" ? Theme.red : Theme.primary
            }
        }
        // where what is dragged would come to lie
        Repeater {
            model: tl.mode === "move" && tl.g.live && tl.g.held ? tl.g.held : []
            delegate: Rectangle {
                required property var modelData
                readonly property var c: modelData.c
                readonly property int n: modelData.r.n + (modelData.r.kind === tl.g.r.kind ? tl.shift : 0)
                readonly property var to: tl.rows.find(q => q.kind === modelData.r.kind && q.n === n) || null
                x: tl.xOf(c.s + tl.dt); width: Math.max(2, c.d / tl.perPx) - 1
                y: (to ? to.y : modelData.r.kind === "video" ? tl.rows.find(q => q.kind === "video").y - Theme.px(22) : tl.allH + 2) - tl.down; height: to ? to.h : Theme.px(20)
                radius: Theme.px(3)
                color: Theme.soft(c.color ? tl.app.tone(c.color) : tl.inkOf(modelData.r), 0.4)
                border.width: Theme.selOutline; border.color: tl.inserting ? Theme.yellow : Theme.primary
                Txt { visible: parent.width > Theme.px(30); x: Theme.px(6) + Math.max(0, -parent.x); y: Theme.px(2); width: parent.width - x - Theme.px(4); elide: Text.ElideRight; text: parent.c.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
            }
        }
        Rectangle { visible: tl.coming !== null; x: tl.coming ? tl.coming.x : 0; y: tl.coming ? tl.coming.y - tl.down : 0; width: tl.coming ? tl.coming.w : 0; height: tl.coming ? tl.coming.h : 0; radius: Theme.px(3); color: Theme.soft(Theme.primary, 0.25); border.width: Theme.selOutline; border.color: Theme.primary }
        Rectangle {
            id: box
            property real x1: 0
            property real y1: 0
            property var keep: []
            property string last: ""
            visible: tl.mode === "box" && tl.g.live === true
            x: visible ? Math.min(tl.g.x, x1) : 0; y: visible ? Math.min(tl.g.y, y1 - tl.down) : 0; width: visible ? Math.abs(x1 - tl.g.x) : 0; height: visible ? Math.abs(y1 - tl.down - tl.g.y) : 0
            color: Theme.soft(Theme.primary, 0.12); border.width: 1; border.color: Theme.primary
            function look() {
                visible = true;
                const a = tl.timeAt(Math.min(tl.g.x, x1)), b = tl.timeAt(Math.max(tl.g.x, x1)), u = Math.min(tl.g.y + tl.down, y1), v = Math.max(tl.g.y + tl.down, y1);
                const l = tl.allClips.filter(q => q.r.y < v && q.r.y + q.r.h > u && q.c.s < b && q.c.s + q.c.d > a).map(q => q.c.id).concat(keep), k = l.join();
                if (k === last) return;
                last = k;
                tl.app.look("timeline.select", { clips: l });
            }
        }
        Rectangle { visible: tl.snapped >= 0 && (field.pressed || rm.pressed || tl.tool === "razor"); x: Math.round(tl.xOf(tl.snapped)); width: 1; height: parent.height; color: Theme.yellow }
        // the blade
        Rectangle { visible: tl.tool === "razor" && field.containsMouse && tl.seq !== null; x: Math.round(tl.xOf(field.blade)); width: 1; height: parent.height; color: Theme.red }

        MouseArea {
            id: field
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            property var over: ({ r: null })
            property real blade: 0
            property real panX: 0
            property real panY: 0
            cursorShape: {
                if (tl.mode === "move") return Qt.ClosedHandCursor;
                const o = over;
                if (tl.tool === "razor") return Qt.CrossCursor;
                if (o.key || o.line) return tl.tool === "pen" ? Qt.CrossCursor : Qt.SizeVerCursor;
                if (o.edge && o.edge.length && tl.tool !== "slip" && tl.tool !== "slide" && tl.tool !== "forward" && tl.tool !== "pen") return Qt.SplitHCursor;
                if (o.c && (tl.tool === "slip" || tl.tool === "slide")) return Qt.SizeHorCursor;
                return Qt.ArrowCursor;
            }
            onPressed: (e) => {
                tl.app.back(true);
                tl.app.front = "program";
                if (e.button === Qt.MiddleButton) { panX = e.x; panY = e.y; return }
                if (e.button === Qt.RightButton) { tl.menu(e.x, e.y); return }
                if (tl.seq && !tl.sent) tl.press(e, e.x, e.y);
            }
            onPositionChanged: (e) => {
                if (pressedButtons & Qt.MiddleButton) { tl.scrollTo(tl.west - (e.x - panX) * tl.perPx); tl.down = Math.max(0, Math.min(tl.maxDown, tl.down - (e.y - panY))); panX = e.x; panY = e.y; return }
                if (pressedButtons & Qt.LeftButton) { last = { x: e.x, y: e.y, modifiers: e.modifiers }; tl.drag(e, e.x, e.y); return }
                if (tl.tool === "razor") blade = tl.seq ? tl.razorAt(e.x) : 0;
                over = tl.seq ? tl.hit(e.x, e.y) : { r: null };
            }
            onExited: { if (!pressed) { over = { r: null }; tl.snapped = -1 } }
            onReleased: (e) => { if (e.button === Qt.LeftButton) tl.release(e, e.x, e.y) }
            onCanceled: tl.clear()
            onDoubleClicked: (e) => {
                if (e.button !== Qt.LeftButton || !tl.seq) return;
                const h = tl.hit(e.x, e.y);
                tl.clear();
                if (h.edge && h.c) { const s = Array.from(h.r.t.clips).some(k => k.id !== h.c.id && Math.abs(h.edge === "in" ? k.s + k.d - h.c.s : k.s - h.c.s - h.c.d) < 1); tl.app.run("trim.selectEditPoint", { clip: h.c.id, edge: h.edge, kind: s ? "roll" : "trim" }, () => tl.app.trim()); return }
                if (h.fade) { tl.app.page = "clip"; tl.app.showPanel = true }
                else if (h.c && (h.c.kind === "sequence" || h.c.kind === "multicam")) tl.app.run("sequence.open", { item: h.c.item });
                else if (h.c && h.c.kind === "title") { tl.app.page = "clip"; tl.app.showPanel = true }
                else if (h.c) tl.app.run("source.open", { clip: h.c.id });
                else if (!h.cap && h.r) tl.app.seek(tl.frameAt(e.x));
            }
            property var last: ({ x: 0, y: 0, modifiers: 0 })
            // a drag past the edge takes the view along
            Timer { interval: 30; repeat: true; running: field.pressed && tl.mode.length > 0 && tl.g.live === true && !tl.sent && (field.last.x < 0 || field.last.x > field.width); onTriggered: { const by = (field.last.x < 0 ? field.last.x : field.last.x - field.width) * 0.25; tl.west = Math.max(0, tl.west + by * tl.perPx); tl.drag(field.last, field.last.x, field.last.y) } }
            function wheeled(w) {
                const dx = w.angleDelta.x, dy = w.angleDelta.y;
                if (w.modifiers & Qt.ControlModifier) tl.zoomAt(Math.pow(1.0018, dy), w.x);
                else if (w.modifiers & Qt.ShiftModifier && tl.maxDown > 0) tl.down = Math.max(0, Math.min(tl.maxDown, tl.down - (dy || dx) / 2));
                else tl.scrollTo(tl.west - (Math.abs(dx) > Math.abs(dy) ? dx : dy) * 0.6 * tl.perPx);
            }
            onWheel: (w) => wheeled(w)
        }
        Column {
            visible: tl.seq === null || tl.end === 0 && !tl.app.carry
            anchors.centerIn: parent
            spacing: Theme.s2
            Txt { anchors.horizontalCenter: parent.horizontalCenter; text: tl.seq ? "Drag clips here from Media" : "Drag a clip here to create a matching sequence"; color: Theme.textMuted }
        }
    }

    // ── now
    Item {
        visible: tl.seq !== null && x >= tl.headW - 1 && x <= board.width
        x: tl.headW + Math.round(tl.xOf(tl.now)); y: ruler.y
        height: board.height - bottom.height
        Rectangle { x: -Theme.px(5); y: Theme.px(1); width: Theme.px(11); height: Theme.px(11); radius: Theme.px(3); color: Theme.primary }
        Rectangle { y: Theme.px(8); width: Math.max(1, Theme.px(1)); height: parent.height - y; color: Theme.primary }
    }
    // what the drag comes to
    Plate {
        visible: tl.told.length > 0 && field.pressed && tl.g.live === true
        x: Math.max(tl.headW, Math.min(tl.width - width - Theme.s2, tl.headW + field.mouseX + Theme.px(14))); y: lanes.y + Math.max(0, Math.min(lanes.height - height, field.mouseY - height - Theme.px(8)))
        width: tellW.width + Theme.s4; height: Theme.px(24)
        Txt { id: tellW; anchors.centerIn: parent; text: tl.told; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
    }

    // ── which part of it is seen: drag it, or its ends to come closer
    Item {
        id: bottom
        x: tl.headW; y: board.y + board.height - height
        width: lanes.width; height: Theme.px(14)
        readonly property real all: Math.max(tl.end * 1.05, tl.west + tl.lanesW * tl.perPx, 1)
        Rectangle {
            id: thumb
            readonly property real k: bottom.width / bottom.all
            x: tl.west * k; width: Math.max(Theme.px(28), tl.lanesW * tl.perPx * k); anchors.verticalCenter: parent.verticalCenter; height: Theme.px(6); radius: height / 2
            color: bm.pressed ? Theme.textMuted : bm.containsMouse ? Theme.textFaint : Theme.soft(Theme.textPrimary, 0.16)
        }
        MouseArea {
            id: bm
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            property string part: ""
            property real x0: 0
            property var was: []
            readonly property string over: { const n = Theme.px(7); return Math.abs(mouseX - thumb.x) < n ? "a" : Math.abs(mouseX - thumb.x - thumb.width) < n ? "b" : "" }
            cursorShape: (pressed ? part : over).length ? Qt.SizeHorCursor : Qt.ArrowCursor
            onPressed: (e) => { part = over; x0 = e.x; if (!part.length && (e.x < thumb.x || e.x > thumb.x + thumb.width)) tl.west = Math.max(0, e.x / thumb.k - tl.lanesW * tl.perPx / 2); was = [tl.west, tl.west + tl.lanesW * tl.perPx, thumb.k] }
            onPositionChanged: (e) => {
                if (!pressed) return;
                const d = (e.x - x0) / was[2];
                if (!part.length) { tl.west = Math.max(0, was[0] + d); return }
                const a = part === "a" ? Math.max(0, Math.min(was[1] - tl.app.second, was[0] + d)) : was[0], b = part === "b" ? Math.max(was[0] + tl.app.second, was[1] + d) : was[1];
                tl.zoom = Math.min(tl.app.second / tl.app.fd * 40, tl.lanesW / ((b - a) / tl.app.second)); tl.west = a;
            }
            onDoubleClicked: tl.fit()
        }
    }

    // ── how loud it is
    Item {
        id: meters
        anchors.right: parent.right
        y: board.y; width: tl.metersW; height: board.height
        readonly property var m: tl.app.meters.mix || [0, 0]
        property var peaks: [0, 0]
        onMChanged: peaks = [0, 1].map(i => Math.max(m[i] || 0, tl.app.clock.playing.length ? peaks[i] * 0.985 : 0))
        Repeater {
            model: 2
            delegate: Rectangle {
                id: bar
                required property int index
                readonly property real v: tl.meterOf(meters.m[index] || 0)
                x: Theme.px(8) + index * Theme.px(7); y: Theme.px(4); width: Theme.px(5); height: meters.height - Theme.px(8); radius: Theme.px(2)
                color: Theme.inner
                clip: true
                Rectangle {
                    // the colors stay where the level is, not where the bar ends
                    anchors.bottom: parent.bottom; width: parent.width; height: Math.round(parent.height * bar.v); clip: true; color: "transparent"
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: bar.height; gradient: Gradient { GradientStop { position: 0; color: Theme.red } GradientStop { position: 0.06; color: Theme.red } GradientStop { position: 0.16; color: Theme.yellow } GradientStop { position: 0.34; color: Theme.green } GradientStop { position: 1; color: Theme.green } } }
                }
                Rectangle { visible: meters.peaks[bar.index] > 0.002; width: parent.width; height: Theme.px(2); y: Math.round((parent.height - height) * (1 - tl.meterOf(meters.peaks[bar.index] || 0))); color: meters.peaks[bar.index] >= 0.99 ? Theme.red : Theme.textPrimary }
            }
        }
        Repeater { model: height > Theme.px(120) ? [0, -6, -12, -24, -40] : [0, -12, -40]; delegate: Txt { required property var modelData; x: Theme.px(23); y: Theme.px(4) + (meters.height - Theme.px(8)) * (-modelData / 60) - (modelData ? height / 2 : 0); text: -modelData; font.pixelSize: Theme.fs(8); color: Theme.textFaint } }
        MouseArea { id: mm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tl.app.showPage("mixer") }
        Tip { target: mm; text: "Audio level (dBFS). Click to open the mixer" }
    }
}
