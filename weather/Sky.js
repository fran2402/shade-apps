.pragma library

// What the numbers mean: WMO weather codes, wind, air, UV, the moon. Plain functions, no state.

const WORDS = {
    0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Rime fog",
    51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle", 56: "Freezing drizzle", 57: "Freezing drizzle",
    61: "Light rain", 63: "Rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Heavy freezing rain",
    71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains", 80: "Light showers", 81: "Showers",
    82: "Violent showers", 85: "Snow showers", 86: "Heavy snow showers", 95: "Thunderstorm",
    96: "Thunderstorm, hail", 99: "Thunderstorm, heavy hail"
};

function word(code) { return WORDS[code] || "—" }

// a Phosphor icon for a code, by day or night
function icon(code, day) {
    if (code === undefined || code === null) return "cloud";
    if (code <= 1) return day ? "sun" : "moon";
    if (code === 2) return day ? "cloud-sun" : "cloud-moon";
    if (code === 3) return "cloud";
    if (code === 45 || code === 48) return "cloud-fog";
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "cloud-snow";
    if (code >= 95) return "cloud-lightning";
    return "cloud-rain";
}

// the accent a code is drawn in: sun warm, rain cool, storms loud
function tone(code, day, th) {
    if (code <= 1) return day ? th.yellow : th.textBody;
    if (code === 2) return day ? th.yellow : th.textMuted;
    if (code === 3 || code === 45 || code === 48) return th.textMuted;
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return th.textPrimary;
    if (code >= 95) return th.tertiary;
    return th.primary;
}

const COMPASS = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];
function compass(deg) { return deg === undefined || deg === null ? "—" : COMPASS[Math.round(((deg % 360) + 360) % 360 / 22.5) % 16] }

// Beaufort force and its name, from km/h
const BFT = [[1, "Calm"], [6, "Light air"], [12, "Light breeze"], [20, "Gentle breeze"], [29, "Moderate breeze"],
             [39, "Fresh breeze"], [50, "Strong breeze"], [62, "Near gale"], [75, "Gale"], [89, "Strong gale"],
             [103, "Storm"], [118, "Violent storm"], [1e9, "Hurricane force"]];
function beaufort(kmh) {
    for (let i = 0; i < BFT.length; i++) if (kmh < BFT[i][0]) return { force: i, name: BFT[i][1] };
    return { force: 12, name: "Hurricane force" };
}

function uvWord(uv) {
    return uv < 3 ? "Low" : uv < 6 ? "Moderate" : uv < 8 ? "High" : uv < 11 ? "Very high" : "Extreme";
}
function uvColor(uv, th) { return uv < 3 ? th.green : uv < 6 ? th.yellow : uv < 8 ? th.orange : uv < 11 ? th.red : th.tertiary }

// European AQI bands
function aqiWord(a) {
    return a <= 20 ? "Good" : a <= 40 ? "Fair" : a <= 60 ? "Moderate" : a <= 80 ? "Poor" : a <= 100 ? "Very poor" : "Extremely poor";
}
function aqiColor(a, th) { return a <= 20 ? th.green : a <= 40 ? th.secondary : a <= 60 ? th.yellow : a <= 80 ? th.orange : a <= 100 ? th.red : th.tertiary }

// pollen, grains/m³ (the EAN's rough bands, the same for every plant here)
function pollenWord(g) { return g < 1 ? "None" : g < 10 ? "Low" : g < 50 ? "Moderate" : g < 200 ? "High" : "Very high" }

function visWord(m) {
    return m < 200 ? "Dense fog" : m < 1000 ? "Fog" : m < 4000 ? "Mist" : m < 10000 ? "Hazy" : m < 20000 ? "Good" : "Excellent";
}
function humidityWord(dew) {
    return dew < 5 ? "Dry" : dew < 13 ? "Comfortable" : dew < 16 ? "Pleasant" : dew < 19 ? "Humid" : dew < 22 ? "Muggy" : "Oppressive";
}
// CAPE in J/kg: how much energy a rising parcel finds
function capeWord(c) { return c < 100 ? "Stable" : c < 1000 ? "Marginal" : c < 2500 ? "Moderate" : c < 4000 ? "Strong" : "Extreme" }
function liftedWord(li) { return li > 2 ? "Stable" : li > 0 ? "Weakly stable" : li > -3 ? "Unstable" : li > -6 ? "Very unstable" : "Extremely unstable" }

// pressure tendency over three hours (hPa)
function trendWord(d) {
    const a = Math.abs(d);
    const how = a < 0.1 ? "Steady" : a < 1.5 ? "slowly" : a < 3.5 ? "" : a < 6 ? "quickly" : "very fast";
    if (how === "Steady") return how;
    return (d > 0 ? "Rising" : "Falling") + (how.length ? " " + how : "");
}

// ── the moon: phase from the synodic month (good to a few hours), and its name
const SYNODIC = 29.530588853;
const NEW_2000 = Date.UTC(2000, 0, 6, 18, 14) / 86400000;      // a known new moon
function moonAge(ms) {
    const d = ms / 86400000 - NEW_2000;
    return ((d % SYNODIC) + SYNODIC) % SYNODIC;                  // days since new
}
function moonPhase(ms) { return moonAge(ms) / SYNODIC }           // 0 new, 0.5 full
function moonLit(ms) { return (1 - Math.cos(2 * Math.PI * moonPhase(ms))) / 2 }
function moonName(ms) {
    const p = moonPhase(ms);
    return p < 0.0339 || p >= 0.9661 ? "New moon" : p < 0.2161 ? "Waxing crescent" : p < 0.2839 ? "First quarter"
         : p < 0.4661 ? "Waxing gibbous" : p < 0.5339 ? "Full moon" : p < 0.7161 ? "Waning gibbous"
         : p < 0.7839 ? "Last quarter" : "Waning crescent";
}
// the next time the phase reaches `target` (0 new, 0.5 full) after ms
function nextPhase(ms, target) {
    let dp = target - moonPhase(ms);
    if (dp <= 0.005) dp += 1;
    return ms + dp * SYNODIC * 86400000;
}

// ── text
function hm(iso) { return iso ? iso.slice(11, 16) : "—" }
function dur(sec) {
    if (sec === undefined || sec === null) return "—";
    const h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60);
    return h ? h + " h " + (m < 10 ? "0" : "") + m + " min" : m + " min";
}

// when the sun crosses an elevation (degrees; 0 ≈ the horizon, 6 golden hour's top, −4 its end,
// −6 blue hour's end) on the day of `ms`, rising and setting, as ms; NaN when it never does
// (the sunrise equation: good to a minute or so)
function sunCross(ms, lat, lon, elev) {
    const rad = Math.PI / 180, J2000 = 2451545;
    const jd = ms / 86400000 + 2440587.5;
    const n = Math.ceil(jd - J2000 + 0.0008 - 0.5);
    const js = n - lon / 360;
    const M = (357.5291 + 0.98560028 * js) % 360;
    const C = 1.9148 * Math.sin(M * rad) + 0.02 * Math.sin(2 * M * rad) + 0.0003 * Math.sin(3 * M * rad);
    const L = (M + C + 180 + 102.9372) % 360;
    const transit = J2000 + js + 0.0053 * Math.sin(M * rad) - 0.0069 * Math.sin(2 * L * rad);
    const sd = Math.sin(L * rad) * Math.sin(23.4397 * rad), cd = Math.cos(Math.asin(sd));
    const cw = (Math.sin(elev * rad) - Math.sin(lat * rad) * sd) / (Math.cos(lat * rad) * cd);
    if (cw < -1 || cw > 1) return { rise: NaN, set: NaN, noon: (transit - 2440587.5) * 86400000 };
    const w = Math.acos(cw) / rad / 360;
    return { rise: (transit - w - 2440587.5) * 86400000, set: (transit + w - 2440587.5) * 86400000, noon: (transit - 2440587.5) * 86400000 };
}
