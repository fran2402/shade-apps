"use strict";
// Weather fields over the map, for shade weather (loaded into common/web/map.html by WxMap.qml):
// a model field (temperature, wind, rain…) from an Open-Meteo grid over the view, drawn into an
// image the map lays under its names, one image per forecast hour; wind as particles drifting with
// it; the value under the pointer. The grid is even in Mercator y, so the image maps onto the map
// exactly. One request brings every field for 1.4× the view (Open-Meteo counts each grid point as a
// call, so switching fields costs none), again only when the view leaves that or zooms well in.
(function () {
    const s = window.shade;
    const NX = 15, NY = 11;               // grid points (Open-Meteo counts each as a call)
    const HOURS = 48;

    // colour ramps: [value, css colour]; values metric (°C, km/h, mm/h, %, hPa, J/kg, m, cm/h)
    const FIELDS = {
        temp: { vars: ["temperature_2m"], ramp: [[-30, "#5b2a86"], [-20, "#3d55c4"], [-10, "#3b9ad9"], [0, "#86d4e8"], [5, "#a3e0b2"], [10, "#d9ee8a"], [15, "#f9e27b"], [20, "#f8b55a"], [25, "#f0803c"], [30, "#e04a2f"], [40, "#9c1d3c"]], alpha: 0.62 },
        feels: { vars: ["apparent_temperature"], ramp: null, like: "temp", alpha: 0.62 },
        dew: { vars: ["dew_point_2m"], ramp: null, like: "temp", alpha: 0.62 },
        wind: { vars: ["wind_speed_10m", "wind_direction_10m"], ramp: [[0, "#e6f0f5"], [10, "#a8d5e8"], [20, "#72c3b0"], [35, "#c5d96b"], [50, "#f5c84a"], [70, "#f08a3a"], [90, "#d94a3c"], [120, "#9b2a6e"], [160, "#5c1f7a"]], alpha: 0.6, flow: true },
        gust: { vars: ["wind_gusts_10m", "wind_direction_10m"], ramp: null, like: "wind", alpha: 0.6, flow: true },
        rain: { vars: ["precipitation"], ramp: [[0, "rgba(0,0,0,0)"], [0.09, "rgba(0,0,0,0)"], [0.1, "rgba(110,180,240,0.45)"], [0.5, "#64b0ea"], [1, "#3a86d6"], [2, "#2f9e5b"], [5, "#f1d43b"], [10, "#f08a2c"], [20, "#d63b2f"], [50, "#a02a8c"]], alpha: 0.75 },
        snow: { vars: ["snowfall"], ramp: [[0, "rgba(0,0,0,0)"], [0.04, "rgba(0,0,0,0)"], [0.05, "rgba(200,215,255,0.5)"], [0.5, "#9fb8ff"], [1, "#6f88f0"], [3, "#5368e6"], [5, "#7d3fd1"]], alpha: 0.8 },
        cloud: { vars: ["cloud_cover"], ramp: [[0, "rgba(70,80,95,0)"], [20, "rgba(70,80,95,0.08)"], [100, "rgba(70,80,95,0.78)"]], alpha: 1 },
        humidity: { vars: ["relative_humidity_2m"], ramp: [[0, "#e3b76f"], [30, "#f0e2ad"], [55, "#c9e8c4"], [75, "#7cc3dc"], [90, "#3f86c8"], [100, "#2b4fa3"]], alpha: 0.6 },
        pressure: { vars: ["pressure_msl"], ramp: [[970, "#6a3d9a"], [990, "#3f7fc4"], [1005, "#9fd6e8"], [1013, "#f2f2e8"], [1020, "#f6d58c"], [1030, "#ef9a4e"], [1045, "#c4472f"]], alpha: 0.6, isobars: 4 },
        cape: { vars: ["cape"], ramp: [[0, "rgba(0,0,0,0)"], [50, "rgba(0,0,0,0)"], [100, "rgba(240,230,120,0.4)"], [500, "#f5d24a"], [1000, "#f39a35"], [2000, "#e0442f"], [3500, "#a3226e"]], alpha: 0.75 },
        visibility: { vars: ["visibility"], ramp: [[0, "rgba(95,95,110,0.9)"], [1000, "rgba(120,120,135,0.65)"], [5000, "rgba(150,150,160,0.25)"], [10000, "rgba(150,150,160,0)"]], alpha: 1 }
    };
    for (const k in FIELDS) if (!FIELDS[k].ramp) FIELDS[k].ramp = FIELDS[FIELDS[k].like].ramp;
    const ALL = [...new Set(Object.values(FIELDS).flatMap(f => f.vars))];

    // data: every variable for the area fetched; grid: the shown field's slice of it
    const st = { field: null, hour: 0, data: null, grid: null, area: null, fetching: null, flow: true, canvas: null };

    // Mercator helpers
    const my = lat => Math.log(Math.tan(Math.PI / 4 + lat * Math.PI / 360));
    const lat = y => (2 * Math.atan(Math.exp(y)) - Math.PI / 2) * 180 / Math.PI;

    function parseColour(c) {
        const ctx = parseColour.ctx || (parseColour.ctx = document.createElement("canvas").getContext("2d", { willReadFrequently: true }));
        ctx.clearRect(0, 0, 1, 1);
        ctx.fillStyle = "#000"; ctx.fillStyle = c;
        ctx.fillRect(0, 0, 1, 1);
        const d = ctx.getImageData(0, 0, 1, 1).data;
        return [d[0], d[1], d[2], d[3] / 255];
    }
    const rampCache = {};
    function rampOf(name) {
        if (rampCache[name]) return rampCache[name];
        return rampCache[name] = FIELDS[name].ramp.map(r => [r[0], parseColour(r[1])]);
    }
    function colourAt(ramp, v) {
        if (v <= ramp[0][0]) return ramp[0][1];
        for (let i = 1; i < ramp.length; i++) {
            if (v <= ramp[i][0]) {
                const a = ramp[i - 1], b = ramp[i], t = (v - a[0]) / (b[0] - a[0]);
                return [0, 1, 2, 3].map(k => a[1][k] + (b[1][k] - a[1][k]) * t);
            }
        }
        return ramp[ramp.length - 1][1];
    }

    // ── the grid: fetch
    function wanted() {
        const b = s.map.getBounds();
        const w = b.getWest(), e = b.getEast(), n = Math.min(84, b.getNorth()), so = Math.max(-84, b.getSouth());
        const dx = (e - w) * 0.2, yn = my(n), ys = my(so), dy = (yn - ys) * 0.2;
        return { w: Math.max(-180, w - dx), e: Math.min(180, e + dx), yn: Math.min(my(85), yn + dy), ys: Math.max(my(-85), ys - dy) };
    }
    function inside(a, b) { return a && b.w >= a.w && b.e <= a.e && b.yn <= a.yn && b.ys >= a.ys }
    function fetchGrid(force) {
        if (!st.field) return;
        const b = s.map.getBounds();
        const view = { w: b.getWest(), e: b.getEast(), yn: my(Math.min(84, b.getNorth())), ys: my(Math.max(-84, b.getSouth())) };
        // the view inside the fetched area, not zoomed far in from it: keep what we have
        const have = st.data && st.data.area;
        if (!force && inside(have, view) && (view.e - view.w) > (have.e - have.w) * 0.3) return;
        const a = wanted();
        const lats = [], lons = [];
        for (let j = 0; j < NY; j++) for (let i = 0; i < NX; i++) {
            lats.push(lat(a.yn - (a.yn - a.ys) * j / (NY - 1)).toFixed(3));
            lons.push((a.w + (a.e - a.w) * i / (NX - 1)).toFixed(3));
        }
        const key = JSON.stringify(a);
        if (st.fetching === key) return;
        st.fetching = key;
        s.send("wxLoading", { on: true });
        const url = "https://api.open-meteo.com/v1/forecast?latitude=" + lats.join(",") + "&longitude=" + lons.join(",")
                  + "&hourly=" + ALL.join(",") + "&forecast_hours=" + HOURS + "&timezone=GMT&cell_selection=nearest";
        fetch(url).then(r => r.ok ? r.json() : Promise.reject(r.status === 429 ? "busy, try again in a minute" : r.status)).then(d => {
            if (st.fetching !== key) return;
            st.fetching = null;
            const list = Array.isArray(d) ? d : [d];
            const times = list[0].hourly.time, v = {};
            for (const name of ALL) {
                v[name] = [];
                for (let h = 0; h < times.length; h++) {
                    const arr = new Float32Array(NX * NY);
                    list.forEach((p, k) => { const x = p.hourly[name] ? p.hourly[name][h] : null; arr[k] = x === null || x === undefined ? NaN : x; });
                    v[name].push(arr);
                }
            }
            st.data = { area: a, times: times.map(t => Date.parse(t + ":00Z")), v: v };
            s.send("wxLoading", { on: false });
            useField();
        }).catch(err => {
            if (st.fetching !== key) return;
            st.fetching = null;
            s.send("wxLoading", { on: false, error: "couldn't load the model (" + err + ")" });
        });
    }
    // the shown field from the data: its image, its hours to the timeline
    function useField() {
        if (!st.field || !st.data) return;
        const f = FIELDS[st.field];
        st.grid = { field: st.field, vals: st.data.v[f.vars[0]], dirs: f.vars[1] ? st.data.v[f.vars[1]] : null };
        st.area = st.data.area;
        s.send("wxTimes", { field: st.field, times: st.data.times, ramp: f.ramp });
        draw();
    }

    // a grid value at a point (bilinear); NaN outside
    function sample(arr, lon, la) {
        const a = st.area;
        const fx = (lon - a.w) / (a.e - a.w) * (NX - 1), fy = (a.yn - my(la)) / (a.yn - a.ys) * (NY - 1);
        if (fx < 0 || fy < 0 || fx > NX - 1 || fy > NY - 1) return NaN;
        const i = Math.min(NX - 2, Math.floor(fx)), j = Math.min(NY - 2, Math.floor(fy)), tx = fx - i, ty = fy - j;
        const v00 = arr[j * NX + i], v10 = arr[j * NX + i + 1], v01 = arr[(j + 1) * NX + i], v11 = arr[(j + 1) * NX + i + 1];
        return (v00 * (1 - tx) + v10 * tx) * (1 - ty) + (v01 * (1 - tx) + v11 * tx) * ty;
    }
    // wind as u, v at a point (km/h): direction is where it comes from
    function windAt(lon, la) {
        const g = st.grid, h = st.hour;
        const sp = sample(g.vals[h], lon, la);
        if (isNaN(sp)) return null;
        // the direction by its vector, so 350° and 10° average to north
        const a = st.area;
        const fx = (lon - a.w) / (a.e - a.w) * (NX - 1), fy = (a.yn - my(la)) / (a.yn - a.ys) * (NY - 1);
        const i = Math.min(NX - 1, Math.round(fx)), j = Math.min(NY - 1, Math.round(fy));
        const d = g.dirs[h][j * NX + i] * Math.PI / 180;
        return [-sp * Math.sin(d), -sp * Math.cos(d)];
    }

    // ── the image for the hour shown
    function draw() {
        const g = st.grid;
        if (!g || !s.map) return;
        const name = g.field, ramp = rampOf(name), alpha = FIELDS[name].alpha;
        const W = 720, H = Math.round(W * (st.area.yn - st.area.ys) / ((st.area.e - st.area.w) * Math.PI / 180));
        const c = st.canvas || (st.canvas = document.createElement("canvas"));
        c.width = W; c.height = Math.max(16, Math.min(1080, H));
        const ctx = c.getContext("2d"), img = ctx.createImageData(c.width, c.height), px = img.data;
        const vals = g.vals[Math.min(st.hour, g.vals.length - 1)];
        for (let y = 0; y < c.height; y++) {
            const fy = y / (c.height - 1) * (NY - 1), j = Math.min(NY - 2, Math.floor(fy)), ty = fy - j;
            for (let x = 0; x < c.width; x++) {
                const fx = x / (c.width - 1) * (NX - 1), i = Math.min(NX - 2, Math.floor(fx)), tx = fx - i;
                const v = (vals[j * NX + i] * (1 - tx) + vals[j * NX + i + 1] * tx) * (1 - ty) + (vals[(j + 1) * NX + i] * (1 - tx) + vals[(j + 1) * NX + i + 1] * tx) * ty;
                const o = (y * c.width + x) * 4;
                if (isNaN(v)) { px[o + 3] = 0; continue; }
                const col = colourAt(ramp, v);
                px[o] = col[0]; px[o + 1] = col[1]; px[o + 2] = col[2]; px[o + 3] = col[3] * alpha * 255;
            }
        }
        ctx.putImageData(img, 0, 0);
        if (FIELDS[name].isobars) isobars(ctx, c.width, c.height, vals, FIELDS[name].isobars);
        const a = st.area, n = lat(a.yn), so = lat(a.ys);
        const coords = [[a.w, n], [a.e, n], [a.e, so], [a.w, so]];
        const url = c.toDataURL("image/png");
        const m = s.map;
        if (m.getSource("wx")) m.getSource("wx").updateImage({ url: url, coordinates: coords });
        else {
            m.addSource("wx", { type: "image", url: url, coordinates: coords });
            m.addLayer({ id: "wx", type: "raster", source: "wx", paint: { "raster-fade-duration": 0, "raster-resampling": "linear" } }, firstLabel());
        }
        flowReset();
    }
    // lines of equal pressure every `step` hPa: marching squares on the grid, drawn into the image
    function isobars(ctx, W, H, vals, step) {
        ctx.strokeStyle = "rgba(60,60,70,0.55)";
        ctx.lineWidth = 1.2;
        ctx.font = "600 10px sans-serif";
        ctx.fillStyle = "rgba(40,40,50,0.8)";
        const sx = W / (NX - 1), sy = H / (NY - 1);
        let lo = Infinity, hi = -Infinity;
        for (const v of vals) if (!isNaN(v)) { lo = Math.min(lo, v); hi = Math.max(hi, v); }
        for (let lv = Math.ceil(lo / step) * step; lv <= hi; lv += step) {
            let labelled = false;
            ctx.beginPath();
            for (let j = 0; j < NY - 1; j++) for (let i = 0; i < NX - 1; i++) {
                const v = [vals[j * NX + i], vals[j * NX + i + 1], vals[(j + 1) * NX + i + 1], vals[(j + 1) * NX + i]];
                const p = [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]];
                const pts = [];
                for (let k = 0; k < 4; k++) {
                    const a = v[k], b = v[(k + 1) % 4];
                    if ((a < lv) !== (b < lv)) {
                        const t = (lv - a) / (b - a), pa = p[k], pb = p[(k + 1) % 4];
                        pts.push([(pa[0] + (pb[0] - pa[0]) * t) * sx, (pa[1] + (pb[1] - pa[1]) * t) * sy]);
                    }
                }
                for (let k = 0; k + 1 < pts.length; k += 2) { ctx.moveTo(pts[k][0], pts[k][1]); ctx.lineTo(pts[k + 1][0], pts[k + 1][1]); }
                if (!labelled && pts.length && i === Math.floor(NX / 2)) { ctx.fillText(lv, pts[0][0] + 3, pts[0][1] - 3); labelled = true; }
            }
            ctx.stroke();
        }
    }
    function firstLabel() {
        for (const l of s.map.getStyle().layers) if (l.type === "symbol") return l.id;
        return undefined;
    }
    function clear() {
        const m = s.map;
        if (m.getLayer("wx")) m.removeLayer("wx");
        if (m.getSource("wx")) m.removeSource("wx");
        st.grid = null;
        flowReset();
    }

    // ── wind flow: particles that drift with the wind and leave a fading trail
    const flow = { cv: null, ctx: null, parts: [], raf: 0 };
    function flowCanvas() {
        if (flow.cv) return flow.cv;
        const cv = flow.cv = document.createElement("canvas");
        cv.className = "overlay";
        s.map.getContainer().appendChild(cv);
        flow.ctx = cv.getContext("2d");
        return cv;
    }
    function flowReset() {
        const on = st.flow && st.grid && FIELDS[st.grid.field].flow;
        if (!on) { if (flow.cv) flow.ctx.clearRect(0, 0, flow.cv.width, flow.cv.height); cancelAnimationFrame(flow.raf); flow.raf = 0; return; }
        const cv = flowCanvas(), r = window.devicePixelRatio || 1, m = s.map.getContainer();
        cv.width = m.clientWidth * r; cv.height = m.clientHeight * r;
        cv.style.width = m.clientWidth + "px"; cv.style.height = m.clientHeight + "px";
        flow.ctx.setTransform(r, 0, 0, r, 0, 0);
        const n = Math.round(m.clientWidth * m.clientHeight / 900);
        flow.parts = [];
        for (let i = 0; i < n; i++) flow.parts.push(spawn());
        if (!flow.raf) flow.raf = requestAnimationFrame(step);
    }
    function spawn() {
        const m = s.map.getContainer();
        return { x: Math.random() * m.clientWidth, y: Math.random() * m.clientHeight, age: Math.floor(Math.random() * 80) };
    }
    function step() {
        flow.raf = 0;
        if (!st.grid || !FIELDS[st.grid.field].flow || !st.flow) return;
        const ctx = flow.ctx, m = s.map, W = m.getContainer().clientWidth, H = m.getContainer().clientHeight;
        ctx.globalCompositeOperation = "destination-in";
        ctx.fillStyle = "rgba(0,0,0,0.9)";
        ctx.fillRect(0, 0, W, H);
        ctx.globalCompositeOperation = "source-over";
        ctx.strokeStyle = "rgba(35,40,55,0.55)";
        ctx.lineWidth = 1.1;
        ctx.beginPath();
        // speed: a pixel offset per frame for 1 km/h, so the flow looks the same at every zoom
        const k = 0.045;
        for (const p of flow.parts) {
            const ll = m.unproject([p.x, p.y]);
            const w = windAt(ll.lng, ll.lat);
            if (!w || p.age++ > 90) { Object.assign(p, spawn(), { age: 0 }); continue; }
            const nx = p.x + w[0] * k, ny = p.y - w[1] * k;
            ctx.moveTo(p.x, p.y);
            ctx.lineTo(nx, ny);
            p.x = nx; p.y = ny;
            if (nx < 0 || ny < 0 || nx > W || ny > H) Object.assign(p, spawn(), { age: 0 });
        }
        ctx.stroke();
        flow.raf = requestAnimationFrame(step);
    }

    Object.assign(s.fns, {
        wxField(name) {
            if (name === st.field) return;
            st.field = name;
            clear();
            if (!name) return;
            if (st.data) useField();
            fetchGrid(false);            // only if the view left the data's area
        },
        wxHour(h) { st.hour = h; draw(); },
        wxFlow(on) { st.flow = on; flowReset(); },
        wxRefresh() { fetchGrid(true); }
    });
    const hookUp = () => {
        const m = s.map;
        m.on("moveend", () => { if (st.field) fetchGrid(false); flowReset(); });
        m.on("movestart", () => { if (flow.cv) flow.ctx.clearRect(0, 0, flow.cv.width, flow.cv.height); });
        m.on("resize", flowReset);
        m.on("mousemove", e => {
            if (!st.grid) return;
            const v = sample(st.grid.vals[st.hour], e.lngLat.lng, e.lngLat.lat);
            s.send("wxValue", { v: isNaN(v) ? null : v, x: e.point.x, y: e.point.y, dir: st.grid.dirs ? (() => { const w = windAt(e.lngLat.lng, e.lngLat.lat); return w ? (Math.atan2(-w[0], -w[1]) * 180 / Math.PI + 360) % 360 : null })() : null });
        });
        m.on("mouseout", () => s.send("wxValue", { v: null }));
    };
    // after a style change the image goes with it: draw it again
    const before = s.afterStyle;
    s.afterStyle = () => { if (before) before(); if (st.grid) draw(); };
    if (s.map) hookUp(); else {
        const init = s.fns.init;
        s.fns.init = function (o) { init(o); hookUp(); };
    }
})();
