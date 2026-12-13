.pragma library

// Distances, directions and words for places. Plain functions.

const R = 6371008.8;
function rad(d) { return d * Math.PI / 180 }

// great-circle distance in metres
function dist(a, b) {
    const dLat = rad(b.lat - a.lat), dLon = rad(b.lon - a.lon);
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLon / 2) ** 2;
    return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}
function pathLength(pts) {
    let s = 0;
    for (let i = 1; i < pts.length; i++) s += dist(pts[i - 1], pts[i]);
    return s;
}
// initial bearing a → b, degrees from north
function bearing(a, b) {
    const y = Math.sin(rad(b.lon - a.lon)) * Math.cos(rad(b.lat));
    const x = Math.cos(rad(a.lat)) * Math.sin(rad(b.lat)) - Math.sin(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.cos(rad(b.lon - a.lon));
    return (Math.atan2(y, x) * 180 / Math.PI + 360) % 360;
}

function km(m) {
    if (m === undefined || m === null || isNaN(m)) return "—";
    return m < 1000 ? Math.round(m) + " m" : m < 10000 ? (m / 1000).toFixed(2) + " km" : m < 100000 ? (m / 1000).toFixed(1) + " km" : Math.round(m / 1000) + " km";
}
function duration(s) {
    if (s === undefined || s === null) return "—";
    const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
    return h ? h + " h " + m + " min" : Math.max(1, m) + " min";
}
function dms(v, pos, neg) {
    const a = Math.abs(v), d = Math.floor(a), mf = (a - d) * 60, m = Math.floor(mf), s = ((mf - m) * 60).toFixed(1);
    return d + "°" + m + "′" + s + "″" + (v >= 0 ? pos : neg);
}
function coords(lat, lon) { return lat.toFixed(5) + ", " + lon.toFixed(5) }

// a short name and a line under it from a Nominatim result
function title(r) {
    if (r.name && r.name.length) return r.name;
    const a = r.address || {};
    const street = a.road || a.pedestrian || a.footway || a.path;
    if (street) return street + (a.house_number ? " " + a.house_number : "");
    return (r.display_name || "").split(",")[0] || "Dropped pin";
}
function subtitle(r) {
    const a = r.address || {};
    const bits = [];
    const street = a.road || a.pedestrian || a.footway;
    if (r.name && street) bits.push(street + (a.house_number ? " " + a.house_number : ""));
    const town = a.city || a.town || a.village || a.hamlet || a.suburb || a.municipality;
    if (town) bits.push(town);
    if (a.country) bits.push(a.country);
    return bits.join(", ");
}
// what kind of place, in words ("place of worship", "restaurant")
function kind(r) {
    const t = r.type || "";
    if (!t || t === "yes") return (r.category || r.class || "").replace(/_/g, " ");
    return t.replace(/_/g, " ");
}
// a Phosphor icon for a place's class / type
function icon(r) {
    const c = r.category || r.class || "", t = r.type || "";
    if (c === "amenity") {
        if (/restaurant|cafe|fast_food|bar|pub|food_court/.test(t)) return "fork-knife";
        if (/hospital|clinic|doctors|pharmacy/.test(t)) return "first-aid";
        if (/school|university|college|kindergarten|library/.test(t)) return "graduation-cap";
        if (/fuel|charging/.test(t)) return "gas-pump";
        if (/parking/.test(t)) return "car";
        if (/place_of_worship/.test(t)) return "church";
        return "map-pin";
    }
    if (c === "railway" || t === "station") return "train";
    if (c === "aeroway") return "airplane";
    if (c === "highway") return "road-horizon";
    if (c === "natural" || c === "leisure") return t === "peak" ? "mountains" : "tree-evergreen";
    if (c === "waterway" || t === "water") return "waves";
    if (c === "shop") return "storefront";
    if (c === "tourism") return /hotel|hostel|guest_house|motel/.test(t) ? "bed" : "camera";
    if (c === "building") return "building";
    if (c === "place" || c === "boundary") return /city|town|village|hamlet|suburb/.test(t) ? "buildings" : "globe-hemisphere-west";
    return "map-pin";
}

// an icon from an OSM key and value (Photon) or an OpenMapTiles POI class and subclass (a map click)
function iconFor(cls, sub) {
    cls = cls || ""; sub = sub || "";
    const t = cls + " " + sub;
    if (/restaurant|fast_food|food_court/.test(t)) return "fork-knife";
    if (/cafe|ice_cream/.test(t)) return "coffee";
    if (/\bbar\b|pub|beer|biergarten|nightclub/.test(t)) return "beer-stein";
    if (/grocery|supermarket|convenience|bakery|greengrocer/.test(t)) return "shopping-cart";
    if (/hospital|clinic|doctors|pharmacy|dentist/.test(t)) return "first-aid";
    if (/school|college|university|kindergarten|library/.test(t)) return "graduation-cap";
    if (/fuel/.test(t)) return "gas-pump";
    if (/charging/.test(t)) return "lightning";
    if (/parking|car/.test(t)) return "car";
    if (/bank|atm|money/.test(t)) return "money";
    if (/place_of_worship|church|cathedral|religion/.test(t)) return "church";
    if (/railway|station|rail|tram|subway|bus/.test(t)) return "train";
    if (/aerodrome|airport|aeroway/.test(t)) return "airplane";
    if (/lodging|hotel|hostel|guest_house|motel/.test(t)) return "bed";
    if (/museum|attraction|viewpoint|gallery|monument|castle|historic|zoo|art/.test(t)) return "camera";
    if (/park|garden|nature|forest|wood/.test(t)) return "tree-evergreen";
    if (/peak|mountain|volcano/.test(t)) return "mountains";
    if (/water|river|lake|harbour|marina/.test(t)) return "waves";
    if (/shop|clothes|mall|store/.test(t)) return "storefront";
    if (/city|town|village|hamlet|suburb|place/.test(t)) return "buildings";
    if (/highway|road|street/.test(t)) return "road-horizon";
    return "map-pin";
}

// OSRM step → words and an icon
function maneuver(step) {
    const m = step.maneuver || {}, mod = m.modifier || "", name = step.name || step.ref || "";
    const onto = name ? " onto " + name : "";
    switch (m.type) {
    case "depart": return { text: "Head " + (["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][Math.round((m.bearing_after || 0) / 45) % 8]) + (name ? " on " + name : ""), icon: "navigation-arrow" };
    case "arrive": return { text: "Arrive" + (mod === "left" ? ", on the left" : mod === "right" ? ", on the right" : ""), icon: "flag-checkered" };
    case "roundabout": case "rotary": return { text: "At the roundabout, take exit " + (m.exit || 1) + onto, icon: "arrows-clockwise" };
    case "exit roundabout": case "exit rotary": return { text: "Leave the roundabout" + onto, icon: "arrow-up-right" };
    case "merge": return { text: "Merge" + onto, icon: "arrow-up" };
    case "on ramp": return { text: "Take the ramp" + onto, icon: mod.indexOf("left") >= 0 ? "arrow-up-left" : "arrow-up-right" };
    case "off ramp": return { text: "Take the exit" + onto, icon: mod.indexOf("left") >= 0 ? "arrow-up-left" : "arrow-up-right" };
    case "fork": return { text: "Keep " + (mod.indexOf("left") >= 0 ? "left" : "right") + " at the fork" + onto, icon: mod.indexOf("left") >= 0 ? "arrow-up-left" : "arrow-up-right" };
    case "end of road": return { text: "At the end of the road, turn " + (mod.indexOf("left") >= 0 ? "left" : "right") + onto, icon: mod.indexOf("left") >= 0 ? "arrow-elbow-left" : "arrow-elbow-right" };
    case "continue": case "new name":
        if (mod === "straight" || !mod) return { text: "Continue" + onto, icon: "arrow-up" };
    // fall through: a turn
    default:
        if (mod === "uturn") return { text: "Make a U-turn" + onto, icon: "arrow-u-up-left" };
        if (mod === "straight") return { text: "Go straight" + onto, icon: "arrow-up" };
        const left = mod.indexOf("left") >= 0;
        const how = mod.indexOf("slight") >= 0 ? "slightly " : mod.indexOf("sharp") >= 0 ? "sharply " : "";
        return { text: "Turn " + how + (left ? "left" : "right") + onto, icon: left ? "arrow-bend-up-left" : "arrow-bend-up-right" };
    }
}

// fewer points for drawing: keep one every `minPx`-ish at the deepest zoom drawn
function thin(pts, maxCount) {
    if (pts.length <= maxCount) return pts;
    const step = pts.length / maxCount, out = [];
    for (let i = 0; i < pts.length; i += step) out.push(pts[Math.floor(i)]);
    out.push(pts[pts.length - 1]);
    return out;
}

// area of a ring of { lat, lon } in m² (spherical excess, good for anything you'd measure by hand)
function area(pts) {
    if (pts.length < 3) return 0;
    let s = 0;
    for (let i = 0; i < pts.length; i++) {
        const a = pts[i], b = pts[(i + 1) % pts.length];
        s += rad(b.lon - a.lon) * (2 + Math.sin(rad(a.lat)) + Math.sin(rad(b.lat)));
    }
    return Math.abs(s * R * R / 2);
}
function areaText(m2) {
    return m2 < 10000 ? Math.round(m2) + " m²" : m2 < 1e6 ? (m2 / 10000).toFixed(2) + " ha" : (m2 / 1e6).toFixed(m2 < 1e8 ? 2 : 0) + " km²";
}
// a ring approximating a circle of r metres (an accuracy disc)
function circle(lat, lon, r) {
    const out = [];
    for (let i = 0; i < 48; i++) {
        const a = i / 48 * 2 * Math.PI;
        out.push([lon + (r * Math.sin(a)) / (111320 * Math.cos(rad(lat))), lat + (r * Math.cos(a)) / 110540]);
    }
    return out;
}

// ── categories: a chip, the OSM tags behind it (Overpass filters), an icon
var CATEGORIES = [
    { id: "restaurant", name: "Restaurants", icon: "fork-knife", q: ['nwr["amenity"="restaurant"]'] },
    { id: "cafe", name: "Cafés", icon: "coffee", q: ['nwr["amenity"="cafe"]'] },
    { id: "bar", name: "Bars", icon: "beer-stein", q: ['nwr["amenity"~"^(bar|pub)$"]'] },
    { id: "grocery", name: "Groceries", icon: "shopping-cart", q: ['nwr["shop"~"^(supermarket|convenience|greengrocer|bakery)$"]'] },
    { id: "hotel", name: "Hotels", icon: "bed", q: ['nwr["tourism"~"^(hotel|hostel|guest_house|motel|apartment)$"]'] },
    { id: "fuel", name: "Fuel", icon: "gas-pump", q: ['nwr["amenity"="fuel"]'] },
    { id: "charging", name: "Charging", icon: "lightning", q: ['nwr["amenity"="charging_station"]'] },
    { id: "parking", name: "Parking", icon: "car", q: ['nwr["amenity"="parking"]["access"!="private"]'] },
    { id: "pharmacy", name: "Pharmacies", icon: "first-aid", q: ['nwr["amenity"="pharmacy"]'] },
    { id: "hospital", name: "Hospitals", icon: "first-aid", q: ['nwr["amenity"~"^(hospital|clinic)$"]'] },
    { id: "atm", name: "ATMs", icon: "money", q: ['nwr["amenity"~"^(atm|bank)$"]'] },
    { id: "attraction", name: "Things to do", icon: "camera", q: ['nwr["tourism"~"^(attraction|museum|viewpoint|gallery|zoo|theme_park)$"]'] },
    { id: "park", name: "Parks", icon: "tree-evergreen", q: ['nwr["leisure"~"^(park|garden|nature_reserve)$"]["name"]'] },
    { id: "transit", name: "Transit", icon: "train", q: ['nwr["public_transport"="station"]', 'nwr["railway"~"^(station|halt|tram_stop)$"]', 'nwr["amenity"="bus_station"]'] }
];
function overpass(cat, s, w, n, e) {
    const bb = "(" + [s, w, n, e].map(v => v.toFixed(5)).join(",") + ")";
    return "[out:json][timeout:20];(" + cat.q.map(q => q + bb + ";").join("") + ");out center tags 120;";
}

// an address from OSM addr:* tags
function address(t) {
    const street = t["addr:street"] ? t["addr:street"] + (t["addr:housenumber"] ? " " + t["addr:housenumber"] : "") : "";
    return [street, t["addr:city"] || t["addr:place"] || "", t["addr:postcode"] || ""].filter(x => x).join(", ");
}
// what kind of place, from tags
function kindOf(t) {
    for (const k of ["amenity", "shop", "tourism", "leisure", "historic", "railway", "public_transport", "office", "craft", "natural", "place", "building"])
        if (t[k] && t[k] !== "yes") return t[k].replace(/_/g, " ");
    return "";
}

// ── opening hours: the common forms of OSM's opening_hours ("Mo-Fr 08:00-20:00; Sa 09:00-14:00; Su off",
// "24/7", "Mo-Su 10:00-02:00"). Returns { days: [7 × [[from, to] minutes]] (Mo first), raw } or null.
var DAYS = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];
function hours(text) {
    if (!text) return null;
    const raw = text.trim();
    if (raw === "24/7") return { days: DAYS.map(() => [[0, 1440]]), raw: raw, always: true };
    const days = DAYS.map(() => null);
    let understood = false;
    for (let rule of raw.split(";")) {
        rule = rule.trim();
        if (!rule) continue;
        const m = rule.match(/^((?:(?:Mo|Tu|We|Th|Fr|Sa|Su|PH)(?:-(?:Mo|Tu|We|Th|Fr|Sa|Su))?,?\s*)+)?\s*(.*)$/);
        if (!m) return { days: null, raw: raw };
        const which = [];
        if (m[1]) {
            for (const part of m[1].split(",").map(x => x.trim()).filter(x => x)) {
                if (part === "PH") continue;
                const r = part.split("-");
                const a = DAYS.indexOf(r[0]), b = r[1] ? DAYS.indexOf(r[1]) : a;
                if (a < 0 || b < 0) return { days: null, raw: raw };
                for (let d = a; ; d = (d + 1) % 7) { which.push(d); if (d === b) break; }
            }
            if (!which.length) continue;              // a public-holiday-only rule
        } else for (let d = 0; d < 7; d++) which.push(d);
        const times = m[2].trim();
        let spans = [];
        if (/^(off|closed)$/i.test(times)) spans = [];
        else {
            for (const t of times.split(",")) {
                const tm = t.trim().match(/^(\d{1,2}):(\d\d)\s*-\s*(\d{1,2}):(\d\d)\+?$/);
                if (!tm) return { days: null, raw: raw };
                const from = +tm[1] * 60 + +tm[2];
                let to = +tm[3] * 60 + +tm[4];
                if (to <= from) to += 1440;           // past midnight
                spans.push([from, to]);
            }
        }
        for (const d of which) days[d] = spans;
        understood = true;
    }
    if (!understood) return { days: null, raw: raw };
    return { days: days.map(x => x || []), raw: raw };
}
function hm(min) { min = ((min % 1440) + 1440) % 1440; return String(Math.floor(min / 60)).padStart(2, "0") + ":" + String(min % 60).padStart(2, "0") }
// open now? { open, text: "Open · closes 20:00" / "Closed · opens Mo 08:00" }
function openNow(h, date) {
    if (!h || !h.days) return null;
    if (h.always) return { open: true, text: "Open 24 hours" };
    const d = (date.getDay() + 6) % 7, min = date.getHours() * 60 + date.getMinutes();
    // today's spans, and yesterday's running past midnight
    const yd = (d + 6) % 7;
    for (const s of h.days[yd]) if (s[1] > 1440 && min < s[1] - 1440) return { open: true, text: "Open · closes " + hm(s[1]) };
    for (const s of h.days[d]) if (min >= s[0] && min < s[1]) return { open: true, text: "Open · closes " + hm(s[1]), soon: s[1] - min <= 60 };
    for (let k = 0; k < 7; k++) {
        const dd = (d + k) % 7;
        for (const s of h.days[dd]) if (k > 0 || s[0] > min) return { open: false, text: "Closed · opens " + (k === 0 ? "" : k === 1 ? "tomorrow " : DAYS[dd] + " ") + hm(s[0]) };
    }
    return { open: false, text: "Closed" };
}
function dayLine(spans) { return spans.length ? spans.map(s => hm(s[0]) + "–" + hm(s[1])).join(", ") : "Closed" }
