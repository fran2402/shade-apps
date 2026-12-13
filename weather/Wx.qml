import QtQuick
import Shade
import "Sky.js" as Sky

// The forecast for one place: Open-Meteo's forecast (hourly to 16 days, 15-minute precipitation,
// the upper air, the soil) and its air-quality model (pollutants, pollen). No key; one request each.
// Values arrive metric; t(), wind(), mm() and the unit labels convert for display.
QtObject {
    id: wx

    property var place: null                 // { name, sub, lat, lon }
    property var f: null                      // forecast
    property var aq: null                     // air quality
    property var models: null                 // the main models side by side (Open-Meteo), the next 3 days
    property bool loading: false
    property string error: ""
    property real updated: 0

    property string tempUnit: Store.value("weather/temp", "C")
    property string windUnit: Store.value("weather/wind", "km/h")
    onTempUnitChanged: Store.setValue("weather/temp", tempUnit)
    onWindUnitChanged: Store.setValue("weather/wind", windUnit)

    readonly property var hourlyVars: [
        "temperature_2m", "relative_humidity_2m", "dew_point_2m", "apparent_temperature", "precipitation_probability",
        "precipitation", "rain", "showers", "snowfall", "snow_depth", "weather_code", "pressure_msl", "surface_pressure",
        "cloud_cover", "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high", "visibility", "et0_fao_evapotranspiration",
        "vapour_pressure_deficit", "wind_speed_10m", "wind_direction_10m", "wind_gusts_10m", "soil_temperature_0cm",
        "soil_temperature_6cm", "soil_temperature_18cm", "soil_moisture_0_to_1cm", "soil_moisture_3_to_9cm", "uv_index",
        "is_day", "sunshine_duration", "cape", "lifted_index", "convective_inhibition", "freezing_level_height",
        "boundary_layer_height", "wet_bulb_temperature_2m", "temperature_850hPa", "wind_speed_850hPa",
        "wind_direction_850hPa", "temperature_500hPa", "geopotential_height_500hPa", "shortwave_radiation"]
    readonly property var dailyVars: [
        "weather_code", "temperature_2m_max", "temperature_2m_min", "apparent_temperature_max", "apparent_temperature_min",
        "sunrise", "sunset", "daylight_duration", "sunshine_duration", "uv_index_max", "precipitation_sum", "rain_sum",
        "snowfall_sum", "precipitation_hours", "precipitation_probability_max", "wind_speed_10m_max", "wind_gusts_10m_max",
        "wind_direction_10m_dominant", "shortwave_radiation_sum", "et0_fao_evapotranspiration"]
    readonly property var currentVars: [
        "temperature_2m", "relative_humidity_2m", "apparent_temperature", "is_day", "precipitation", "weather_code",
        "cloud_cover", "pressure_msl", "surface_pressure", "wind_speed_10m", "wind_direction_10m", "wind_gusts_10m"]
    readonly property var airVars: [
        "european_aqi", "us_aqi", "pm10", "pm2_5", "carbon_monoxide", "nitrogen_dioxide", "sulphur_dioxide", "ozone", "dust",
        "aerosol_optical_depth", "alder_pollen", "birch_pollen", "grass_pollen", "mugwort_pollen", "olive_pollen", "ragweed_pollen"]

    function get(url, done) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            let d = null;
            try { d = JSON.parse(x.responseText); } catch (e) {}
            done(x.status === 200 ? d : null, d && d.reason ? d.reason : x.status ? "HTTP " + x.status : "no connection");
        };
        x.open("GET", url);
        x.send();
    }

    function load() {
        if (!place) return;
        loading = true;
        error = "";
        const p = place, ll = "latitude=" + p.lat.toFixed(4) + "&longitude=" + p.lon.toFixed(4);
        get("https://api.open-meteo.com/v1/forecast?" + ll + "&timezone=auto&forecast_days=16&past_days=1"
            + "&hourly=" + hourlyVars.join(",") + "&daily=" + dailyVars.join(",") + "&current=" + currentVars.join(",")
            + "&minutely_15=precipitation,precipitation_probability", function (d, why) {
            if (p !== wx.place) return;
            wx.loading = false;
            if (!d || d.error) { wx.error = "forecast: " + why; return; }
            wx.f = d;
            wx.updated = Date.now();
        });
        get("https://air-quality-api.open-meteo.com/v1/air-quality?" + ll + "&timezone=auto&forecast_days=4"
            + "&current=" + airVars.join(",") + "&hourly=european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide", function (d) {
            if (p !== wx.place) return;
            wx.aq = d && !d.error ? d : null;
        });
    }
    // the same forecast from each of the big models: how far they agree is how sure the forecast is
    readonly property var modelList: [{ id: "ecmwf_ifs025", name: "ECMWF" }, { id: "gfs_seamless", name: "GFS" }, { id: "icon_seamless", name: "ICON" },
                                      { id: "meteofrance_seamless", name: "Météo-France" }, { id: "ukmo_seamless", name: "UK Met Office" }]
    function loadModels() {
        const p = place, ll = "latitude=" + p.lat.toFixed(4) + "&longitude=" + p.lon.toFixed(4);
        get("https://api.open-meteo.com/v1/forecast?" + ll + "&timezone=auto&forecast_days=3&hourly=temperature_2m,precipitation&models="
            + modelList.map(m => m.id).join(","), function (d) {
            if (p !== wx.place || !d || d.error) return;
            const out = [];
            for (const m of wx.modelList) {
                const t = d.hourly["temperature_2m_" + m.id], pr = d.hourly["precipitation_" + m.id];
                if (t && t.some(v => v !== null)) out.push({ id: m.id, name: m.name, temp: t, rain: pr || [] });
            }
            wx.models = { time: d.hourly.time, list: out };
        });
    }
    onPlaceChanged: { f = null; aq = null; models = null; load(); loadModels() }
    property Timer refresher: Timer { interval: 10 * 60 * 1000; repeat: true; running: !!wx.place; onTriggered: wx.load() }

    // ── the place's own clock: Open-Meteo's times are its local wall time, without an offset
    property real now: Date.now()
    property Timer ticker: Timer { interval: 30000; repeat: true; running: true; onTriggered: wx.now = Date.now() }
    readonly property int offset: f ? f.utc_offset_seconds : 0
    function iso(ms) { return new Date(ms + offset * 1000).toISOString().slice(0, 16) }
    function msOf(isoText) { return Date.parse(isoText + ":00Z") - offset * 1000 }
    function clock(ms) { return iso(ms).slice(11, 16) }
    readonly property string localNow: iso(now)

    readonly property var hr: f ? f.hourly : null
    readonly property var dy: f ? f.daily : null
    readonly property var cur: f ? f.current : null
    readonly property var mq: f ? f.minutely_15 : null
    readonly property var air: aq ? aq.current : null
    readonly property int nowIndex: hr ? Math.max(0, hr.time.indexOf(localNow.slice(0, 13) + ":00")) : 0
    readonly property int today: dy ? Math.max(0, dy.time.indexOf(localNow.slice(0, 10))) : 0
    function h(key, i) { return hr && hr[key] ? hr[key][i === undefined ? nowIndex : i] : undefined }
    function d(key, i) { return dy && dy[key] ? dy[key][i === undefined ? today : i] : undefined }

    // ── units
    readonly property string tLabel: "°" + tempUnit
    function tv(c) { return c === undefined || c === null ? NaN : tempUnit === "F" ? c * 9 / 5 + 32 : c }
    function t(c, unit) { const v = tv(c); return isNaN(v) ? "—" : Math.round(v) + (unit ? tLabel : "°") }
    function wv(kmh) { return windUnit === "m/s" ? kmh / 3.6 : windUnit === "mph" ? kmh / 1.609344 : windUnit === "kn" ? kmh / 1.852 : kmh }
    function wind(kmh, unit) {
        if (kmh === undefined || kmh === null) return "—";
        const v = wv(kmh);
        return (windUnit === "m/s" ? v.toFixed(1) : Math.round(v)) + (unit === false ? "" : " " + windUnit);
    }
    function mm(v) { return v === undefined || v === null ? "—" : (v >= 10 ? Math.round(v) : v.toFixed(1)) + " mm" }
    function km(m) { return m === undefined || m === null ? "—" : m >= 10000 ? Math.round(m / 1000) + " km" : (m / 1000).toFixed(1) + " km" }

    // ── what the next hours hold, in words: from the 15-minute precipitation
    readonly property string nowcast: {
        if (!mq) return "";
        const start = mq.time.indexOf(localNow.slice(0, 14) + ["00", "15", "30", "45"][Math.floor(+localNow.slice(14, 16) / 15)]);
        if (start < 0) return "";
        const rain = i => (mq.precipitation[i] || 0) >= 0.1;
        const now = rain(start);
        for (let i = start + 1; i < Math.min(mq.time.length, start + 24); i++) {
            if (rain(i) !== now) {
                const when = mq.time[i].slice(11, 16);
                const snow = (h("temperature_2m") || 5) < 1;
                const what = snow ? "Snow" : "Rain";
                return now ? what + " stopping around " + when : what + " starting around " + when;
            }
        }
        return now ? "Precipitation for the next 6 hours" : "No precipitation for the next 6 hours";
    }
    // now against the same hour yesterday (the forecast starts a day back)
    readonly property real vsYesterday: {
        const a = h("temperature_2m"), b = hr && nowIndex >= 24 ? hr.temperature_2m[nowIndex - 24] : undefined;
        return a === undefined || b === undefined || a === null || b === null ? NaN : tv(a) - tv(b);
    }
    readonly property string yesterdayText: isNaN(vsYesterday) ? "" : Math.abs(vsYesterday) < 1 ? "about as warm as yesterday"
        : Math.round(Math.abs(vsYesterday)) + "° " + (vsYesterday > 0 ? "warmer" : "colder") + " than yesterday"
    // the next precipitation past the 15-minute nowcast: an hour with ≥ 0.2 mm, or a likely one
    readonly property string nextRain: {
        if (!hr) return "";
        for (let i = nowIndex; i < hr.time.length; i++) {
            if ((hr.precipitation[i] || 0) >= 0.2 || (hr.precipitation_probability[i] || 0) >= 60) {
                if (i === nowIndex) return "";
                const t = hr.time[i], day = t.slice(0, 10), snow = (hr.snowfall[i] || 0) > 0.1;
                const when = day === localNow.slice(0, 10) ? "today " : day === iso(now + 86400000).slice(0, 10) ? "tomorrow " : Qt.formatDate(new Date(day + "T12:00:00"), "dddd ");
                return (snow ? "Snow" : "Rain") + " next " + when + t.slice(11, 16);
            }
        }
        return "No rain in the next two weeks";
    }
    // a sentence for the day: what's coming
    readonly property string summary: {
        if (!dy) return "";
        const i = today, code = d("weather_code"), hi = d("temperature_2m_max"), lo = d("temperature_2m_min");
        const pr = d("precipitation_sum"), pp = d("precipitation_probability_max"), g = d("wind_gusts_10m_max");
        let s = Sky.word(code) + " today, " + t(lo) + " to " + t(hi) + ".";
        if (pr >= 0.5) s += " " + mm(pr) + " of " + (d("snowfall_sum") > 0.5 ? "snow and rain" : "rain") + " expected (" + pp + "%).";
        if (g >= 50) s += " Gusts up to " + wind(g) + ".";
        const tm = dy.temperature_2m_max[i + 1];
        if (tm !== undefined) {
            const diff = tm - hi;
            s += " Tomorrow " + (Math.abs(diff) < 1.5 ? "about the same" : diff > 0 ? Math.round(Math.abs(tv(tm) - tv(hi))) + "° warmer" : Math.round(Math.abs(tv(tm) - tv(hi))) + "° cooler")
               + ", " + Sky.word(dy.weather_code[i + 1]).toLowerCase() + ".";
        }
        return s;
    }
}
