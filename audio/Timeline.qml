import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The session from left to right: an overview of all of it, the ruler with the markers, the tracks. With one
// track large its samples and its spectrum fill the height. A drag shows where it leads and becomes one step
// of the engine when let go.
Item {
    id: tl
    required property var app
    property alias overview: over
    readonly property string tool: app.tool
    readonly property var solo: app.focused ? app.trackOf(app.focusTrack) : null      // the one that is large
    readonly property bool spectral: solo !== null && app.spectral

    // ── what is where
    property real spp: 512                  // samples in a pixel
    property real west: 0                   // the time at the left edge
    readonly property real headW: solo ? Theme.px(52) : Theme.px(188)
    readonly property real lanesW: Math.max(1, width - headW)
    readonly property real end: app.song.end
    function xOf(t) { return (t - west) / spp }
    function timeAt(x) { return Math.max(0, west + x * spp) }
    // all of it stays in sight until one looks closer
    property bool fits: true
    function again() { if (fits && !app.recording) fit() }
    onLanesWChanged: Qt.callLater(again)
    onEndChanged: Qt.callLater(again)
    onSppChanged: if (!fitting) fits = false
    onWestChanged: if (!fitting) fits = false
    property bool fitting: false
    function scrollTo(t) { west = Math.max(0, Math.min(Math.max(0, end - lanesW * spp * 0.5), t)) }
    function show(t) { const x = xOf(t); if (x < 0 || x > lanesW - Theme.px(24)) scrollTo(t - lanesW * spp * 0.5) }
    readonly property real widest: Math.max(app.rate * 60, end) / lanesW * 4
    function fit() { fitting = true; west = 0; spp = Math.max(0.05, (end > 0 ? end : app.rate * 30) / Math.max(1, lanesW - (solo ? 0 : Theme.px(24)))); fitting = false; fits = true }
    function zoomAt(k, x) { const t = west + x * spp; spp = Math.max(0.02, Math.min(widest, spp / k)); west = Math.max(0, t - x * spp) }
    function zoomBy(k) { const x = xOf(app.now); zoomAt(k, x >= 0 && x <= lanesW ? x : lanesW / 2) }
    function zoomTo(a, b) { if (b <= a) return; spp = Math.max(0.02, (b - a) / (lanesW * 0.94)); west = Math.max(0, a - lanesW * spp * 0.03) }

    property var tall: ({})
    property real tallAll: Store.number("audio/tall", 86)
    function setTall(id, h) { const n = Object.assign({}, tall); n[id] = Math.max(Theme.px(30), Math.min(Theme.px(400), h)); tall = n }
    property var lanesOf: ({})              // the automation that is open under a track: { id: parameter }
    function openLane(id, param) { const n = Object.assign({}, lanesOf); if (param) n[id] = param; else delete n[id]; lanesOf = n }
    readonly property real laneH: Theme.px(58)
    readonly property real specShare: Store.number("audio/specShare", 0.5)
    property real share_: specShare
    readonly property real waveH: spectral ? Math.round((lanes.height - Theme.px(7)) * (1 - share_)) : lanes.height
    readonly property real specY: waveH + Theme.px(7)
    readonly property var rows: {
        if (solo) return [{ t: solo, y: 0, h: waveH, lane: "" }];
        const out = [];
        let y = 0;
        for (const t of app.tracks) {
            const quiet = t.kind === "aux" || t.kind === "master" || t.kind === "vca" || t.kind === "folder", h = tall[t.id] || Theme.px(quiet ? 46 : tallAll), lane = lanesOf[t.id] || "";
            out.push({ t: t, y: y, h: h, lane: lane });
            y += h + (lane.length ? laneH : 0) + 2;
        }
        return out;
    }
    readonly property real allH: rows.length ? rows[rows.length - 1].y + rows[rows.length - 1].h + (rows[rows.length - 1].lane.length ? laneH : 0) : 0
    property real down: 0
    readonly property real maxDown: solo ? 0 : Math.max(0, allH - lanes.height + Theme.px(56))
    onMaxDownChanged: down = Math.min(down, maxDown)
    // the clips in sight; the others aren't made
    readonly property var seen: { const l = [], a = west - 40 * spp, b = west + (lanesW + 40) * spp; for (const r of rows) for (const c of r.t.clips) if (c.start < b && c.start + c.length > a) l.push({ c: c, r: r }); return l }

    // playing takes the view along, a page at a time
    readonly property real now: app.now
    onNowChanged: if ((app.playing || app.recording) && !field.pressed) { const x = xOf(now); if (x > lanesW - Theme.px(12) || x < 0) west = Math.max(0, now - lanesW * spp * 0.04) }

    // ── how high a level is drawn in a clip: 0 dB in the middle, +12 at the top, -36 at the foot
    function gainY(db, h) { return h * (db >= 0 ? 0.5 - 0.46 * Math.min(1, db / 12) : 0.5 + 0.46 * Math.min(1, -db / 36)) }
    function gainAt(y, h) { const k = 0.5 - y / h; const v = k >= 0 ? k / 0.46 * 12 : k / 0.46 * 36; return Math.max(-36, Math.min(12, Math.abs(v) < 0.6 ? 0 : Math.round(v * 10) / 10)) }
    readonly property real capH: Theme.px(17)       // a clip's name
    function capOf(r) { return r.h < Theme.px(44) || solo && r.t.clips.length < 2 ? 0 : capH }

    // ── snapping: to the clips' ends, the playhead, the markers, the grid
    property real snapped: -1
    property var gridAt: []
    function snap(t, but) {
        snapped = -1;
        let best = Theme.px(7) * spp, to = t;
        const near = (q) => { const d = Math.abs(q - t); if (d < best) { best = d; to = q; snapped = q } };
        if (!but || !but.head) near(app.now);
        near(0);
        for (const r of rows) for (const c of r.t.clips) if (!but || !but.ids || !but.ids.has(c.id)) { near(c.start); near(c.start + c.length) }
        for (const m of app.song.markers) { near(m.start); if (m.range) near(m.end) }
        if (app.sel.snap) for (const g of gridAt) near(g);
        return Math.round(to);
    }
    Timer { id: gridLook; interval: 60; onTriggered: if (tl.app.sel.snap && tl.app.can) tl.app.engine.ask("grid", { start: Math.round(tl.west), end: Math.round(tl.west + tl.lanesW * tl.spp), most: 400 }, (v, e) => { tl.gridAt = e.length ? [] : Array.from(v) }); else tl.gridAt = [] }
    readonly property var gridKey: [app.sel.snap, app.sel.grid, west, spp, lanesW, app.bpm]
    onGridKeyChanged: gridLook.restart()

    // ── what is under the mouse
    function rowAt(y) { const v = y + down; for (const r of rows) if (v >= r.y && v < r.y + r.h + (r.lane.length ? laneH : 0) + 2) return r; return null }
    function hit(x, y) {
        const r = rowAt(y);
        if (!r) return { r: null };
        const t = west + x * spp, near = Theme.px(6) * spp, v = y + down - r.y;
        if (v >= r.h) return { r: r };
        let best = null;
        for (let i = r.t.clips.length - 1; i >= 0; i--) {
            const c = r.t.clips[i];
            if (t < c.start - near || t > c.start + c.length + near) continue;
            const inside = t >= c.start && t < c.start + c.length, reach = Math.min(near, c.length / 4), a = Math.abs(t - c.start), b = Math.abs(t - c.start - c.length);
            if (inside && v < Theme.px(13) + (capOf(r) ? 0 : 0) && c.kind === "audio") {
                if (Math.abs(t - c.start - c.fadeIn.length) < near * 1.3) return { r: r, c: c, fade: "in" };
                if (Math.abs(t - c.start - c.length + c.fadeOut.length) < near * 1.3) return { r: r, c: c, fade: "out" };
            }
            if (a < (inside ? reach : near)) { if (!best || inside) best = { r: r, c: c, edge: "start" } }
            else if (b < (inside ? reach : near)) { if (!best || inside) best = { r: r, c: c, edge: "end" } }
            else if (inside) { best = { r: r, c: c }; break }
        }
        if (!best) return { r: r };
        if (app.gainLine && best.c.kind === "audio" && !best.edge) {
            const c = best.c, top = capOf(r), h = r.h - top, q = v - top;
            for (const p of c.env) if (Math.abs(c.start + p[0] - t) < near * 1.2 && Math.abs(gainY(c.gain + p[1], h) - q) < Theme.px(8)) { best.point = p; return best }
            if (Math.abs(gainY(c.gain + envAt(c.env, t - c.start), h) - q) < Theme.px(5)) best.line = true;
        }
        return best;
    }
    function envAt(e, t) {
        if (!e.length) return 0;
        if (t <= e[0][0]) return e[0][1];
        for (let i = 1; i < e.length; i++) if (t < e[i][0]) return e[i - 1][1] + (e[i][1] - e[i - 1][1]) * (t - e[i - 1][0]) / (e[i][0] - e[i - 1][0]);
        return e[e.length - 1][1];
    }

    // ── what a drag does, before it is done
    property string mode: ""                // range, head, move, trim, slip, fade, line, point, area
    property var g: ({})
    property real dt: 0
    property int dr: 0
    readonly property var moved: mode === "move" ? new Set(g.ids) : new Set()
    // a clip as it is drawn just now
    function shown(c) {
        if (mode === "move" && moved.has(c.id)) return Object.assign({}, c, { start: c.start + dt });
        if (!g.c || g.c.id !== c.id) return c;
        if (mode === "trim") { const s = g.edge === "start" ? g.to : c.start, e = g.edge === "end" ? g.to : c.start + c.length; return Object.assign({}, c, { start: s, length: Math.max(1, e - s), offset: c.offset + (s - c.start) / c.stretch }) }
        if (mode === "slip") return Object.assign({}, c, { offset: g.offset });
        if (mode === "fade") return Object.assign({}, c, g.side === "in" ? { fadeIn: Object.assign({}, c.fadeIn, { length: g.len }) } : { fadeOut: Object.assign({}, c.fadeOut, { length: g.len }) });
        return c;
    }
    // where the lines of the selection are while it is drawn
    property var draft: null                // { start, end, tracks }
    readonly property var range: draft || { start: app.sel.start, end: app.sel.end, tracks: Array.from(app.sel.tracks) }
    function tracksBetween(a, b) { const l = rows, i = l.indexOf(a), j = b ? l.indexOf(b) : i; return l.slice(Math.min(i, j), Math.max(i, j) + 1).map(r => r.t.id) }

    // files dropped on the tracks
    function take(paths, p) {
        const q = lanes.mapFromItem(tl, p.x, p.y), r = q.y >= 0 ? rowAt(q.y) : null, at = snap(timeAt(Math.max(0, q.x)));
        snapped = -1;
        app.bringIn(paths, at, !solo && r && r.t.kind === "audio" && paths.length === 1 ? r.t.id : undefined);
    }
    function clipMenu(c, r, x, y) {
        const a = app, one = { clips: Array.from(a.sel.clips).length ? Array.from(a.sel.clips) : [c.id] };
        a.menuAt(field, x, y, [
            { text: "split", icon: "=audiosplit", key: "S", run: () => a.run("edit.separate", { at: Math.round(timeAt(x)), tracks: [r.t.id] }) },
            { text: "duplicate", icon: "=audioduplicate", run: () => a.run("edit.duplicate") },
            { text: "fade in", icon: "=audiofadein", run: () => a.fade("in") }, { text: "fade out", icon: "=audiofadeout", run: () => a.fade("out") },
            { text: "normalize", icon: "=audionormalize", run: () => a.process("normalize", {}) }, { text: "reverse", icon: "=audioreverse", run: () => a.process("reverse", {}) }, null,
            solo ? undefined : { text: "open in waveform view", icon: "=audiowave", run: () => a.focusOn(r.t.id) },
            { text: "rename…", icon: "pencil-simple", run: () => a.rename(c.name, (n) => a.run("clip.rename", { clip: c.id, name: n })) },
            { text: c.muted ? "unmute" : "mute", icon: c.muted ? "speaker-high" : "=audiomuteclip", run: () => a.run("edit.mute_clips", one) },
            { text: c.locked ? "unlock" : "lock", icon: c.locked ? "lock-simple-open" : "lock-simple", run: () => a.run("clip.edit_lock", one) }, null,
            { text: "cut", icon: "scissors", key: "Ctrl+X", run: () => a.run("edit.cut") }, { text: "copy", icon: "copy", key: "Ctrl+C", run: () => a.run("edit.copy") },
            { text: "delete", icon: "trash", key: "Delete", run: () => a.run("edit.clear") }]);
    }

    // ── the tools
    Item {
        id: head
        width: parent.width; height: Theme.px(32)
        Row {
            id: toolRow
            spacing: Theme.px(2)
            Repeater {
                model: [["time", "=audiotimeselection", "time selection (T)"], ["move", "=audiomove", "move (V)"], ["razor", "=audiorazor", "razor (R). Shift: all tracks"], ["slip", "=audioslip", "slip (Y)"], ["marquee", "=audiomarquee", "spectral marquee (E)"]]
                delegate: IconButton { required property var modelData; visible: modelData[0] !== "marquee" || tl.solo !== null; compact: true; icon: modelData[1]; tip: modelData[2]; checked: tl.tool === modelData[0]; onClicked: { if (modelData[0] === "marquee") tl.app.spectral = true; tl.app.tool = modelData[0] } }
            }
            Item { width: Theme.s2; height: Theme.controlSm; Rectangle { anchors.centerIn: parent; width: 1; height: Theme.px(16); color: Theme.line } }
            IconButton { compact: true; icon: "arrows-in-line-horizontal"; tip: "ripple edit (Q)"; checked: tl.app.ripple; onClicked: tl.app.setRipple(!tl.app.ripple) }
            IconButton { id: gridButton; compact: true; icon: "magnet"; tip: "snap to grid (G). Right-click: grid size"; checked: tl.app.sel.snap === true; onClicked: tl.app.run("edit.snap_to_grid")
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: tl.app.menuAt(gridButton, 0, parent.height, [["1/1", "bar"], ["1/2", "half note"], ["1/4", "quarter note"], ["1/8", "eighth note"], ["1/16", "sixteenth note"], ["1/32", "thirty-second note"]].map(q => ({ text: q[1], icon: String(tl.app.sel.grid).indexOf(q[0]) === 0 ? "check" : "", run: () => tl.app.run("view.grid", { value: q[0] === "1/1" ? "1 bar" : q[0], format: "bars_beats" }) })).concat([null], [["1 second", "1 sec"], ["100 milliseconds", "100 ms"], ["10 milliseconds", "10 ms"]].map(q => ({ text: q[0], run: () => tl.app.run("view.grid", { value: q[1], format: "min_secs" }) })))) } }
            IconButton { compact: true; icon: "=audioclipgain"; tip: "clip gain envelopes. Click with Ctrl to add a point"; checked: tl.app.gainLine; onClicked: tl.app.gainLine = !tl.app.gainLine }
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(2)
            IconButton { visible: tl.solo !== null; compact: true; icon: "=audiospectral"; tip: "spectral frequency display (D)"; checked: tl.app.spectral; onClicked: tl.app.spectral = !tl.app.spectral }
            IconButton { id: specMore; visible: tl.spectral; compact: true; icon: "sliders-horizontal"; tip: "spectral display options"; onClicked: tl.app.menuAt(specMore, 0, height, [
                { text: "logarithmic scale", icon: tl.specLog ? "check" : "", run: () => tl.specLog = true }, { text: "linear scale", icon: tl.specLog ? "" : "check", run: () => tl.specLog = false }, null]
                .concat([512, 1024, 2048, 4096, 8192].map(n => ({ text: "window size " + n, icon: tl.specWindow === n ? "check" : "", run: () => tl.specWindow = n })), [null], [80, 100, 120, 140].map(n => ({ text: "range " + n + " dB", icon: tl.specFloor === n ? "check" : "", run: () => tl.specFloor = n })))) }
            IconButton { visible: tl.solo !== null; compact: true; icon: "rows"; tip: "multitrack view (Esc)"; onClicked: tl.app.focusOn(0) }
            IconButton { visible: tl.solo === null; compact: true; icon: "=audionewtrack"; tip: "add track"; id: addTrack; onClicked: tl.app.menuAt(addTrack, 0, height, tl.newTracks()) }
            Item { width: Theme.s2; height: Theme.controlSm; Rectangle { anchors.centerIn: parent; width: 1; height: Theme.px(16); color: Theme.line } }
            IconButton { compact: true; icon: "magnifying-glass-minus"; tip: "zoom out (-)"; onClicked: tl.zoomBy(1 / 1.5) }
            IconButton { compact: true; icon: "magnifying-glass-plus"; tip: "zoom in (=)"; onClicked: tl.zoomBy(1.5) }
            IconButton { compact: true; icon: "selection"; enabled: tl.app.ranged; tip: "zoom to selection (Shift+Z)"; onClicked: tl.zoomTo(tl.app.sel.start, tl.app.sel.end) }
            IconButton { compact: true; icon: "corners-out"; tip: "zoom to fit (\\)"; onClicked: tl.fit() }
        }
    }
    function newTracks() { return [{ text: "mono audio track", icon: "=audionewtrack", run: () => app.newTrack("audio", "mono") }, { text: "stereo audio track", icon: "=audionewtrack", run: () => app.newTrack("audio", "stereo") }, { text: "bus track", icon: "=audiobus", run: () => app.addBus() }, { text: "master track", icon: "=audiomixer", enabled: !app.tracks.some(t => t.kind === "master"), run: () => app.newTrack("master", "stereo") }] }

    // ── all of it, with the part in sight
    Item {
        id: strip
        y: head.height + Theme.px(4)
        x: tl.headW; width: parent.width - x; height: Theme.px(34)
        Rectangle { anchors.fill: parent; radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.22); border.width: 1; border.color: Theme.hair }
        Item {
            id: over
            anchors.fill: parent; anchors.margins: Theme.px(2)
            clip: true
            readonly property real k: width / Math.max(1, tl.end)
            readonly property var rows: tl.solo ? [tl.solo] : tl.app.tracks.filter(t => t.clips.length)
            Repeater {
                model: over.rows.length
                delegate: Item {
                    id: or
                    required property int index
                    readonly property var t: over.rows[index] || ({ clips: [] })
                    y: over.height * index / over.rows.length; width: over.width; height: over.height / over.rows.length
                    Repeater {
                        model: or.t.clips.length
                        delegate: Item {
                            id: oc
                            required property int index
                            readonly property var c: or.t.clips[index] || ({ start: 0, length: 1, source: 0, stretch: 1, gain: 0, kind: "" })
                            x: c.start * over.k; width: Math.max(1, c.length * over.k); height: or.height
                            Rectangle { visible: or.height < 6 || oc.c.kind !== "audio"; anchors.fill: parent; anchors.margins: 0.5; color: Theme.soft(tl.app.trackInk(or.t), 0.7) }
                            Loader { anchors.fill: parent; active: or.height >= 6 && oc.c.kind === "audio"; sourceComponent: Wave { office: tl.app.engine; epoch: tl.app.doc.epoch; source: oc.c.source || 0; from: oc.c.offset; span: oc.c.length / oc.c.stretch; gain: Math.pow(10, oc.c.gain / 20); color: tl.app.trackInk(or.t) } }
                        }
                    }
                }
            }
        }
        // what is in sight
        Rectangle { id: sight; x: over.x + Math.min(over.width - 8, tl.west * over.k); width: Math.max(Theme.px(8), Math.min(over.width - (x - over.x), tl.lanesW * tl.spp * over.k)); y: 1; height: parent.height - 2; radius: Theme.px(3); color: Theme.soft(Theme.textPrimary, 0.07); border.width: 1; border.color: oa.containsMouse || oa.pressed ? Theme.primary : Theme.tick }
        Rectangle { x: over.x + tl.app.now * over.k; width: 1; y: 2; height: parent.height - 4; color: Theme.textPrimary }
        MouseArea {
            id: oa
            anchors.fill: parent; hoverEnabled: true; preventStealing: true
            property real off: 0
            property string part: ""
            function partAt(x) { return Math.abs(x - sight.x) < Theme.px(5) ? "west" : Math.abs(x - sight.x - sight.width) < Theme.px(5) ? "east" : "" }
            cursorShape: (pressed ? part : partAt(mouseX)) !== "" ? Qt.SizeHorCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: (e) => { part = partAt(e.x); if (part === "" && (e.x < sight.x || e.x > sight.x + sight.width)) tl.scrollTo((e.x - over.x) / over.k - tl.lanesW * tl.spp / 2); off = e.x - sight.x }
            onPositionChanged: (e) => {
                if (!pressed) return;
                const t = Math.max(0, (e.x - over.x) / over.k);
                if (part === "west") { const b = tl.west + tl.lanesW * tl.spp, a = Math.min(t, b - tl.lanesW * 0.02); tl.spp = (b - a) / tl.lanesW; tl.west = a }
                else if (part === "east") tl.spp = Math.max(0.02, (t - tl.west) / tl.lanesW);
                else tl.scrollTo((e.x - off - over.x) / over.k);
            }
            onDoubleClicked: tl.fit()
        }
    }

    // ── the ruler, and the markers in it
    Item {
        id: ruler
        y: strip.y + strip.height + Theme.px(4)
        x: tl.headW; width: parent.width - x; height: Theme.px(tl.app.song.markers.length ? 38 : 26)
        clip: true
        readonly property var ticks: {
            const px = Theme.px(96) * tl.spp, r = tl.app.rate, f = tl.app.format;
            let step, sub;
            if (f === "samples") { const p = Math.pow(10, Math.floor(Math.log10(px))); step = [1, 2, 5, 10].map(n => n * p).find(s => s >= px) || px; step = Math.max(1, step); sub = 5 }
            else if (f === "bars") { const b = 60 / tl.app.bpm * r; const all = [b / 4, b / 2, b]; for (let n = tl.app.beats; n < 5000; n *= 2) all.push(b * n); step = all.find(s => s >= px) || all[all.length - 1]; sub = 4 }
            else { const s = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200].find(q => q * r >= px); step = (s || 14400) * r; if (step / r < 0.0011 && px < r * 0.0002) step = r * 0.0002; sub = 5 }
            const out = [], small = step / sub;
            for (let i = Math.floor(tl.west / small), n = 0; n < 400; i++, n++) { const t = i * small; if (t > tl.west + tl.lanesW * tl.spp) break; out.push([t, i % sub === 0]) }
            return out;
        }
        Repeater {
            model: ruler.ticks.length
            delegate: Item {
                id: tk
                required property int index
                readonly property var q: ruler.ticks[index] || [0, false]
                x: Math.round(tl.xOf(q[0])); height: ruler.height
                Rectangle { width: 1; height: tk.q[1] ? Theme.px(9) : Theme.px(4); y: ruler.height - height; color: tk.q[1] ? Theme.tick : Theme.line }
                Txt { visible: tk.q[1]; x: Theme.px(4); y: ruler.height - height - Theme.px(6); text: visible ? tl.app.fmt(tk.q[0], "", true) : ""; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
            }
        }
        MouseArea {
            id: ra
            anchors.fill: parent; hoverEnabled: true; preventStealing: true
            property bool ranging: false
            property real t0: 0
            cursorShape: Qt.PointingHandCursor
            onPressed: (e) => { t0 = tl.snap(tl.timeAt(e.x), { head: true }); ranging = false; if (!tl.app.playing) tl.app.seek(t0) }
            onPositionChanged: (e) => { if (!pressed) return; const t = tl.snap(tl.timeAt(Math.max(0, Math.min(width, e.x))), { head: true }); if (!tl.app.playing) tl.app.seek(t) }
            onReleased: (e) => { const t = tl.snap(tl.timeAt(e.x), { head: true }); tl.snapped = -1; tl.app.seek(t); tl.app.back(true) }
            onWheel: (w) => field.wheel_(w)
        }
        Repeater {
            model: tl.app.song.markers.length
            delegate: Item {
                id: mk
                required property int index
                readonly property var m: tl.app.song.markers[index] || ({ id: 0, start: 0, end: 0, name: "", range: false })
                property real held: NaN
                readonly property real at: isNaN(held) ? m.start : held
                x: tl.xOf(at)
                visible: x > -Theme.px(140) && x < ruler.width
                height: ruler.height
                Rectangle { visible: mk.m.range; width: (mk.m.end - mk.m.start) / tl.spp; height: Theme.px(3); color: Theme.soft(Theme.yellow, 0.7) }
                Rectangle {
                    width: tn.implicitWidth + Theme.px(10); height: Theme.px(14); radius: Theme.px(2)
                    color: ma.containsMouse || ma.pressed ? Theme.yellow : Qt.tint(Theme.base, Theme.soft(Theme.yellow, 0.82))
                    Txt { id: tn; anchors.centerIn: parent; text: mk.m.name; textFormat: Text.PlainText; color: Theme.base; font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy }
                    MouseArea {
                        id: ma
                        anchors.fill: parent; hoverEnabled: true; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                        property real x0
                        onPressed: (e) => x0 = mapToItem(ruler, e.x, 0).x
                        onPositionChanged: (e) => { if (!(pressedButtons & Qt.LeftButton)) return; const x = mapToItem(ruler, e.x, 0).x; if (isNaN(mk.held) && Math.abs(x - x0) < 4) return; mk.held = tl.snap(Math.max(0, mk.m.start + (x - x0) * tl.spp), { head: false }) }
                        onReleased: (e) => {
                            tl.snapped = -1;
                            const a = tl.app, m = mk.m;
                            if (e.button === Qt.RightButton) { a.menuAt(ma, e.x, e.y, [{ text: "rename…", icon: "pencil-simple", run: () => a.rename(m.name, (n) => a.run("markers.edit", { id: m.id, name: n })) }, { text: "delete", icon: "trash", run: () => a.run("markers.delete", { id: m.id }) }]); return }
                            if (!isNaN(mk.held)) a.run("markers.edit", { id: m.id, at: Math.round(mk.held) }, () => mk.held = NaN);
                            else { if (m.range) a.select({ start: m.start, end: m.end }); a.seek(m.start) }
                        }
                        onDoubleClicked: tl.app.rename(mk.m.name, (n) => tl.app.run("markers.edit", { id: mk.m.id, name: n }))
                    }
                }
            }
        }
    }

    // ── the heads of the tracks; one that is large has its scales there
    Item {
        id: heads
        y: ruler.y + ruler.height; width: tl.headW; height: parent.height - y
        clip: true
        Repeater {
            model: tl.solo ? 0 : tl.rows.length
            delegate: TrackHead { required property int index; app: tl.app; line: tl; row: tl.rows[index] || ({ t: null, h: 0, y: 0, lane: "" }); y: row.y - tl.down; width: tl.headW; height: row.h + (row.lane.length ? tl.laneH : 0) }
        }
        Row {
            visible: !tl.solo
            x: Theme.px(6); y: tl.allH - tl.down + Theme.px(8); spacing: Theme.px(4)
            Button { id: addButton; compact: true; icon: "plus"; text: "track"; tip: "add track"; onClicked: tl.app.menuAt(addButton, 0, height, tl.newTracks()) }
        }
        // levels in dB, per channel
        Repeater {
            model: tl.solo ? tl.solo.channels : 0
            delegate: Item {
                id: sc
                required property int index
                readonly property real h: (tl.waveH - tl.capOf(tl.rows[0])) / (tl.solo ? tl.solo.channels : 1)
                y: tl.capOf(tl.rows[0]) + index * h; width: heads.width; height: h
                Txt { x: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; visible: tl.solo && tl.solo.channels === 2; text: sc.index ? "R" : "L"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy }
                Repeater {
                    model: [0, -3, -6, -12, -24].filter(d => d > -12 || sc.h > Theme.px(d === -24 ? 260 : 100)).filter(d => d !== -3 || sc.h > Theme.px(170))
                    delegate: Item {
                        required property real modelData
                        readonly property real k: Math.pow(10, modelData / 20)
                        width: heads.width
                        Repeater { model: 2; delegate: Txt { required property int index; anchors.right: parent.right; anchors.rightMargin: Theme.px(8); y: Math.max(0, Math.min(sc.h - height, sc.h / 2 * (1 + (index ? 1 : -1) * parent.k) - height / 2)); text: String(parent.modelData).replace("-", "−"); color: Theme.textFaint; font.pixelSize: Theme.fsMicro } }
                    }
                }
            }
        }
        // and the frequencies
        Repeater {
            model: tl.spectral ? tl.solo.channels : 0
            delegate: Item {
                id: fq
                required property int index
                readonly property real h: (lanes.height - tl.specY) / (tl.solo ? tl.solo.channels : 1)
                y: tl.specY + index * h; width: heads.width; height: h
                Repeater {
                    model: tl.specLog ? (fq.h > Theme.px(150) ? [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000] : [100, 1000, 10000]) : [5000, 10000, 15000, 20000]
                    delegate: Txt { required property real modelData; visible: modelData < tl.app.rate / 2; anchors.right: parent.right; anchors.rightMargin: Theme.px(8); y: Math.max(0, tl.hzY(modelData, fq.h) - height / 2); text: modelData >= 1000 ? modelData / 1000 + "k" : modelData; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
                }
            }
        }
    }
    // ── the spectrum
    property bool specLog: Store.flag("audio/specLog", true)
    onSpecLogChanged: Store.setValue("audio/specLog", specLog)
    property int specWindow: Store.number("audio/specWindow", 2048)
    onSpecWindowChanged: Store.setValue("audio/specWindow", specWindow)
    property int specFloor: Store.number("audio/specFloor", 120)
    onSpecFloorChanged: Store.setValue("audio/specFloor", specFloor)
    function hzY(hz, h) { const top = app.rate / 2; return h * (1 - (specLog ? Math.log(Math.max(20, hz) / 20) / Math.log(top / 20) : hz / top)) }
    function hzAt(y, h) { const top = app.rate / 2, t = Math.max(0, Math.min(1, 1 - y / h)); return specLog ? (t <= 0 ? 0 : 20 * Math.pow(top / 20, t)) : top * t }
    // quiet to loud: out of the dark through the accents to the light
    readonly property var stops: [Qt.darker(Theme.base, 1.9), Qt.darker(Theme.base, 1.5), app.blend(Qt.darker(Theme.base, 1.2), Theme.primary, 0.2), app.blend(Qt.darker(Theme.base, 1.1), Theme.tertiary, 0.55), app.blend(Theme.tertiary, Theme.red, 0.6), Theme.orange, Theme.yellow, app.blend(Theme.yellow, Qt.rgba(1, 1, 1, 1), 0.75)].map(c => String(Qt.rgba(c.r, c.g, c.b, 1)).slice(-6))

    // ── the tracks
    Item {
        id: lanes
        x: tl.headW; y: ruler.y + ruler.height; width: parent.width - x; height: parent.height - y
        clip: true
        Rectangle { visible: tl.solo !== null; width: parent.width; height: tl.waveH; color: Qt.rgba(0, 0, 0, 0.28); radius: Theme.px(3) }
        Item {
            y: -tl.down; width: parent.width; height: tl.allH
            Repeater {
                model: tl.solo ? 0 : tl.rows.length
                delegate: Rectangle { required property int index; readonly property var r: tl.rows[index] || ({ y: 0, h: 0, t: { id: 0 }, lane: "" }); y: r.y; width: lanes.width; height: r.h + (r.lane.length ? tl.laneH : 0); color: tl.app.chosenTracks.has(r.t.id) ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.18) }
            }
            // the grid, where it is snapped to
            Repeater { model: tl.app.sel.snap && !tl.solo ? tl.gridAt.length : 0; delegate: Rectangle { required property int index; x: Math.round(tl.xOf(tl.gridAt[index] || 0)); width: 1; height: tl.allH; color: Theme.hair } }
            Repeater {
                model: tl.seen.length
                delegate: Clip {
                    required property int index
                    readonly property var q: tl.seen[index] || null
                    app: tl.app; line: tl
                    row: q ? (tl.mode === "move" && tl.moved.has(q.c.id) ? tl.rows[Math.max(0, Math.min(tl.rows.length - 1, tl.rows.indexOf(q.r) + tl.dr))] : q.r) : null
                    given: q ? q.c : null
                }
            }
            // what is being recorded
            Repeater {
                model: tl.app.recording ? Array.from(tl.app.deck.recording.tracks) : []
                delegate: Rectangle {
                    id: rec
                    required property var modelData
                    readonly property var r: tl.rows.find(r => r.t.id === modelData) || null
                    readonly property var d: tl.app.deck.recording || ({ start: 0, from: 0, to: null, rate: 1 })
                    readonly property real a: d.start
                    readonly property real b: Math.max(a, tl.app.now)
                    visible: r !== null
                    x: tl.xOf(a); y: r ? r.y : 0; width: Math.max(1, (b - a) / tl.spp); height: r ? r.h : 0
                    color: Theme.soft(Theme.red, 0.14); border.width: 1; border.color: Theme.soft(Theme.red, 0.7); radius: Theme.px(3)
                    clip: true
                    Repeater {
                        model: rec.r ? rec.r.t.channels : 0
                        delegate: Wave { required property int index; readonly property real vis: Math.max(0, tl.west - rec.a); x: vis / tl.spp; width: Math.max(1, Math.min(lanes.width, rec.width - x)); y: index * height; height: rec.height / rec.r.t.channels; office: tl.app.engine; live: "take/" + rec.modelData + "/" + index; from: vis * rec.d.rate / tl.app.rate; span: width * tl.spp * rec.d.rate / tl.app.rate; color: Theme.red }
                    }
                }
            }
        }
        // the spectrum of the large one
        Item {
            id: spec
            visible: tl.spectral
            y: tl.specY; width: parent.width; height: parent.height - y
            Rectangle { anchors.fill: parent; color: "#" + tl.stops[0]; radius: Theme.px(3) }
            // tiles of 512 columns, a power of two of samples apart
            readonly property int step: Math.max(16, Math.pow(2, Math.round(Math.log2(tl.spp / Screen.devicePixelRatio))))
            readonly property int tileH: { const h = height / Math.max(1, tl.solo ? tl.solo.channels : 1) * Screen.devicePixelRatio; return [64, 128, 256, 384, 512, 768].find(n => n >= h * 0.9) || 1024 }
            property int step_: step; property int tileH_: tileH
            onStepChanged: settle.restart()
            onTileHChanged: settle.restart()
            Timer { id: settle; interval: 90; onTriggered: { spec.step_ = spec.step; spec.tileH_ = spec.tileH } }
            readonly property var tiles: {
                if (!tl.spectral) return [];
                const out = [], wide = 512 * step_;
                for (const c0 of tl.solo.clips) {
                    const c = tl.shown(c0);
                    if (c.kind !== "audio" || !c.source || c.missing) continue;
                    const a = Math.max(c.start, tl.west), b = Math.min(c.start + c.length, tl.west + tl.lanesW * tl.spp);
                    if (b <= a) continue;
                    const at = (t) => c.offset + (t - c.start) / c.stretch;
                    for (let i = Math.floor(at(a) / wide); i <= Math.floor((at(b) - 1) / wide) && out.length < 120; i++) for (let ch = 0; ch < tl.solo.channels; ch++) out.push({ c: c, i: i, ch: ch });
                }
                return out;
            }
            Repeater {
                model: spec.tiles.length
                delegate: Item {
                    id: st
                    required property int index
                    readonly property var q: spec.tiles[index] || null
                    readonly property var c: q ? q.c : ({ start: 0, length: 0, offset: 0, stretch: 1, source: 0, channels: 1, gain: 0 })
                    readonly property real h: spec.height / (tl.solo ? tl.solo.channels : 1)
                    x: Math.max(0, tl.xOf(c.start)); width: Math.max(0, Math.min(lanes.width, tl.xOf(c.start + c.length)) - x)
                    y: q ? q.ch * h : 0; height: h - 1
                    clip: true
                    visible: q !== null
                    Shot {
                        readonly property var a: ({ draw: "spectrum", source: st.c.source || 0, ch: st.q ? Math.min(st.q.ch, st.c.channels - 1) : 0, step: spec.step_, tile: st.q ? st.q.i : 0, h: spec.tileH_, stops: tl.stops, floor: tl.specFloor, log: tl.specLog, window: tl.specWindow })
                        office: tl.app.engine
                        key: "spec/" + [tl.app.doc.epoch, a.source, a.ch, a.step, a.tile, a.h, a.floor, a.log, a.window, a.stops[2]].join("/")
                        arg: a
                        x: tl.xOf(st.c.start + ((st.q ? st.q.i : 0) * 512 * spec.step_ - st.c.offset) * st.c.stretch) - st.x
                        width: 512 * spec.step_ * st.c.stretch / tl.spp + 0.5; height: st.height
                    }
                }
            }
        }
        // how high each is
        MouseArea {
            visible: tl.spectral
            y: tl.waveH; width: parent.width; height: Theme.px(7); z: 5
            hoverEnabled: true; preventStealing: true; cursorShape: Qt.SplitVCursor
            onPositionChanged: (e) => { if (pressed) tl.share_ = Math.max(0.12, Math.min(0.88, 1 - mapToItem(lanes, 0, e.y).y / lanes.height)) }
            onReleased: Store.setValue("audio/specShare", tl.share_)
            onDoubleClicked: { tl.share_ = 0.5; Store.setValue("audio/specShare", 0.5) }
            Rectangle { anchors.centerIn: parent; width: Theme.px(48); height: Theme.px(3); radius: height / 2; color: parent.pressed ? Theme.primary : parent.containsMouse ? Theme.textFaint : "transparent" }
        }

        // the selection
        Repeater {
            model: tl.range.end > tl.range.start ? tl.rows.length : 0
            delegate: Rectangle {
                required property int index
                readonly property var r: tl.rows[index] || ({ y: 0, h: 0, t: { id: 0 }, lane: "" })
                visible: tl.solo !== null || !tl.range.tracks.length || tl.range.tracks.indexOf(r.t.id) >= 0
                x: Math.max(-2, tl.xOf(tl.range.start)); width: Math.max(1, Math.min(lanes.width + 2, tl.xOf(tl.range.end)) - x)
                y: tl.solo ? 0 : r.y - tl.down; height: tl.solo ? lanes.height : r.h
                color: Theme.soft(Theme.textPrimary, 0.15)
                Rectangle { width: 1; height: parent.height; color: Theme.textPrimary; opacity: 0.75 }
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Theme.textPrimary; opacity: 0.75 }
            }
        }
        // what is marked in the spectrum
        Repeater {
            model: tl.spectral && tl.app.area && tl.app.area.track === tl.solo.id ? tl.solo.channels : 0
            delegate: Rectangle {
                required property int index
                readonly property real h: spec.height / (tl.solo ? tl.solo.channels : 1)
                readonly property var a: tl.app.area || ({ start: 0, end: 0, low: 0, high: 1 })
                x: tl.xOf(a.start); width: Math.max(2, (a.end - a.start) / tl.spp)
                y: tl.specY + index * h + tl.hzY(a.high, h); height: Math.max(2, tl.hzY(a.low, h) - tl.hzY(a.high, h))
                color: Theme.soft(Theme.textPrimary, 0.14); border.width: Theme.px(1.5); border.color: Theme.textPrimary; radius: 1
            }
        }
        Rectangle { visible: tl.snapped >= 0; x: Math.round(tl.xOf(tl.snapped)); width: 1; height: parent.height; color: Theme.yellow }

        Txt {
            visible: !tl.app.song.end && !tl.app.recording
            anchors.horizontalCenter: parent.horizontalCenter; y: Math.max(tl.allH - tl.down + Theme.px(28), parent.height * 0.42)
            text: "Drop audio files here, or record with Shift+Space"; color: Theme.textFaint
        }

        MouseArea {
            id: field
            anchors.fill: parent
            hoverEnabled: true; preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            property real x0; property real y0
            property bool went: false
            property var under: ({ r: null })
            readonly property bool inSpec: tl.spectral && mouseY > tl.specY
            cursorShape: {
                const m = tl.mode, u = under;
                if (m === "pan") return Qt.ClosedHandCursor;
                if (m === "trim" || u.edge && !inSpec && tl.tool !== "razor" && tl.tool !== "slip") return Qt.SizeHorCursor;
                if (inSpec) return tl.tool === "marquee" ? Qt.CrossCursor : Qt.IBeamCursor;
                if (tl.tool === "razor") return Qt.SplitHCursor;
                if (u.fade) return Qt.SizeHorCursor;
                if (u.point) return Qt.SizeAllCursor;
                if (u.line) return Qt.SizeVerCursor;
                if (tl.tool === "slip") return u.c ? Qt.SizeHorCursor : Qt.ArrowCursor;
                if (tl.tool === "move") return u.c ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor;
                return Qt.IBeamCursor;
            }
            function start(m, o) { tl.g = o; tl.dt = 0; tl.dr = 0; tl.mode = m }
            onPressed: (e) => {
                x0 = e.x; y0 = e.y; went = false;
                tl.app.back(true);
                if (e.button === Qt.MiddleButton) { start("pan", { west: tl.west, down: tl.down }); return }
                const inS = tl.spectral && e.y > tl.specY, u = inS ? { r: tl.rows[0] } : tl.hit(e.x, e.y), t = tl.timeAt(e.x);
                under = u;
                if (e.button === Qt.RightButton) {
                    if (u.point) { const c = u.c; tl.app.tweak({ "do": "env", clip: c.id, points: c.env.filter(p => p !== u.point) }, true); return }
                    if (u.c && !tl.app.chosenClips.has(u.c.id) && !(t >= tl.app.sel.start && t < tl.app.sel.end)) tl.app.select({ clips: [u.c.id] });
                    if (inS && tl.app.area) { tl.areaMenu(e.x, e.y); return }
                    const c = u.c || (inS ? tl.solo.clips.find(c => t >= c.start && t < c.start + c.length) : null);
                    if (c) tl.clipMenu(c, u.r, e.x, e.y); else tl.app.menuAt(field, e.x, e.y, [{ text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => { tl.app.select({ tracks: u.r ? [u.r.t.id] : [], start: Math.round(t), end: Math.round(t) }); tl.app.run("edit.paste", { at: Math.round(t) }) } }, { text: "import audio…", icon: "folder-open", run: () => { tl.app.seek(t); tl.app.chooseMedia() } }, { text: "add marker", icon: "bookmark-simple", key: "M", run: () => { tl.app.seek(t); tl.app.marker() } }].concat(tl.solo ? [] : [null], tl.solo ? [] : tl.newTracks()));
                    return;
                }
                if (inS && tl.tool === "marquee") { start("area", {}); return }
                if (inS) { rangeFrom(e, u, t); return }
                if (tl.tool === "razor") { if (u.c) { const at = tl.snap(t); tl.snapped = -1; tl.app.run("edit.separate", { at: at, tracks: e.modifiers & Qt.ShiftModifier ? tl.app.tracks.map(t => t.id) : [u.r.t.id] }) } return }
                if (u.point) { start("point", { c: u.c, i: u.c.env.indexOf(u.point), r: u.r }); return }
                if (u.line && e.modifiers & Qt.ControlModifier) { const c = u.c, p = [Math.round(t - c.start), tl.envAt(c.env, t - c.start)]; start("point", { c: c, add: p, r: u.r }); went = true; put(e); return }
                if (u.line) { start("line", { c: u.c, r: u.r, was: u.c.gain }); return }
                if (u.fade) { start("fade", { c: u.c, side: u.fade, len: u.fade === "in" ? u.c.fadeIn.length : u.c.fadeOut.length }); return }
                if (u.edge && tl.tool !== "slip" && !u.c.locked) { start("trim", { c: u.c, edge: u.edge, to: u.edge === "start" ? u.c.start : u.c.start + u.c.length }); return }
                if (tl.tool === "slip") { if (u.c && u.c.kind === "audio") start("slip", { c: u.c, offset: u.c.offset }); return }
                if (tl.tool === "move") {
                    if (!u.c) { if (u.r) tl.app.select({ tracks: [u.r.t.id], start: Math.round(t), end: Math.round(t) }); return }
                    let l = Array.from(tl.app.sel.clips);
                    if (e.modifiers & (Qt.ShiftModifier | Qt.ControlModifier)) { l = l.indexOf(u.c.id) >= 0 ? l.filter(i => i !== u.c.id) : l.concat([u.c.id]); tl.app.select({ clips: l }) }
                    else if (l.indexOf(u.c.id) < 0) { l = [u.c.id]; tl.app.select({ clips: l }) }
                    if (l.length && !u.c.locked) start("move", { c: u.c, ids: l, r: u.r });
                    return;
                }
                rangeFrom(e, u, t);
            }
            function rangeFrom(e, u, t) {
                if (!u.r) { tl.app.select({ tracks: [], start: Math.round(t), end: Math.round(t), clips: [] }); tl.app.seek(t); return }
                const grow = e.modifiers & Qt.ShiftModifier && (tl.app.ranged || tl.app.sel.tracks.length);
                const s = tl.app.sel, near = grow ? (tl.app.ranged ? (Math.abs(t - s.start) < Math.abs(t - s.end) ? s.end : s.start) : tl.app.now) : tl.snap(t);
                start("range", { t0: near, r: u.r });
                tl.snapped = -1;
                if (grow) { went = true; tl.draft = Object.assign(tl.app.range(near, t), { tracks: s.tracks.length ? Array.from(s.tracks) : [u.r.t.id] }) }
            }
            function put(e) {
                const g = tl.g, m = tl.mode, dx = (e.x - x0) * tl.spp;
                if (m === "pan") { tl.west = Math.max(0, g.west - dx); tl.down = Math.max(0, Math.min(tl.maxDown, g.down - (e.y - y0))); return }
                if (m === "range") { const t = tl.snap(tl.timeAt(Math.max(0, Math.min(width, e.x)))), r = tl.solo ? g.r : tl.rowAt(e.y) || g.r; tl.draft = Object.assign(tl.app.range(g.t0, t), { tracks: tl.tracksBetween(g.r, r) }); return }
                if (m === "area") {
                    const n = tl.solo.channels, h = spec.height / n, ch = Math.max(0, Math.min(n - 1, Math.floor((y0 - tl.specY) / h))), y = (v) => Math.max(0, Math.min(h, v - tl.specY - ch * h));
                    const a = tl.hzAt(y(y0), h), b = tl.hzAt(y(e.y), h);
                    tl.app.area = Object.assign(tl.app.range(tl.timeAt(x0), tl.timeAt(e.x)), { track: tl.solo.id, low: Math.round(Math.min(a, b)), high: Math.round(Math.max(a, b)) });
                    return;
                }
                if (m === "move") {
                    const c = g.c, but = { ids: new Set(g.ids) };
                    let to = c.start + dx;
                    const a = tl.snap(to, but), sa = tl.snapped, b = tl.snap(to + c.length, but) - c.length, sb = tl.snapped;
                    if (sa >= 0 && (sb < 0 || Math.abs(a - to) <= Math.abs(b - to))) { to = a; tl.snapped = sa } else if (sb >= 0) to = b; else tl.snapped = -1;
                    tl.dt = Math.round(Math.max(0, to)) - c.start;
                    const r = tl.rowAt(e.y); tl.dr = r && r.t.kind === g.r.t.kind ? tl.rows.indexOf(r) - tl.rows.indexOf(g.r) : tl.dr;
                    return;
                }
                if (m === "trim") {
                    const c = g.c, all = c.whole ? c.whole : Infinity, lo = Math.max(0, c.start - c.offset * c.stretch), hi = c.start + (all - c.offset) * c.stretch;
                    const t = tl.snap(tl.timeAt(e.x), { ids: new Set([c.id]) });
                    tl.g = Object.assign({}, g, { to: Math.round(g.edge === "start" ? Math.max(lo, Math.min(c.start + c.length - 16, t)) : Math.max(c.start + 16, Math.min(hi, t))) });
                    return;
                }
                if (m === "slip") { const c = g.c, need = c.length / c.stretch, o = Math.max(0, Math.min(Math.max(0, (c.whole || need) - need), Math.round(c.offset - dx / c.stretch))); tl.g = Object.assign({}, g, { offset: o }); return }
                if (m === "fade") { const c = g.c, t = tl.timeAt(e.x), n = g.side === "in" ? t - c.start : c.start + c.length - t; tl.g = Object.assign({}, g, { len: Math.round(Math.max(0, Math.min(c.length - (g.side === "in" ? c.fadeOut.length : c.fadeIn.length), n))) }); return }
                const top = tl.capOf(g.r), h = g.r.h - top, v = tl.gainAt(e.y + tl.down - g.r.y - top, h);
                if (m === "line") { tl.app.live("clip.gain", { clips: [g.c.id], db: Math.round((v - tl.envAt(g.c.env, tl.timeAt(x0) - g.c.start)) * 10) / 10 }, false); return }
                if (m === "point") {
                    const c = g.c, l = c.env.filter((p, i) => i !== g.i), at = Math.round(Math.max(0, Math.min(c.length, tl.timeAt(e.x) - c.start)));
                    l.push([at, Math.round((v - c.gain) * 10) / 10]);
                    tl.app.tweak({ "do": "env", clip: c.id, points: l }, false);
                }
            }
            onPositionChanged: (e) => {
                if (!tl.mode.length) { under = tl.spectral && e.y > tl.specY ? { r: tl.rows[0] } : tl.hit(e.x, e.y); return }
                if (!went && Math.hypot(e.x - x0, e.y - y0) < 4) return;
                went = true;
                put(e);
            }
            onReleased: (e) => {
                const m = tl.mode, g = tl.g, a = tl.app, dt = tl.dt, dr = tl.dr;
                const off = () => { tl.mode = ""; tl.g = ({}); tl.snapped = -1; tl.dt = 0; tl.dr = 0 };
                if (!m.length) return;
                if (went && m !== "pan" && m !== "area") put(e);
                if (m === "range") {
                    if (went && tl.draft && tl.draft.end > tl.draft.start) { const d = tl.draft; a.ask("run", { id: "edit.select", params: d }, () => { tl.draft = null }); if (!a.playing) a.seek(d.start) }
                    else { tl.draft = null; a.select({ tracks: [g.r.t.id], start: g.t0, end: g.t0, clips: [] }); a.seek(g.t0); a.area = null }
                    off();
                } else if (m === "move" && went) {
                    if (dt || dr) a.ask("run", { id: "edit.move_clips", params: Object.assign({ clips: g.ids, by: dt }, dr ? { track: tl.rows[Math.max(0, Math.min(tl.rows.length - 1, tl.rows.indexOf(g.r) + dr))].t.id } : {}) }, off); else off();
                    settleDrag.restart();
                } else if (m === "trim" && went) { const p = { clip: g.c.id }; p[g.edge] = tl.g.to; a.run("edit.trim_clip", p, off); settleDrag.restart() }
                else if (m === "slip" && went) { a.tweak({ "do": "slip", clip: g.c.id, offset: tl.g.offset }, true); settleDrag.restart() }
                else if (m === "fade" && went) { const c = g.c, was = g.side === "in" ? c.fadeIn : c.fadeOut; a.run("edit.fades_create", { clip: c.id, side: g.side, length: tl.g.len, shape: was.shape.toLowerCase(), curvature: was.bend }, off); settleDrag.restart() }
                else if ((m === "line" || m === "point") && went) { finish(e); off() }
                else { if (m === "area" && !went) a.area = null; if (m === "move" && !went && !(e.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))) { a.select({ clips: [g.c.id] }); if (!a.playing) a.seek(g.c.start) } off() }
            }
            // the last of a gesture, so that it is one step back
            function finish(e) { const s = tl.app.sliding, l = s.next || s.last; const g = tl.g, top = tl.capOf(g.r), h = g.r.h - top, v = tl.gainAt(e.y + tl.down - g.r.y - top, h); if (tl.mode === "line") tl.app.live("clip.gain", { clips: [g.c.id], db: Math.round((v - tl.envAt(g.c.env, tl.timeAt(x0) - g.c.start)) * 10) / 10 }, true); else { const c = g.c, q = c.env.filter((p, i) => i !== g.i); q.push([Math.round(Math.max(0, Math.min(c.length, tl.timeAt(e.x) - c.start))), Math.round((v - c.gain) * 10) / 10]); tl.app.tweak({ "do": "env", clip: c.id, points: q }, true) } }
            onCanceled: { tl.mode = ""; tl.g = ({}); tl.draft = null; tl.snapped = -1 }
            onDoubleClicked: (e) => {
                if (e.button !== Qt.LeftButton || tl.tool === "razor") return;
                const inS = tl.spectral && e.y > tl.specY, t = tl.timeAt(e.x), u = inS ? { r: tl.rows[0], c: tl.solo.clips.find(c => t >= c.start && t < c.start + c.length) } : tl.hit(e.x, e.y);
                tl.mode = "";
                if (u.fade || u.edge || u.point || !u.r) return;
                if (tl.solo) { if (u.c) tl.app.select({ clips: [u.c.id] }) } else if (u.r.t.kind === "audio") tl.app.focusOn(u.r.t.id);
            }
            function wheel_(w) {
                const d = w.pixelDelta.y || w.angleDelta.y / 2, h = w.pixelDelta.x || w.angleDelta.x / 2;
                if (w.modifiers & Qt.ControlModifier || tl.solo && !(w.modifiers & Qt.ShiftModifier) && !h) tl.zoomAt(Math.pow(1.0045, d), Math.max(0, Math.min(tl.lanesW, w.x)));
                else if (w.modifiers & Qt.ShiftModifier || h) tl.scrollTo(tl.west - (h || d) * tl.spp);
                else tl.down = Math.max(0, Math.min(tl.maxDown, tl.down - d));
            }
            onWheel: (w) => wheel_(w)
        }
        // what a drag has the engine do shows until it has: at most this long
        Timer { id: settleDrag; interval: 350; onTriggered: if (!field.pressed && tl.mode.length) { tl.mode = ""; tl.g = ({}); tl.dt = 0; tl.dr = 0; tl.snapped = -1 } }

        // the automation of the tracks
        Repeater {
            model: tl.solo ? 0 : tl.rows.length
            delegate: Loader {
                id: au
                required property int index
                readonly property var r: tl.rows[index] || ({ y: 0, h: 0, lane: "", t: null })
                active: r.lane.length > 0
                y: r.y + r.h - tl.down; width: lanes.width; height: tl.laneH
                sourceComponent: AutoLane { app: tl.app; line: tl; t: au.r.t; param: au.r.lane }
            }
        }
        Rectangle { id: playhead; x: Math.round(tl.xOf(tl.app.now)); width: Math.max(1, Theme.px(1)); height: parent.height; color: tl.app.recording ? Theme.red : Theme.textPrimary; visible: x >= 0 && x < parent.width }
    }
    Rectangle { visible: playhead.visible; x: lanes.x + playhead.x - width / 2 + 0.5; y: ruler.y + ruler.height - height; width: Theme.px(9); height: Theme.px(9); radius: Theme.px(2); rotation: 45; color: playhead.color; scale: 0.8 }
    C.ScrollBar { id: sb; anchors.right: parent.right; y: lanes.y; height: lanes.height; visible: tl.maxDown > 0; policy: C.ScrollBar.AsNeeded; size: lanes.height / (lanes.height + tl.maxDown); position: tl.down / (lanes.height + tl.maxDown); onPositionChanged: if (pressed) tl.down = position * (lanes.height + tl.maxDown); contentItem: Rectangle { implicitWidth: Theme.px(5); radius: width / 2; color: sb.pressed ? Theme.textMuted : Theme.line } }

    function areaMenu(x, y) {
        const a = app, q = a.area, go = (o) => { a.ask("restore", Object.assign({ tracks: [q.track] }, q, o)); a.area = null };
        a.menuAt(field, x, y, [{ text: "repair", icon: "=audiospectralrepair", run: () => go({ kind: "heal" }) }, { text: "delete", icon: "trash", key: "Delete", run: () => go({ kind: "gain" }) }, null].concat([-12, -6, 3, 6].map(n => ({ text: "gain " + a.dB(n, 0) + " dB", icon: "=audiogain", run: () => go({ kind: "gain", db: n }) })), [null, { text: "select time range", icon: "=audiotimeselection", run: () => a.select({ start: q.start, end: q.end, tracks: [q.track] }) }]));
    }
}
