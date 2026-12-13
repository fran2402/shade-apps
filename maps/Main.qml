import QtQuick
import QtQuick.Window
import QtPositioning
import Shade
import ShadeMaps
import "Geo.js" as Geo

// shade maps: a vector map (MapLibre over OpenFreeMap, always in light styles), full window, with
// overlays (trails, cycle routes, railways, transit, sea marks), 3D buildings and terrain. Search
// as you type (Photon) or in full (Nominatim, on ↵), browse a category in the view (Overpass), click
// a place on the map for what it is, when it's open, its Wikipedia page and the weather there; keep
// places in lists, home and work; directions by car, bike or on foot through any number of stops,
// with the climb; measure distances and areas; right-click for what's here and directions from or to.
Window {
    id: app
    width: Store.number("maps/width", 1500)
    height: Store.number("maps/height", 940)
    minimumWidth: 420
    minimumHeight: 460
    // narrow windows: the panel spans the top and stops above the middle, the chips go under it
    readonly property bool narrow: width < Theme.px(760)
    visible: true
    color: Theme.windowTint
    title: (selected ? selected.name + " — " : "") + "shade maps"

    property alias map: map

    // ── style and layers
    property string styleId: Store.value("maps/style", "liberty")
    property var shown: { try { return JSON.parse(Store.value("maps/overlays", "[]")) || []; } catch (e) { return []; } }
    property bool terrain: Store.flag("maps/terrain", false)
    property bool buildings: Store.flag("maps/buildings", true)
    readonly property var styles: [
        { id: "liberty", name: "Default", icon: "map-trifold", sub: "OpenFreeMap Liberty: buildings in 3D up close", swatch: ["#f8f4f0", "#e9ac77", "#c8dfb4", "#a0c8f0"] },
        { id: "bright", name: "Bright", icon: "sun", sub: "OpenFreeMap Bright: OSM Bright colours", swatch: ["#f8f4f0", "#fdd37d", "#d8e8c8", "#a0c8f0"] },
        { id: "positron", name: "Light", icon: "feather", sub: "OpenFreeMap Positron: quiet, for laying things over", swatch: ["#fafaf8", "#ffffff", "#e8eedc", "#d4dadc"] },
        { id: "satellite", name: "Satellite", icon: "globe-hemisphere-west", sub: "Esri World Imagery with the roads and names", swatch: ["#3d4a35", "#6b7a52", "#a39c7c", "#2b3b4b"] }
    ]
    readonly property var overlays: [
        { id: "transit", name: "Transit", icon: "train", sub: "bus, tram and train lines, ÖPNVKarte", tiles: ["https://tile.memomaps.de/tilegen/{z}/{x}/{y}.png"], opacity: 0.75, maxzoom: 18, attribution: "© memomaps.de, CC BY-SA" },
        { id: "hiking", name: "Hiking routes", icon: "person-simple-hike", sub: "marked trails, Waymarked Trails", tiles: ["https://tile.waymarkedtrails.org/hiking/{z}/{x}/{y}.png"], maxzoom: 18, attribution: "© waymarkedtrails.org" },
        { id: "cycling", name: "Cycle routes", icon: "bicycle", sub: "signed bike routes, Waymarked Trails", tiles: ["https://tile.waymarkedtrails.org/cycling/{z}/{x}/{y}.png"], maxzoom: 18, attribution: "© waymarkedtrails.org" },
        { id: "mtb", name: "Mountain bike", icon: "mountains", sub: "MTB routes, Waymarked Trails", tiles: ["https://tile.waymarkedtrails.org/mtb/{z}/{x}/{y}.png"], maxzoom: 18, attribution: "© waymarkedtrails.org" },
        { id: "rail", name: "Railways", icon: "train", sub: "lines, stations and tracks, OpenRailwayMap", tiles: ["https://a.tiles.openrailwaymap.org/standard/{z}/{x}/{y}.png", "https://b.tiles.openrailwaymap.org/standard/{z}/{x}/{y}.png"], tileSize: 256, maxzoom: 19, opacity: 0.85, attribution: "© OpenRailwayMap" },
        { id: "sea", name: "Sea marks", icon: "anchor", sub: "buoys, lights and harbours, OpenSeaMap", tiles: ["https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png"], maxzoom: 18, attribution: "© OpenSeaMap" }
    ]
    function isShown(id) { return shown.indexOf(id) >= 0 }
    function toggle(id) {
        shown = isShown(id) ? shown.filter(x => x !== id) : shown.concat([id]);
        Store.setValue("maps/overlays", JSON.stringify(shown));
    }
    function setStyle(id) { styleId = id; Store.setValue("maps/style", id) }
    function setTerrain(on) { terrain = on; Store.setValue("maps/terrain", on); map.call("setTerrain", on); if (on && map.pitch < 20) map.call("tilt", true) }
    function setBuildings(on) { buildings = on; Store.setValue("maps/buildings", on); map.call("setBuildings", on) }
    onShownChanged: map.call("setRasters", overlays.filter(o => isShown(o.id)))

    // ── the view comes back
    onClosing: {
        Store.setValue("maps/width", width); Store.setValue("maps/height", height);
        Store.setValue("maps/view", JSON.stringify({ lat: map.lat, lon: map.lon, zoom: map.zoom }));
    }
    readonly property var startView: {
        if (startPlace && startPlace.lat !== undefined) return { lat: startPlace.lat, lon: startPlace.lon, zoom: startPlace.zoom || 15 };
        let v = null;
        try { v = JSON.parse(Store.value("maps/view", "null")); } catch (e) {}
        if (v) return v;
        if (homePlace && homePlace.lat !== undefined) return { lat: homePlace.lat, lon: homePlace.lon, zoom: 12 };
        return { lat: 45, lon: 10, zoom: 4 };
    }
    Component.onCompleted: {
        try { saved = JSON.parse(Store.value("maps/saved", "[]")) || []; } catch (e) {}
        try { homeWork = JSON.parse(Store.value("maps/homework", "{}")) || {}; } catch (e) {}
        recent = Store.list("maps/recent");
        map.call("setRasters", overlays.filter(o => isShown(o.id)));
        if (terrain) map.call("setTerrain", true);
        if (!buildings) map.call("setBuildings", false);
        if (startPlace && startPlace.lat !== undefined) {
            select({ name: startPlace.name, lat: startPlace.lat, lon: startPlace.lon }, false);
            reverse(startPlace.lat, startPlace.lon, true);
        }
        if (startQuery.length) { side.field.text = startQuery; search(startQuery); }
    }

    // ── network
    function get(url, done) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            let d = null;
            try { d = JSON.parse(x.responseText); } catch (e) {}
            done(x.status === 200 ? d : null, x.status);
        };
        x.open("GET", url);
        x.send();
    }
    // a POST, given up after timeoutMs (QML's XMLHttpRequest has no timeout of its own)
    function post(url, body, done, timeoutMs) {
        const x = new XMLHttpRequest();
        const guard = Qt.createQmlObject("import QtQuick; Timer { }", app);
        guard.interval = timeoutMs || 12000;
        guard.triggered.connect(() => x.abort());
        guard.start();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            guard.stop();
            guard.destroy();
            let d = null;
            try { d = JSON.parse(x.responseText); } catch (e) {}
            done(x.status === 200 ? d : null, x.status);
        };
        x.open("POST", url);
        x.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
        x.send(body);
    }

    // Overpass, with a mirror for when the main server is busy (it answers 429, 502, 504 at times)
    readonly property var overpassServers: ["https://overpass-api.de/api/interpreter", "https://overpass.private.coffee/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]
    function overpass(query, done, attempt) {
        attempt = attempt || 0;
        post(overpassServers[attempt], "data=" + encodeURIComponent(query), function (d, status) {
            if (!d && attempt + 1 < app.overpassServers.length) app.overpass(query, done, attempt + 1);
            else done(d, status);
        }, 6000);
    }

    // ── suggestions as you type (Photon, built for it), biased to the view
    property var suggestions: []
    property string suggested: ""
    Timer { id: suggestTimer; interval: 280; onTriggered: app.suggest(app.suggested) }
    function typed(q) {
        suggested = q.trim();
        if (suggested.length < 3) { suggestions = []; suggestTimer.stop(); return; }
        suggestTimer.restart();
    }
    function suggest(q) {
        get("https://photon.komoot.io/api/?limit=6&q=" + encodeURIComponent(q) + "&lat=" + map.lat.toFixed(3) + "&lon=" + map.lon.toFixed(3) + "&location_bias_scale=0.4", function (d) {
            if (q !== app.suggested) return;
            app.suggestions = (d && d.features || []).map(f => {
                const p = f.properties, c = f.geometry.coordinates;
                const place = [p.street ? p.street + (p.housenumber ? " " + p.housenumber : "") : "", p.city || p.county || "", p.state || "", p.country || ""]
                              .filter((x, i, a) => x && a.indexOf(x) === i && x !== p.name);
                return { name: p.name || place[0] || q, sub: place.join(", "), kind: (p.osm_value || "").replace(/_/g, " "),
                         lat: c[1], lon: c[0], icon: Geo.iconFor(p.osm_key, p.osm_value),
                         osm: p.osm_type && p.osm_id ? ({ N: "node", W: "way", R: "relation" })[p.osm_type] + "/" + p.osm_id : "",
                         bbox: p.extent ? [p.extent[3], p.extent[1], p.extent[0], p.extent[2]] : null, rank: p.extent ? 10 : 30 };
            });
        });
    }

    // ── search in full (Nominatim: on Enter only, as its policy asks)
    property var results: []
    property bool searching: false
    property string searched: ""
    property int hoverResult: -1
    property var recent: []
    property var category: null              // the chip browsed, while its results show
    property bool viewMoved: false           // the map moved since: "search this area"
    function search(q) {
        q = q.trim();
        if (!q.length) return;
        suggestions = [];
        suggestTimer.stop();
        category = null;
        const m = q.match(/^(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)$/);
        if (m) { const p = { name: Geo.coords(+m[1], +m[2]), lat: +m[1], lon: +m[2] }; select(p, true); reverse(p.lat, p.lon, true); return; }
        searching = true;
        searched = q;
        side.page = "search";
        recent = Store.pushRecent("maps/recent", q, 8);
        const b = map.bounds || { s: map.lat - 1, w: map.lon - 1, n: map.lat + 1, e: map.lon + 1 };
        get("https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&extratags=1&limit=15&q=" + encodeURIComponent(q)
            + "&viewbox=" + [b.w, b.n, b.e, b.s].map(v => v.toFixed(4)).join(","), function (d) {
            if (q !== app.searched) return;
            app.searching = false;
            app.results = (d || []).map(r => app.placeOf(r));
            if (app.results.length) app.fitResults();
        });
    }
    // a category in what's on screen (Overpass)
    function browse(cat) {
        const b = map.bounds;
        if (!b) return;
        category = cat;
        viewMoved = false;
        searched = cat.name;
        searching = true;
        results = [];
        suggestions = [];
        side.page = "search";
        const c = cat;
        overpass(Geo.overpass(cat, b.s, b.w, b.n, b.e), function (d, status) {
            if (!app.category || app.category.id !== c.id) return;
            app.searching = false;
            if (!d) { app.toast("Overpass is busy: try again in a moment", "warn"); return; }
            const here = { lat: app.map.lat, lon: app.map.lon };
            app.results = d.elements.filter(e => e.tags && e.tags.name).map(e => app.fromTags(e.tags, e.lat !== undefined ? e.lat : e.center.lat,
                e.lon !== undefined ? e.lon : e.center.lon, e.type + "/" + e.id, c.icon))
                .sort((a, b) => Geo.dist(here, a) - Geo.dist(here, b)).slice(0, 60);
        });
    }
    onCategoryChanged: viewMoved = false
    Connections { target: map; function onSettled() { if (app.category && !app.searching) app.viewMoved = true } }
    function fitResults() {
        if (results.length === 1) { select(results[0], true); return; }
        let s = 90, w = 180, n = -90, e = -180;
        for (const r of results) { s = Math.min(s, r.lat); n = Math.max(n, r.lat); w = Math.min(w, r.lon); e = Math.max(e, r.lon); }
        map.call("fit", s, w, n, e, sidePad());
    }
    // padding for fitting: the side panel covers the left
    function sidePad() {
        return narrow ? { left: Theme.px(40), right: Theme.px(70), top: side.height + Theme.px(48), bottom: Theme.px(40) }
                      : { left: side.width + Theme.px(48), right: Theme.px(70), top: Theme.px(60), bottom: Theme.px(60) };
    }

    // ── a place: ours, from Nominatim's answers or OSM tags
    function placeOf(r) {
        if (r.place_id === undefined) return r;
        const p = fromTags(r.extratags || {}, +r.lat, +r.lon, r.osm_type && r.osm_id ? r.osm_type + "/" + r.osm_id : "", Geo.icon(r));
        p.name = Geo.title(r);
        p.sub = Geo.subtitle(r);
        p.kind = Geo.kind(r);
        p.bbox = r.boundingbox ? r.boundingbox.map(Number) : null;
        p.rank = r.place_rank;
        return p;
    }
    function fromTags(t, lat, lon, osm, icon) {
        const tags = [];
        const phone = t.phone || t["contact:phone"], site = t.website || t["contact:website"] || t.url;
        if (phone) tags.push({ key: "phone", value: phone, icon: "phone", url: "tel:" + phone.split(";")[0].replace(/\s/g, "") });
        if (site) tags.push({ key: "website", value: site.replace(/^https?:\/\/(www\.)?/, "").replace(/\/$/, ""), icon: "globe", url: /^https?:/.test(site) ? site : "https://" + site });
        if (t.email || t["contact:email"]) tags.push({ key: "email", value: t.email || t["contact:email"], icon: "envelope", url: "mailto:" + (t.email || t["contact:email"]) });
        if (t.cuisine) tags.push({ key: "cuisine", value: t.cuisine.replace(/;/g, ", ").replace(/_/g, " "), icon: "fork-knife" });
        if (t.population) tags.push({ key: "population", value: Number(t.population).toLocaleString(Qt.locale(), "f", 0), icon: "users" });
        if (t.ele) tags.push({ key: "elevation (OSM)", value: t.ele + " m", icon: "mountains" });
        if (t.wheelchair) tags.push({ key: "wheelchair", value: t.wheelchair === "yes" ? "accessible" : t.wheelchair === "limited" ? "partly accessible" : t.wheelchair === "no" ? "not accessible" : t.wheelchair, icon: "wheelchair" });
        if (t.internet_access && t.internet_access !== "no") tags.push({ key: "internet", value: t.internet_access === "wlan" ? "Wi-Fi" : t.internet_access, icon: "wifi-high" });
        if (t.outdoor_seating === "yes") tags.push({ key: "seating", value: "outdoor seating", icon: "tree-evergreen" });
        if (t.operator) tags.push({ key: "operator", value: t.operator, icon: "buildings" });
        const addr = Geo.address(t);
        return { name: t.name || "", sub: addr, kind: Geo.kindOf(t), icon: icon || "map-pin", lat: lat, lon: lon, tags: tags, osm: osm,
                 hours: t.opening_hours || "", wikipedia: t.wikipedia || "", wikidata: t.wikidata || "", rank: 30 };
    }

    // ── the place picked: from a result, a kept place or a click
    property var selected: null
    property var placeInfo: ({})
    function same(a, b) { return !!a && !!b && Math.abs(a.lat - b.lat) < 1e-7 && Math.abs(a.lon - b.lon) < 1e-7 }
    function select(r, fly) {
        if (!r) { selected = null; return; }
        const p = placeOf(r);
        selected = p;
        if (side.page !== "route") side.page = "place";
        placeInfo = {};
        if (fly) {
            if (p.bbox && p.rank !== undefined && p.rank < 26) map.call("fit", p.bbox[0], p.bbox[2], p.bbox[1], p.bbox[3], sidePad());
            else map.call("flyTo", p.lat, p.lon, Math.max(map.zoom, 16), { padding: app.narrow ? { top: side.height + Theme.px(32) } : { left: side.width + Theme.px(32) } });
        }
        // the height there and the sky now (Open-Meteo)
        get("https://api.open-meteo.com/v1/forecast?latitude=" + p.lat.toFixed(4) + "&longitude=" + p.lon.toFixed(4)
            + "&current=temperature_2m,weather_code,is_day&timezone=auto", function (d) {
            if (!d || !app.same(app.selected, p)) return;
            const words = { 0: "clear", 1: "mostly clear", 2: "partly cloudy", 3: "overcast", 45: "fog", 48: "fog", 51: "drizzle", 53: "drizzle", 55: "drizzle", 61: "rain", 63: "rain", 65: "heavy rain", 71: "snow", 73: "snow", 75: "heavy snow", 80: "showers", 81: "showers", 82: "showers", 95: "thunderstorm" };
            app.placeInfo = Object.assign({}, app.placeInfo, { elevation: d.elevation, weather: Math.round(d.current.temperature_2m) + "° " + (words[d.current.weather_code] || ""),
                                                             utc: d.utc_offset_seconds, tz: d.timezone_abbreviation });
        });
        wiki(p);
    }
    // the Wikipedia summary and picture: the place's own tag, else its Wikidata item's English page
    function wiki(p) {
        const show = (lang, title) => get("https://" + lang + ".wikipedia.org/api/rest_v1/page/summary/" + encodeURIComponent(title.replace(/ /g, "_")), function (d) {
            if (!d || !app.same(app.selected, p) || d.type === "disambiguation") return;
            app.placeInfo = Object.assign({}, app.placeInfo, { wiki: { text: d.extract || "", image: d.thumbnail ? d.thumbnail.source : "", url: d.content_urls ? d.content_urls.desktop.page : "", title: d.title } });
        });
        if (p.wikidata) {
            get("https://www.wikidata.org/wiki/Special:EntityData/" + p.wikidata + ".json", function (d) {
                if (!d || !app.same(app.selected, p)) return;
                const e = d.entities[p.wikidata] || d.entities[Object.keys(d.entities)[0]];
                const links = e && e.sitelinks || {};
                if (links.enwiki) show("en", links.enwiki.title);
                else if (p.wikipedia) { const w = p.wikipedia.split(":"); show(w[0], w.slice(1).join(":")); }
            });
        } else if (p.wikipedia) { const w = p.wikipedia.split(":"); show(w[0], w.slice(1).join(":")); }
    }
    // a click on the map: a named place under it (a POI from the vector tiles) or what's at the point
    function clickedAt(lat, lon, poi) {
        if (poi && poi.name) {
            const p = { name: poi.name, kind: (poi.sub || poi.cls || "").replace(/_/g, " "), sub: "", icon: Geo.iconFor(poi.cls, poi.sub), lat: poi.lat, lon: poi.lon, tags: [], rank: 30 };
            select(p, false);
            // its tags: the element with that name nearest the click (Overpass)
            const q = "[out:json][timeout:10];nwr(around:60," + poi.lat.toFixed(6) + "," + poi.lon.toFixed(6) + ")[\"name\"=" + JSON.stringify(poi.name) + "];out center tags 1;";
            overpass(q, function (d) {
                if (!app.same(app.selected, p)) return;
                const e = d && d.elements && d.elements[0];
                if (!e) { app.reverse(p.lat, p.lon, true); return; }
                const full = app.fromTags(e.tags, p.lat, p.lon, e.type + "/" + e.id, p.icon);
                full.kind = full.kind || p.kind;
                if (!full.sub) app.fillAddress(full);
                const info = app.placeInfo;
                app.selected = full;
                app.placeInfo = info;
                app.wiki(full);
            });
            return;
        }
        reverse(lat, lon, false);
    }
    function fillAddress(p) {
        get("https://nominatim.openstreetmap.org/reverse?format=jsonv2&addressdetails=1&zoom=18&lat=" + p.lat + "&lon=" + p.lon, function (d) {
            if (!d || d.error || !app.same(app.selected, p)) return;
            app.selected = Object.assign({}, app.selected, { sub: Geo.subtitle(d) });
        });
    }
    // what's here: the address of a point
    function reverse(lat, lon, keepName) {
        const pin = { name: "Dropped pin", sub: Geo.coords(lat, lon), icon: "map-pin", lat: lat, lon: lon, dropped: true };
        if (!keepName) select(pin, false);
        get("https://nominatim.openstreetmap.org/reverse?format=jsonv2&addressdetails=1&extratags=1&zoom=18&lat=" + lat + "&lon=" + lon, function (d) {
            if (!app.selected || !app.same(app.selected, { lat: lat, lon: lon }) || !d || d.error) return;
            const p = app.placeOf(d);
            p.lat = lat; p.lon = lon;                 // the point clicked, not the feature's centre
            p.bbox = null;
            p.dropped = !keepName;
            if (keepName && app.selected.name && !/^-?\d/.test(app.selected.name)) p.name = app.selected.name;
            const info = app.placeInfo;
            app.selected = p;
            app.placeInfo = info;
            app.wiki(p);
        });
    }

    // ── kept places, in lists; home and work
    readonly property var lists: [{ id: "fav", name: "Favourites", icon: "heart", tint: Theme.red },
                                  { id: "go", name: "Want to go", icon: "flag", tint: Theme.green },
                                  { id: "star", name: "Starred", icon: "star", tint: Theme.yellow }]
    function listOf(id) { return lists.find(l => l.id === id) || lists[2] }
    property var saved: []
    property var homeWork: ({})
    function savedIn(p) { return p ? saved.filter(s => same(s, p)).map(s => s.list || "star") : [] }
    function toggleSaved(p, list) {
        if (!p) return;
        list = list || "star";
        if (savedIn(p).indexOf(list) >= 0) saved = saved.filter(s => !(same(s, p) && (s.list || "star") === list));
        else saved = saved.concat([{ name: p.name, sub: p.sub || "", icon: p.icon || "star", lat: p.lat, lon: p.lon, list: list, osm: p.osm || "" }]);
        Store.setValue("maps/saved", JSON.stringify(saved));
    }
    function setHomeWork(which, p) {
        const o = Object.assign({}, homeWork);
        if (p) o[which] = { name: p.name, sub: p.sub || "", lat: p.lat, lon: p.lon };
        else delete o[which];
        homeWork = o;
        Store.setValue("maps/homework", JSON.stringify(o));
        toast(p ? (which === "home" ? "home" : "work") + " set to " + p.name : "", "done");
    }

    // ── sharing
    function linkOf(p) { return "https://www.openstreetmap.org/?mlat=" + p.lat.toFixed(6) + "&mlon=" + p.lon.toFixed(6) + "#map=17/" + p.lat.toFixed(5) + "/" + p.lon.toFixed(5) }
    function share(p) { Os.copy(p.name + "\n" + (p.sub ? p.sub + "\n" : "") + linkOf(p)); toast("link copied", "done") }
    property var phones: []
    function findPhones() {
        Os.run(["kdeconnect-cli", "--list-available", "--id-name-only"], function (code, out) {
            app.phones = code === 0 ? out.split("\n").filter(l => l.trim()).map(l => { const i = l.indexOf(" "); return { id: l.slice(0, i), name: l.slice(i + 1) } }) : [];
        });
    }
    function sendToPhone(p, phone) {
        Os.run(["kdeconnect-cli", "-d", phone.id, "--share-text", "geo:" + p.lat.toFixed(6) + "," + p.lon.toFixed(6) + "?q=" + p.lat.toFixed(6) + "," + p.lon.toFixed(6) + "(" + p.name + ")"], function (code) {
            app.toast(code === 0 ? "sent to " + phone.name : "couldn't send to " + phone.name, code === 0 ? "done" : "warn");
        });
    }

    // ── where I am: the system's position (GeoClue), else the shell's place, else the connection's
    property var me: null
    property bool locating: false
    property bool follow: false
    function locate() {
        locating = true;
        gps.update();
        locTimeout.restart();
    }
    PositionSource {
        id: gps
        active: false
        onPositionChanged: {
            const c = position.coordinate;
            if (!c.isValid) return;
            locTimeout.stop();
            app.found(c.latitude, c.longitude, position.horizontalAccuracyValid ? position.horizontalAccuracy : 0, "position");
        }
        onSourceErrorChanged: if (app.locating && sourceError !== PositionSource.NoError) { locTimeout.stop(); app.locateByIp() }
    }
    Timer { id: locTimeout; interval: 6000; onTriggered: app.locateByIp() }
    function locateByIp() {
        if (homePlace && homePlace.lat !== undefined && !me) { found(homePlace.lat, homePlace.lon, 3000, "the shell's place"); return; }
        get("https://ipapi.co/json/", function (d) {
            if (!d || d.latitude === undefined) { app.locating = false; app.toast("couldn't find where you are", "warn"); return; }
            app.found(d.latitude, d.longitude, 5000, "your connection");
        });
    }
    function found(lat, lon, acc, how) {
        const first = locating;
        locating = false;
        me = { lat: lat, lon: lon, acc: acc, how: how };
        if (first) map.call("flyTo", lat, lon, Math.max(map.zoom, acc > 2000 ? 12 : 16));
    }
    function hereStop() { return me ? { name: "Where I am", lat: me.lat, lon: me.lon, me: true } : null }

    // ── directions (OSRM on routing.openstreetmap.de: car, bike, foot) through any number of stops
    property string mode: Store.value("maps/mode", "car")
    onModeChanged: Store.setValue("maps/mode", mode)
    property var stops: [null, null]           // from, any stops between, to; null = still to fill
    property var routes: []
    property int routeIndex: 0
    property bool routing: false
    property string routeError: ""
    property var profile: []                   // the chosen route's heights: [{ d (m), h (m) }]
    property date leaveAt: new Date()
    readonly property var route: routes[routeIndex] || null
    readonly property var steps: {
        if (!route) return [];
        let out = [];
        route.legs.forEach((l, i) => { out = out.concat(l.steps.map(s => Object.assign({ leg: i }, s))); });
        return out;
    }
    function directionsTo(p) {
        const from = stops[0] || hereStop();
        stops = [from, p];
        if (!from) locate();
        side.page = "route";
        findRoute();
    }
    function directionsFrom(p) { stops = [p, stops[stops.length - 1]]; side.page = "route"; findRoute() }
    function setStop(i, p) { const s = stops.slice(); s[i] = p; stops = s; findRoute() }
    function addStop() { const s = stops.slice(); s.splice(s.length - 1, 0, null); stops = s }
    function removeStop(i) {
        let s = stops.slice();
        s.splice(i, 1);
        if (s.length < 2) s.push(null);
        stops = s;
        findRoute();
    }
    function reverseStops() { stops = stops.slice().reverse(); findRoute() }
    function clearRoute() { routes = []; routeError = ""; stops = [null, null]; profile = [] }
    // a typed stop: ↵ in its field (empty = where I am)
    function stopTyped(i, text) {
        text = text.trim();
        if (!text.length) {
            if (me) setStop(i, hereStop());
            else { locate(); waitMe.which = i; waitMe.restart(); }
            return;
        }
        if (text.toLowerCase() === "home" && homeWork.home) { setStop(i, homeWork.home); return; }
        if (text.toLowerCase() === "work" && homeWork.work) { setStop(i, homeWork.work); return; }
        const b = map.bounds;
        get("https://photon.komoot.io/api/?limit=1&q=" + encodeURIComponent(text) + "&lat=" + map.lat.toFixed(3) + "&lon=" + map.lon.toFixed(3), function (d) {
            const f = d && d.features && d.features[0];
            if (!f) { app.routeError = "nothing found for “" + text + "”"; return; }
            app.setStop(i, { name: f.properties.name || text, lat: f.geometry.coordinates[1], lon: f.geometry.coordinates[0] });
        });
    }
    Timer { id: waitMe; property int which: 0; interval: 500; repeat: true
        onTriggered: if (app.me) { stop(); app.setStop(which, app.hereStop()) } else if (!app.locating) stop() }
    function findRoute() {
        routes = [];
        profile = [];
        routeError = "";
        drawRoutes();
        const st = stops;
        if (st.some(s => !s)) return;
        routing = true;
        leaveAt = new Date();
        const prof = { car: "routed-car/route/v1/driving", bike: "routed-bike/route/v1/driving", foot: "routed-foot/route/v1/driving" }[mode];
        const md = mode;
        get("https://routing.openstreetmap.de/" + prof + "/" + st.map(s => s.lon.toFixed(6) + "," + s.lat.toFixed(6)).join(";")
            + "?overview=full&geometries=geojson&steps=true&alternatives=" + (st.length === 2 ? "3" : "false"), function (d) {
            if (st !== app.stops || md !== app.mode) return;
            app.routing = false;
            if (!d || d.code !== "Ok" || !d.routes.length) { app.routeError = d && d.message ? d.message : "no way found"; return; }
            app.routes = d.routes;
            app.routeIndex = 0;
            app.fitRoute();
        });
    }
    function fitRoute() {
        if (!route) return;
        let s = 90, w = 180, n = -90, e = -180;
        for (const c of route.geometry.coordinates) { s = Math.min(s, c[1]); n = Math.max(n, c[1]); w = Math.min(w, c[0]); e = Math.max(e, c[0]); }
        map.call("fit", s, w, n, e, sidePad());
    }
    onRouteIndexChanged: drawRoutes()
    onRoutesChanged: drawRoutes()
    onRouteChanged: climb()
    function drawRoutes() {
        // the alternatives grey under the chosen one, in the accent over a darker casing
        const feats = routes.map((r, i) => ({ coords: r.geometry.coordinates, color: i === routeIndex ? "" + Theme.primary : "#9aa7b4",
                                               casing: i === routeIndex ? "" + Qt.darker(Theme.primary, 1.7) : "#6e7a86", width: i === routeIndex ? 6 : 5, z: i === routeIndex ? 10 : i }));
        map.call("setLines", "route", feats);
        drawMarkers();
    }
    // the climb along the route (Open-Meteo elevation, 100 points)
    function climb() {
        profile = [];
        if (!route || mode === "car") return;
        const c = route.geometry.coordinates, want = Math.min(100, c.length);
        const cum = [0];
        for (let i = 1; i < c.length; i++) cum.push(cum[i - 1] + Geo.dist({ lat: c[i - 1][1], lon: c[i - 1][0] }, { lat: c[i][1], lon: c[i][0] }));
        const idx = [];
        for (let k = 0; k < want; k++) idx.push(Math.round(k * (c.length - 1) / Math.max(1, want - 1)));
        const r = route;
        get("https://api.open-meteo.com/v1/elevation?latitude=" + idx.map(i => c[i][1].toFixed(5)).join(",") + "&longitude=" + idx.map(i => c[i][0].toFixed(5)).join(","), function (d) {
            if (!d || !d.elevation || r !== app.route) return;
            app.profile = d.elevation.map((h, k) => ({ d: cum[idx[k]], h: h }));
        });
    }
    readonly property var climbTotals: {
        let up = 0, down = 0;
        for (let i = 1; i < profile.length; i++) { const dh = profile[i].h - profile[i - 1].h; if (dh > 0) up += dh; else down -= dh; }
        return { up: up, down: down };
    }

    // ── measuring: a line, or an area once closed
    property bool measuring: false
    property var measure: []
    property bool measureArea: false
    function startMeasure(on) { measuring = on; if (!on) { measure = []; measureArea = false } drawMeasure() }
    onMeasureChanged: drawMeasure()
    onMeasureAreaChanged: drawMeasure()
    function drawMeasure() {
        const pts = measure.map(p => [p.lon, p.lat]);
        map.call("setLines", "measure", measuring && pts.length > 1 ? [{ coords: measureArea ? pts.concat([pts[0]]) : pts, color: "" + Theme.tertiary, width: 3, dash: true }] : []);
        map.call("setFill", "measure", measuring && measureArea && pts.length > 2 ? { coords: pts, color: "" + Theme.tertiary, opacity: 0.18 } : null);
        drawMarkers();
    }

    // ── what's on the map besides the style: markers in groups
    function drawMarkers() {
        map.call("setMarkers", "results", side.page === "search" ? results.map((r, i) => ({ id: "" + i, lat: r.lat, lon: r.lon, kind: "num", label: "" + (i + 1), lifted: hoverResult === i })) : []);
        map.call("setMarkers", "saved", saved.map((s, i) => ({ id: "" + i, lat: s.lat, lon: s.lon, kind: "star" })));
        const sel = selected && side.page !== "route" ? [{ id: "sel", lat: selected.lat, lon: selected.lon, kind: "pin" }] : [];
        map.call("setMarkers", "selected", sel);
        map.call("setMarkers", "stops", side.page === "route" ? stops.map((s, i) => s ? ({ id: "" + i, lat: s.lat, lon: s.lon, draggable: true,
            kind: i === 0 ? "start" : i === stops.length - 1 ? "pin" : "stop", label: String.fromCharCode(65 + i) }) : null).filter(x => x) : []);
        map.call("setMarkers", "measure", measuring ? measure.map((p, i) => ({ id: "" + i, lat: p.lat, lon: p.lon, kind: "dot",
            text: i > 0 && !measureArea ? Geo.km(Geo.pathLength(measure.slice(0, i + 1))) : "" })) : []);
        map.call("setMarkers", "me", me ? [{ id: "me", lat: me.lat, lon: me.lon, kind: "me" }] : []);
        map.call("setFill", "me", me && me.acc > 30 ? { coords: Geo.circle(me.lat, me.lon, me.acc), color: "#1a73e8", opacity: 0.12 } : null);
    }
    onResultsChanged: drawMarkers()
    onHoverResultChanged: drawMarkers()
    onSavedChanged: drawMarkers()
    onSelectedChanged: drawMarkers()
    onStopsChanged: drawMarkers()
    onMeChanged: drawMarkers()
    Connections { target: side; function onPageChanged() { app.drawMarkers() } }

    function toast(m, k) { if (m) toastBox.show(m, k) }

    // ── keys
    Shortcut { sequence: "Ctrl+Q"; onActivated: app.close() }
    Shortcut { sequences: ["Ctrl+F", "/"]; onActivated: { if (side.page === "route") side.page = "search"; side.field.input.forceActiveFocus(); side.field.input.selectAll() } }
    Shortcut { sequence: "Ctrl+L"; onActivated: app.locate() }
    Shortcut { sequence: "Ctrl+D"; onActivated: if (app.selected) app.directionsTo(app.selected) }
    Shortcut { sequence: "Ctrl+M"; onActivated: app.startMeasure(!app.measuring) }
    Shortcut { sequence: "Ctrl+Shift+L"; onActivated: layers.visible = !layers.visible }
    Shortcut { sequence: "Ctrl+T"; onActivated: map.call("tilt", map.pitch < 20) }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: map.call("north") }
    Shortcut { sequences: ["Ctrl+=", "Ctrl++"]; onActivated: map.call("zoomBy", 1) }
    Shortcut { sequence: "Ctrl+-"; onActivated: map.call("zoomBy", -1) }
    Shortcut { sequence: "Backspace"; enabled: app.measuring && app.measure.length > 0; onActivated: app.measure = app.measure.slice(0, -1) }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (menu.visible) menu.visible = false;
            else if (layers.visible) layers.visible = false;
            else if (app.measuring) app.startMeasure(false);
            else if (side.page === "route") { app.clearRoute(); side.page = app.selected ? "place" : "search"; }
            else if (app.selected) { app.select(null); side.page = "search"; }
            else if (app.category) { app.category = null; app.results = []; app.searched = ""; }
        }
    }
    ScaleKeys { anchors.fill: parent }

    // ── the map
    WebMap {
        id: map
        anchors.fill: parent
        mapStyle: app.styleId
        startLat: app.startView.lat
        startLon: app.startView.lon
        startZoom: app.startView.zoom
        onClicked: (lat, lon, poi) => {
            menu.visible = false;
            layers.visible = false;
            if (app.measuring) {
                // a click on the first point closes the shape: an area
                if (app.measure.length > 2 && Geo.dist(app.measure[0], { lat: lat, lon: lon }) < map.metersPerPixel * 12) { app.measureArea = true; return; }
                if (!app.measureArea) app.measure = app.measure.concat([{ lat: lat, lon: lon }]);
                return;
            }
            if (side.field.input.activeFocus) side.field.input.focus = false;
            app.clickedAt(lat, lon, poi);
        }
        onMarkerClicked: (group, id) => {
            if (group === "results") app.select(app.results[+id], true);
            else if (group === "saved") app.select(app.saved[+id], false);
            else if (group === "measure" && +id === 0 && app.measure.length > 2) app.measureArea = true;
        }
        onMarkerHovered: (group, id, on) => { if (group === "results") app.hoverResult = on ? +id : -1 }
        onMarkerDragged: (group, id, lat, lon) => {
            if (group === "stops") app.setStop(+id, { name: Geo.coords(lat, lon), lat: lat, lon: lon });
        }
        onEvent: e => {
            if (e.type === "contextmenu") { menu.at = { lat: e.lat, lon: e.lon }; menu.x = Math.min(e.x, app.width - menu.width - 8); menu.y = Math.min(e.y, app.height - menu.height - 8); menu.visible = true; }
        }
    }

    // the right-click menu: what's here, directions from or to it, measure from it
    Panel {
        id: menu
        property var at: null
        visible: false
        z: 20
        width: Theme.px(230)
        height: mcol.implicitHeight + Theme.s2 * 2
        Column {
            id: mcol
            x: Theme.s2; y: Theme.s2
            width: parent.width - Theme.s2 * 2
            Txt { text: menu.at ? Geo.coords(menu.at.lat, menu.at.lon) : ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; leftPadding: Theme.s2; bottomPadding: Theme.px(4); topPadding: Theme.px(4) }
            MenuRow { icon: "map-pin"; text: "What's here?"; onClicked: app.reverse(menu.at.lat, menu.at.lon, false) }
            MenuRow { icon: "radio-button"; text: "Directions from here"; onClicked: app.directionsFrom({ name: Geo.coords(menu.at.lat, menu.at.lon), lat: menu.at.lat, lon: menu.at.lon }) }
            MenuRow { icon: "flag-checkered"; text: "Directions to here"; onClicked: app.directionsTo({ name: Geo.coords(menu.at.lat, menu.at.lon), lat: menu.at.lat, lon: menu.at.lon }) }
            MenuRow { icon: "plus-circle"; text: "Add as a stop"; visible: side.page === "route"; onClicked: { app.addStop(); app.setStop(app.stops.length - 2, { name: Geo.coords(menu.at.lat, menu.at.lon), lat: menu.at.lat, lon: menu.at.lon }) } }
            MenuRow { icon: "ruler"; text: "Measure from here"; onClicked: { app.startMeasure(true); app.measure = [menu.at] } }
            MenuRow { icon: "copy"; text: "Copy coordinates"; onClicked: { Os.copy(Geo.coords(menu.at.lat, menu.at.lon)); app.toast("coordinates copied", "done") } }
            MenuRow { icon: "cloud-sun"; text: "Weather here"; visible: Os.has("shade-weather"); onClicked: Os.detach(["shade-weather", menu.at.lat + "," + menu.at.lon]) }
        }
    }
    component MenuRow: Rectangle {
        id: mr
        property string icon
        property string text
        signal clicked()
        width: parent.width
        height: visible ? Theme.px(34) : 0
        radius: Theme.rControl
        color: ma.containsMouse ? Theme.inner : "transparent"
        Icon { id: mi; name: mr.icon; size: Theme.px(15); color: Theme.textMuted; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
        Txt { anchors.left: mi.right; anchors.leftMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; text: mr.text }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { menu.visible = false; mr.clicked() } }
    }

    // ── panels
    Side {
        id: side
        app: app
        x: Theme.px(16)
        y: Theme.px(16)
        width: Math.min(Theme.px(410), app.width - Theme.px(32) - tools.width - Theme.s3)
        maxHeight: app.narrow ? app.height * 0.58 : app.height - Theme.px(32)
        height: implicitHeight
        Behavior on height { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
        clip: true
    }

    // category chips beside the search, as on the big map sites
    Flickable {
        id: chips
        visible: side.page === "search" && !app.measuring
        x: app.narrow ? side.x : side.x + side.width + Theme.s2
        width: app.narrow ? side.width : tools.x - Theme.s3 - x
        y: app.narrow ? side.y + side.height + Theme.s2 : Theme.px(16) + (Theme.control + Theme.s3 * 2 - height) / 2
        height: Theme.px(34)
        contentWidth: chipRow.implicitWidth
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        WheelHandler { onWheel: e => chips.contentX = Math.max(0, Math.min(chips.contentWidth - chips.width, chips.contentX - (e.angleDelta.y || e.angleDelta.x))) }
        Row {
            id: chipRow
            spacing: Theme.s2
            Repeater {
                model: Geo.CATEGORIES
                Rectangle {
                    required property var modelData
                    readonly property bool on: app.category && app.category.id === modelData.id
                    height: chips.height
                    width: cr.implicitWidth + Theme.px(24)
                    radius: height / 2
                    color: on ? Theme.primary : ca.containsMouse ? Qt.lighter(Theme.panelSolid, 1.35) : Theme.panelSolid
                    border.width: 1
                    border.color: on ? Theme.primary : Theme.line
                    Row {
                        id: cr
                        anchors.centerIn: parent
                        spacing: Theme.px(6)
                        Icon { name: modelData.icon; size: Theme.px(14); color: parent.parent.on ? Theme.primaryInk : Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Txt { text: modelData.name; font.weight: Theme.wStrong; color: parent.parent.on ? Theme.primaryInk : Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: ca; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: if (parent.on) { app.category = null; app.results = []; app.searched = "" } else app.browse(modelData) }
                }
            }
        }
    }

    // "search this area" once the view moved away from a category's results
    Rectangle {
        visible: app.category !== null && app.viewMoved && side.page === "search"
        anchors.horizontalCenter: parent.horizontalCenter
        y: chips.y + chips.height + Theme.s3
        width: sa.implicitWidth + Theme.px(28)
        height: Theme.px(36)
        radius: height / 2
        color: saArea.containsMouse ? Qt.lighter(Theme.panelSolid, 1.35) : Theme.panelSolid
        border.width: 1
        border.color: Theme.line
        Row {
            id: sa
            anchors.centerIn: parent
            spacing: Theme.px(6)
            Icon { name: "arrows-clockwise"; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: "Search this area"; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: saArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.browse(app.category) }
    }

    Column {
        id: tools
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(16)
        anchors.top: parent.top
        anchors.topMargin: Theme.px(16)
        spacing: Theme.s2
        MapButton { icon: "stack"; tip: "styles and layers (Ctrl+Shift+L)"; on: layers.visible; onClicked: layers.visible = !layers.visible }
        MapButton { icon: "crosshair"; tip: app.locating ? "finding you…" : "where I am (Ctrl+L)"; on: app.locating; onClicked: app.locate() }
        MapButton { icon: "ruler"; tip: "measure a distance or an area (Ctrl+M)"; on: app.measuring; onClicked: app.startMeasure(!app.measuring) }
        MapButton { icon: "cube"; tip: map.pitch > 5 ? "flat (Ctrl+T)" : "tilt to 3D (Ctrl+T)"; on: map.pitch > 5; onClicked: map.call("tilt", map.pitch < 5) }
        Item { width: 1; height: Theme.s2 }
        MapButton { icon: "plus"; tip: "zoom in (+)"; onClicked: map.call("zoomBy", 1) }
        MapButton { icon: "minus"; tip: "zoom out (−)"; onClicked: map.call("zoomBy", -1) }
        // the compass: north, turned with the map; a click straightens it
        MapButton {
            visible: Math.abs(map.bearing) > 0.5 || map.pitch > 5
            icon: ""
            tip: "north up (Ctrl+Shift+N)"
            onClicked: map.call("north")
            Item {
                anchors.centerIn: parent
                width: Theme.px(18); height: Theme.px(22)
                rotation: -map.bearing
                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        const c = getContext("2d"), w = width, h = height;
                        c.reset();
                        c.fillStyle = "" + Theme.red;
                        c.beginPath(); c.moveTo(w / 2, 0); c.lineTo(w, h / 2); c.lineTo(0, h / 2); c.fill();
                        c.fillStyle = "" + Theme.textMuted;
                        c.beginPath(); c.moveTo(w / 2, h); c.lineTo(w, h / 2); c.lineTo(0, h / 2); c.fill();
                    }
                }
            }
        }
    }

    Layers {
        id: layers
        app: app
        visible: false
        anchors.right: tools.left
        anchors.rightMargin: Theme.s2
        anchors.top: tools.top
        width: Math.min(Theme.px(360), tools.x - Theme.s2 - Theme.px(16))
    }

    // the measured distance or area
    Panel {
        visible: app.measuring
        anchors.horizontalCenter: parent.horizontalCenter
        y: app.narrow ? app.height - height - Theme.px(84) : Theme.px(16)     // narrow: the panel has the top
        width: mrow.implicitWidth + Theme.px(24)
        height: Theme.px(44)
        Row {
            id: mrow
            anchors.centerIn: parent
            spacing: Theme.s3
            Icon { name: app.measureArea ? "polygon" : "ruler"; color: Theme.tertiary; size: Theme.px(16); anchors.verticalCenter: parent.verticalCenter }
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: app.measure.length < 2 ? "click points on the map" : app.measureArea ? Geo.areaText(Geo.area(app.measure)) : Geo.km(Geo.pathLength(app.measure))
                font.weight: app.measure.length < 2 ? Theme.wBody : Theme.wHeavy
                font.pixelSize: app.measure.length < 2 ? Theme.fsBody : Theme.fsLarge
            }
            Txt {
                visible: app.measure.length >= 2 && !app.narrow
                anchors.verticalCenter: parent.verticalCenter
                text: app.measureArea ? "perimeter " + Geo.km(Geo.pathLength(app.measure.concat([app.measure[0]]))) + " · Esc done"
                                      : app.measure.length + " points · click the first to close an area · ⌫ undo · Esc done"
                color: Theme.textFaint; font.pixelSize: Theme.fsCaption
            }
            IconButton { compact: true; icon: "x"; tip: "stop measuring"; onClicked: app.startMeasure(false); anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // scale, zoom and the pointer's coordinates
    Rectangle {
        id: scaleBox
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(16)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.px(28)
        width: scaleCol.implicitWidth + Theme.px(16)
        height: scaleCol.implicitHeight + Theme.px(10)
        radius: Theme.rControl
        color: Qt.rgba(1, 1, 1, 0.85)
        readonly property var nice: {
            const want = map.metersPerPixel * Theme.px(110);
            let best = 1;
            for (let e = 0; e < 8; e++) for (const s of [1, 2, 5]) { const v = s * Math.pow(10, e); if (v <= want) best = v; }
            return { m: best, px: best / map.metersPerPixel };
        }
        Column {
            id: scaleCol
            anchors.centerIn: parent
            spacing: Theme.px(4)
            Item {
                width: scaleBox.nice.px
                height: Theme.px(8)
                Rectangle { width: parent.width; height: Theme.px(2); anchors.bottom: parent.bottom; color: "#333" }
                Rectangle { width: Theme.px(2); height: parent.height; color: "#333" }
                Rectangle { width: Theme.px(2); height: parent.height; anchors.right: parent.right; color: "#333" }
            }
            Txt {
                text: Geo.km(scaleBox.nice.m) + "   ·   z " + map.zoom.toFixed(1) + (isNaN(map.pointerLat) ? "" : "   ·   " + Geo.coords(map.pointerLat, map.pointerLon))
                font.pixelSize: Theme.fsMicro
                color: "#444"
            }
        }
    }

    Toast { id: toastBox }
}
