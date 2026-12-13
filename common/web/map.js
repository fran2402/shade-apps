"use strict";
// The map page behind WebMap.qml: MapLibre GL over OpenFreeMap's vector tiles (light styles, no key).
// QML calls shade.call({ fn, args }) (queued until the page is up); the page answers through the
// web channel's `bridge` object: bridge.event(json) with { type, ... }.
// What it draws, besides the style: raster overlays (trails, railways, transit), 3D terrain, lines
// (routes, measurements), fills, HTML markers, and timed raster series (radar, satellite frames).
// Extra scripts (the weather layers) add functions to `shade.fns` and use `shade.map`.

const shade = window.shade = {
    map: null,
    styled: false,       // the style is in (style.load): our layers can go on. Not isStyleLoaded(): that is false while any tile loads
    bridge: null,
    fns: {},
    state: { style: "liberty", rasters: [], terrain: false, lines: {}, fills: {}, series: {}, buildings: true },
    accent: "#4d8fc4",
    ink: "#ffffff",
    send(type, data) { if (this.bridge) this.bridge.event(JSON.stringify(Object.assign({ type: type }, data || {}))); },
    call(msg) {
        const f = this.fns[msg.fn];
        if (!f) { console.warn("shade map: no function " + msg.fn); return; }
        try { return f.apply(null, msg.args || []); } catch (e) { console.warn("shade map: " + msg.fn + ": " + e + "\n" + e.stack); }
    }
};

const STYLES = {
    liberty: "https://tiles.openfreemap.org/styles/liberty",
    bright: "https://tiles.openfreemap.org/styles/bright",
    positron: "https://tiles.openfreemap.org/styles/positron",
    satellite: "https://tiles.openfreemap.org/styles/liberty"       // + imagery under the roads and names
};
const IMAGERY = "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}";
const DEM = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png";

function firstSymbol() {
    for (const l of shade.map.getStyle().layers) if (l.type === "symbol") return l.id;
    return undefined;
}
function throttle(fn, ms) {
    let last = 0, timer = null;
    return function () {
        const now = Date.now(), args = arguments;
        if (now - last >= ms) { last = now; fn.apply(null, args); }
        else { clearTimeout(timer); timer = setTimeout(() => { last = Date.now(); fn.apply(null, args); }, ms - (now - last)); }
    };
}

// ── after every style load: everything ours goes back on
function restore() {
    const m = shade.map, st = shade.state;
    shade.styled = true;
    if (st.style === "satellite") {
        m.addSource("imagery", { type: "raster", tiles: [IMAGERY], tileSize: 256, maxzoom: 19, attribution: "Imagery © Esri, Maxar, Earthstar Geographics" });
        // the imagery replaces the ground: fills go, roads and names stay over it
        let firstLine = undefined;
        for (const l of m.getStyle().layers) {
            if (l.type === "fill" || l.type === "fill-extrusion" || l.type === "background" || l.type === "hillshade" || l.type === "raster") m.setLayoutProperty(l.id, "visibility", "none");
            if (!firstLine && l.type === "line") firstLine = l.id;
        }
        m.addLayer({ id: "imagery", type: "raster", source: "imagery" }, firstLine);
        for (const l of m.getStyle().layers)
            if (l.type === "symbol" && l.paint) {
                try { m.setPaintProperty(l.id, "text-halo-color", "rgba(0,0,0,0.75)"); m.setPaintProperty(l.id, "text-color", "#ffffff"); } catch (e) {}
            }
    }
    if (!st.buildings) for (const l of m.getStyle().layers) if (l.type === "fill-extrusion") m.setLayoutProperty(l.id, "visibility", "none");
    applyRasters(true);
    applyTerrain();
    for (const id in st.series) applySeries(id, true);
    for (const id in st.fills) applyFill(id);
    for (const id in st.lines) applyLines(id);
    if (shade.afterStyle) shade.afterStyle();
}

// ── raster overlays: [{ id, tiles: [url], tileSize, maxzoom, opacity, attribution }]
function applyRasters(fresh) {
    const m = shade.map, list = shade.state.rasters, below = firstSymbol();
    for (const l of m.getStyle().layers)
        if (l.id.startsWith("ov-") && !list.some(r => "ov-" + r.id === l.id)) { m.removeLayer(l.id); m.removeSource(l.id); }
    for (const r of list) {
        const id = "ov-" + r.id;
        if (!m.getSource(id)) {
            m.addSource(id, { type: "raster", tiles: r.tiles, tileSize: r.tileSize || 256, maxzoom: r.maxzoom || 19, attribution: r.attribution || "" });
            m.addLayer({ id: id, type: "raster", source: id, paint: { "raster-opacity": r.opacity === undefined ? 1 : r.opacity } }, r.top ? undefined : below);
        } else m.setPaintProperty(id, "raster-opacity", r.opacity === undefined ? 1 : r.opacity);
    }
}

// ── 3D terrain and relief shading
function applyTerrain() {
    const m = shade.map, on = shade.state.terrain;
    if (on && !m.getSource("dem")) {
        m.addSource("dem", { type: "raster-dem", tiles: [DEM], encoding: "terrarium", tileSize: 256, maxzoom: 14, attribution: "Terrain: Mapzen, AWS" });
        m.addSource("dem-shade", { type: "raster-dem", tiles: [DEM], encoding: "terrarium", tileSize: 256, maxzoom: 14 });
        m.addLayer({ id: "relief", type: "hillshade", source: "dem-shade", paint: { "hillshade-exaggeration": 0.45, "hillshade-shadow-color": "rgba(60,50,40,0.55)" } }, firstSymbol());
        m.setTerrain({ source: "dem", exaggeration: 1.4 });
    } else if (!on && m.getSource("dem")) {
        m.setTerrain(null);
        m.removeLayer("relief");
        m.removeSource("dem-shade");
        m.removeSource("dem");
    }
}

// ── lines: id → [{ coords: [[lon, lat]…], color, width, casing, dash, opacity }]
function applyLines(id) {
    const m = shade.map, feats = shade.state.lines[id] || [];
    const data = { type: "FeatureCollection", features: feats.map((f, i) => ({
        type: "Feature", geometry: { type: "LineString", coordinates: f.coords },
        properties: { color: f.color || shade.accent, width: f.width || 5, casing: f.casing || "", cw: (f.width || 5) + 4, opacity: f.opacity === undefined ? 1 : f.opacity, z: f.z || i, dash: !!f.dash }
    })) };
    const sid = "ln-" + id;
    if (m.getSource(sid)) { m.getSource(sid).setData(data); return; }
    m.addSource(sid, { type: "geojson", data: data, lineMetrics: true });
    const layout = { "line-join": "round", "line-cap": "round", "line-sort-key": ["get", "z"] };
    m.addLayer({ id: sid + "-casing", type: "line", source: sid, layout: layout, filter: ["!=", ["get", "casing"], ""],
                 paint: { "line-color": ["get", "casing"], "line-width": ["get", "cw"], "line-opacity": ["get", "opacity"] } }, firstSymbol());
    m.addLayer({ id: sid, type: "line", source: sid, layout: layout, filter: ["!", ["get", "dash"]],
                 paint: { "line-color": ["get", "color"], "line-width": ["get", "width"], "line-opacity": ["get", "opacity"] } }, firstSymbol());
    m.addLayer({ id: sid + "-dash", type: "line", source: sid, layout: { "line-join": "round" }, filter: ["get", "dash"],
                 paint: { "line-color": ["get", "color"], "line-width": ["get", "width"], "line-dasharray": [2, 1.5] } });
}
// ── fills: id → { coords: [[lon, lat]…] (a ring), color, opacity }
function applyFill(id) {
    const m = shade.map, f = shade.state.fills[id], sid = "fl-" + id;
    const data = f && f.coords.length > 2 ? { type: "Feature", geometry: { type: "Polygon", coordinates: [f.coords.concat([f.coords[0]])] }, properties: {} }
                                        : { type: "FeatureCollection", features: [] };
    if (m.getSource(sid)) { m.getSource(sid).setData(data); if (f) m.setPaintProperty(sid, "fill-color", f.color); return; }
    m.addSource(sid, { type: "geojson", data: data });
    m.addLayer({ id: sid, type: "fill", source: sid, paint: { "fill-color": f ? f.color : "#000", "fill-opacity": f && f.opacity !== undefined ? f.opacity : 0.18 } }, firstSymbol());
}

// ── timed raster series (radar, satellite): every frame its own layer, all loaded, one shown
function applySeries(id, fresh) {
    const m = shade.map, s = shade.state.series[id];
    for (const l of m.getStyle().layers.slice())
        if (l.id.startsWith("sr-" + id + "-") && (!s || !s.frames.some(f => "sr-" + id + "-" + f.key === l.id))) { m.removeLayer(l.id); m.removeSource(l.id); }
    if (!s) return;
    const below = s.top ? undefined : firstSymbol();
    // the frame shown first, then back in time: tiles load in the order their sources are added
    const order = s.frames.map((f, i) => i).sort((a, b) => (a === s.index ? -1 : b === s.index ? 1 : b - a));
    order.forEach(i => {
        const f = s.frames[i];
        const lid = "sr-" + id + "-" + f.key;
        if (!m.getSource(lid)) {
            m.addSource(lid, { type: "raster", tiles: [f.url], tileSize: s.tileSize || 256, maxzoom: s.maxzoom || 12, attribution: s.attribution || "" });
            m.addLayer({ id: lid, type: "raster", source: lid, paint: { "raster-opacity": 0, "raster-fade-duration": 0, "raster-resampling": "linear" } }, below);
        }
        m.setPaintProperty(lid, "raster-opacity", i === s.index ? s.opacity : 0);
    });
}

// ── markers: group → [{ id, lat, lon, kind (pin, num, star, me, start, stop, place, dot), label, text, lifted }]
const markers = {};
function pinSvg(color) {
    return '<svg class="mk-pin" viewBox="0 0 28 38" xmlns="http://www.w3.org/2000/svg"><path d="M14 37s12-12.6 12-22A12 12 0 0 0 2 15c0 9.4 12 22 12 22z" fill="'
         + color + '" stroke="#fff" stroke-width="2"/><circle cx="14" cy="15" r="4.6" fill="#fff"/></svg>';
}
function makeMarker(group, it) {
    const el = document.createElement("div");
    el.className = "mk";
    let anchor = "center";
    switch (it.kind) {
    case "pin": el.innerHTML = pinSvg(it.color || "#d93025"); anchor = "bottom"; break;
    case "num": el.className += " mk-num"; el.textContent = it.label || ""; anchor = "bottom"; break;
    case "star": el.className += " mk-star"; el.textContent = "★"; break;
    case "me": el.className += " mk-me"; break;
    case "start": el.className += " mk-start"; break;
    case "stop": el.className += " mk-stop"; el.textContent = it.label || ""; break;
    case "place": el.className += " mk-place"; break;
    default: el.className += " mk-dot";
    }
    if (it.text) { const t = document.createElement("div"); t.className = "mk-label"; t.textContent = it.text; el.appendChild(t); el.style.position = "relative"; }
    if (it.lifted) el.classList.add("lifted");
    el.addEventListener("click", ev => { ev.stopPropagation(); shade.send("marker", { group: group, id: it.id }); });
    el.addEventListener("mouseenter", () => shade.send("markerHover", { group: group, id: it.id, on: true }));
    el.addEventListener("mouseleave", () => shade.send("markerHover", { group: group, id: it.id, on: false }));
    const mk = new maplibregl.Marker({ element: el, anchor: anchor, draggable: !!it.draggable }).setLngLat([it.lon, it.lat]);
    mk.on("dragend", () => { const p = mk.getLngLat(); shade.send("markerDrag", { group: group, id: it.id, lat: p.lat, lon: p.lng }); });
    return mk.addTo(shade.map);
}

// ── what QML can call
Object.assign(shade.fns, {
    init(o) {
        shade.accent = o.accent || shade.accent;
        shade.ink = o.ink || shade.ink;
        document.documentElement.style.setProperty("--accent", shade.accent);
        document.documentElement.style.setProperty("--ink", shade.ink);
        document.documentElement.style.setProperty("--font", "'" + (o.font || "sans-serif") + "'");
        shade.state.style = o.style || "liberty";
        // tiles are decoded and laid out in workers: MapLibre starts one, so a screenful queued behind it
        maplibregl.setWorkerCount(Math.max(2, Math.min(6, (navigator.hardwareConcurrency || 4) / 2)));
        maplibregl.setMaxParallelImageRequests(32);
        const m = shade.map = new maplibregl.Map({
            container: "map", style: STYLES[shade.state.style] || STYLES.liberty,
            center: [o.lon || 0, o.lat || 30], zoom: o.zoom === undefined ? 3 : o.zoom,
            bearing: o.bearing || 0, pitch: o.pitch || 0, maxPitch: 75,
            attributionControl: { compact: false }, fadeDuration: 150,
            dragRotate: o.rotate !== false, pitchWithRotate: o.rotate !== false, touchPitch: o.rotate !== false,
            canvasContextAttributes: { antialias: true }
        });
        if (o.rotate === false) m.touchZoomRotate.disableRotation();
        m.on("style.load", restore);
        const view = () => {
            const c = m.getCenter(), b = m.getBounds();
            return { lat: c.lat, lon: c.lng, zoom: m.getZoom(), bearing: m.getBearing(), pitch: m.getPitch(),
                     s: b.getSouth(), w: b.getWest(), n: b.getNorth(), e: b.getEast() };
        };
        m.on("move", throttle(() => shade.send("move", view()), 50));
        m.on("moveend", () => shade.send("view", view()));
        m.on("load", () => { shade.send("view", view()); shade.send("loaded"); });
        m.on("click", e => {
            // a POI under the click: its name and kind, from the vector tiles
            let poi = null;
            const hits = m.queryRenderedFeatures(e.point).filter(f => f.properties && f.properties.name && (f.layer.type === "symbol"));
            if (hits.length) {
                const f = hits[0], p = f.properties;
                const g = f.geometry && f.geometry.type === "Point" ? f.geometry.coordinates : null;
                poi = { name: p["name:latin"] || p.name, cls: p.class || "", sub: p.subclass || "", layer: f.layer.id, lat: g ? g[1] : e.lngLat.lat, lon: g ? g[0] : e.lngLat.lng };
            }
            shade.send("click", { lat: e.lngLat.lat, lon: e.lngLat.lng, poi: poi });
        });
        m.on("mousemove", throttle(e => shade.send("pointer", { lat: e.lngLat.lat, lon: e.lngLat.lng }), 80));
        m.on("mouseout", () => shade.send("pointer", { out: true }));
        m.on("contextmenu", e => { e.preventDefault(); shade.send("contextmenu", { lat: e.lngLat.lat, lon: e.lngLat.lng, x: e.point.x, y: e.point.y }); });
        m.on("dblclick", e => shade.send("dblclick", { lat: e.lngLat.lat, lon: e.lngLat.lng }));
        // icons the style names but its sprite lacks: an empty one, not a warning per tile
        m.on("styleimagemissing", e => { if (!m.hasImage(e.id)) m.addImage(e.id, { width: 1, height: 1, data: new Uint8Array(4) }); });
        m.on("error", e => console.warn("map: " + (e.error && e.error.message)));
    },
    setStyle(name) {
        if (name === shade.state.style) return;
        shade.state.style = name;
        shade.styled = false;        // until style.load: what's set meanwhile waits for restore()
        shade.map.setStyle(STYLES[name] || STYLES.liberty, { diff: false });
    },
    setBuildings(on) {
        shade.state.buildings = on;
        for (const l of shade.map.getStyle().layers) if (l.type === "fill-extrusion") shade.map.setLayoutProperty(l.id, "visibility", on ? "visible" : "none");
    },
    setRasters(list) { shade.state.rasters = list; if (shade.styled) applyRasters(); },
    setTerrain(on) { shade.state.terrain = on; if (shade.styled) applyTerrain(); },
    setLines(id, feats) { shade.state.lines[id] = feats; if (shade.styled) applyLines(id); },
    setFill(id, f) { shade.state.fills[id] = f; if (shade.styled) applyFill(id); },
    setMarkers(group, list) {
        (markers[group] || []).forEach(mk => mk.remove());
        markers[group] = (list || []).map(it => makeMarker(group, it));
    },
    setSeries(id, s) {
        // s: { frames: [{ key, url }], index, opacity, tileSize, maxzoom, attribution, top } or null
        if (!s) delete shade.state.series[id]; else shade.state.series[id] = s;
        if (shade.styled) applySeries(id);
    },
    showFrame(id, index, opacity) {
        const s = shade.state.series[id];
        if (!s) return;
        s.index = index;
        if (opacity !== undefined) s.opacity = opacity;
        s.frames.forEach((f, i) => { const lid = "sr-" + id + "-" + f.key; if (shade.map.getLayer(lid)) shade.map.setPaintProperty(lid, "raster-opacity", i === index ? s.opacity : 0); });
    },
    flyTo(lat, lon, zoom, o) { shade.map.flyTo(Object.assign({ center: [lon, lat], zoom: zoom === undefined || zoom === null ? shade.map.getZoom() : zoom, essential: true }, o || {})); },
    jumpTo(lat, lon, zoom) { shade.map.jumpTo({ center: [lon, lat], zoom: zoom }); },
    fit(s, w, n, e, pad, o) { shade.map.fitBounds([[w, s], [e, n]], Object.assign({ padding: pad || 60, maxZoom: 17 }, o || {})); },
    zoomBy(d) { shade.map.easeTo({ zoom: shade.map.getZoom() + d, duration: 250 }); },
    north() { shade.map.easeTo({ bearing: 0, pitch: 0, duration: 400 }); },
    tilt(on) { shade.map.easeTo({ pitch: on ? 60 : 0, duration: 500 }); },
    panBy(dx, dy) { shade.map.panBy([dx, dy], { duration: 200 }); },
    padding(p) { shade.map.setPadding(p); },
    resize() { shade.map.resize(); }
});

new QWebChannel(qt.webChannelTransport, ch => {
    shade.bridge = ch.objects.bridge;
    shade.send("hello");
});
