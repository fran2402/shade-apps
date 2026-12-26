import QtQuick
import QtQuick.Layouts
import Shade
import "Sky.js" as Sky

// The sixteen days, then the conditions in detail: wind, humidity, pressure, visibility, UV, precipitation, clouds, the sun
// (with golden and blue hour) and the moon, the big models side by side, the air (pollutants and pollen), the atmosphere above (stability, freezing level,
// the upper air) and the soil. Each card: the figure, a drawing, what it means.
GridLayout {
    id: dt
    required property var wx
    columns: Math.max(1, Math.floor(width / Theme.px(290)))
    columnSpacing: Theme.s3
    rowSpacing: Theme.s3
    readonly property real cardH: Theme.px(196)
    readonly property int i: wx.nowIndex
    function h(k, j) { return wx.h(k, j === undefined ? i : j) }
    function n(v, digits) { return v === undefined || v === null ? "—" : digits ? v.toFixed(digits) : Math.round(v) }
    function sumHours(key, from, to) {
        let s = 0;
        if (!wx.hr) return 0;
        for (let k = Math.max(0, from); k < Math.min(wx.hr.time.length, to); k++) s += wx.hr[key][k] || 0;
        return s;
    }

    // ── the days, beside the first cards
    signal pick(int day)
    property alias picked: daysCard.picked
    Days {
        id: daysCard
        wx: dt.wx
        Layout.fillWidth: true
        Layout.columnSpan: dt.columns >= 3 ? 2 : dt.columns
        Layout.rowSpan: 3
        Layout.preferredHeight: dt.cardH * 3 + dt.rowSpacing * 2
        Layout.preferredWidth: 1
        onPick: d => dt.pick(d)
    }

    // ── wind
    Card {
        id: cWind
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "wind"; title: "wind"
        readonly property var bf: Sky.beaufort(dt.h("wind_speed_10m") || 0)
        context: "force " + bf.force
        Row {
            anchors.fill: parent
            spacing: Theme.s3
            WindDial {
                width: Math.min(parent.height, parent.width * 0.5); height: width
                from: dt.h("wind_direction_10m") || 0
                speed: dt.wx.wind(dt.h("wind_speed_10m"), false)
                unit: dt.wx.windUnit
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                width: parent.width - parent.children[0].width - parent.spacing
                Txt { text: cWind.bf.name; font.weight: Theme.wStrong; width: parent.width; elide: Text.ElideRight }
                Txt { text: "from the " + Sky.compass(dt.h("wind_direction_10m")) + " · " + dt.n(dt.h("wind_direction_10m")) + "°"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Txt { text: "gusts " + dt.wx.wind(dt.h("wind_gusts_10m")); color: dt.h("wind_gusts_10m") >= 60 ? Theme.orange : Theme.textBody; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                Txt { text: "1.5 km up " + dt.wx.wind(dt.h("wind_speed_850hPa")) + " " + Sky.compass(dt.h("wind_direction_850hPa")); color: Theme.textFaint; font.pixelSize: Theme.fsCaption; width: parent.width; wrapMode: Text.Wrap }
            }
        }
    }

    // ── humidity
    Card {
        id: cHum
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "drop-half"; title: "humidity"
        readonly property real dew: dt.h("dew_point_2m") || 0
        Column {
            anchors.fill: parent
            spacing: Theme.s2
            Big { width: parent.width; value: dt.n(dt.h("relative_humidity_2m")); unit: "%"; sub: Sky.humidityWord(cHum.dew) }
            Meter { width: parent.width; frac: (dt.h("relative_humidity_2m") || 0) / 100; fill: Theme.secondary }
            Txt {
                width: parent.width; wrapMode: Text.Wrap
                text: "Dew point " + dt.wx.t(cHum.dew, true) + ", wet bulb " + dt.wx.t(dt.h("wet_bulb_temperature_2m"), true) + "."
                color: Theme.textMuted; font.pixelSize: Theme.fsSmall
            }
        }
    }

    // ── pressure
    Card {
        id: cPres
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "gauge"; title: "pressure"
        readonly property real p: dt.h("pressure_msl") || 1013
        readonly property real trend: p - (dt.h("pressure_msl", dt.i - 3) || p)
        context: Sky.trendWord(trend).toLowerCase()
        Row {
            anchors.fill: parent
            spacing: Theme.s3
            Gauge {
                width: Math.min(parent.height * 1.2, parent.width * 0.55); height: parent.height
                lo: 970; hi: 1050; step: 10
                value: cPres.p
                tint: Theme.secondary
                text: Math.round(cPres.p)
                sub: "hPa"
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                width: parent.width - parent.children[0].width - parent.spacing
                Row {
                    spacing: Theme.px(4)
                    Icon { name: cPres.trend >= 0 ? "arrow-up" : "arrow-down"; size: Theme.px(13); color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: (cPres.trend >= 0 ? "+" : "") + cPres.trend.toFixed(1) + " in 3 h"; font.weight: Theme.wStrong }
                }
                Txt { text: "surface " + dt.n(dt.h("surface_pressure")) + " hPa"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Txt {
                    width: parent.width; wrapMode: Text.Wrap
                    readonly property real p: cPres.p
                    text: p < 1000 ? "Low pressure: unsettled." : p > 1022 ? "High pressure: settled." : "Near average."
                    color: Theme.textFaint; font.pixelSize: Theme.fsCaption
                }
            }
        }
    }

    // ── UV
    Card {
        id: cUv
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "sun-dim"; title: "UV index"
        readonly property real uv: dt.h("uv_index") || 0
        readonly property real max: dt.wx.d("uv_index_max") || 0
        context: "max " + max.toFixed(1) + " today"
        Column {
            anchors.fill: parent
            spacing: Theme.s2
            Big { width: parent.width; value: cUv.uv.toFixed(1); sub: Sky.uvWord(cUv.uv); tint: Sky.uvColor(cUv.uv, Theme) }
            Item {
                width: parent.width; height: Theme.px(10)
                Rectangle {
                    anchors.fill: parent; radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.green }
                        GradientStop { position: 0.3; color: Theme.yellow }
                        GradientStop { position: 0.55; color: Theme.orange }
                        GradientStop { position: 0.8; color: Theme.red }
                        GradientStop { position: 1; color: Theme.tertiary }
                    }
                }
                Rectangle {
                    width: Theme.px(12); height: width; radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.width * Math.min(1, cUv.uv / 11) - width / 2
                    color: Theme.textPrimary; border.width: Theme.px(2); border.color: Theme.base
                }
            }
            Txt {
                width: parent.width; wrapMode: Text.Wrap
                text: cUv.max >= 3 ? "Protection advised around midday." : "No protection needed today."
                color: Theme.textMuted; font.pixelSize: Theme.fsSmall
            }
        }
    }

    // ── visibility
    Card {
        id: cVis
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "eye"; title: "visibility"
        readonly property real v: dt.h("visibility") || 0
        Column {
            anchors.fill: parent
            spacing: Theme.s2
            Big { width: parent.width; value: dt.wx.km(cVis.v).split(" ")[0]; unit: "km"; sub: Sky.visWord(cVis.v) }
            Meter { width: parent.width; frac: Math.min(1, cVis.v / 40000); fill: Theme.textBody }
            Txt {
                width: parent.width; wrapMode: Text.Wrap
                readonly property real spread: (dt.h("temperature_2m") || 0) - (dt.h("dew_point_2m") || 0)
                text: spread < 2 ? "Air close to saturation (" + spread.toFixed(1) + "° above the dew point): fog likely." : "Temperature " + spread.toFixed(0) + "° above the dew point."
                color: Theme.textMuted; font.pixelSize: Theme.fsSmall
            }
        }
    }

    // ── precipitation
    Card {
        id: cPrec
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "drop"; title: "precipitation"
        readonly property int day0: dt.wx.hr ? dt.wx.hr.time.indexOf(dt.wx.localNow.slice(0, 10) + "T00:00") : 0
        readonly property real sofar: dt.sumHours("precipitation", day0, dt.i)
        readonly property real next24: dt.sumHours("precipitation", dt.i, dt.i + 24)
        context: dt.wx.d("precipitation_hours") !== undefined ? dt.n(dt.wx.d("precipitation_hours")) + " h of it today" : ""
        Column {
            anchors.fill: parent
            spacing: Theme.s2
            Big { width: parent.width; value: dt.wx.mm(cPrec.next24).split(" ")[0]; unit: "mm"; sub: "in the next 24 hours" }
            Grid {
                width: parent.width; columns: 2; spacing: Theme.s2
                readonly property real cw: (width - spacing) / 2
                Kv { width: parent.cw; key: "today so far"; value: dt.wx.mm(cPrec.sofar) }
                Kv { width: parent.cw; key: "today total"; value: dt.wx.mm(dt.wx.d("precipitation_sum")) }
                Kv { width: parent.cw; key: "snow today"; value: (dt.wx.d("snowfall_sum") || 0).toFixed(1) + " cm" }
                Kv { width: parent.cw; key: "snow depth"; value: Math.round((dt.h("snow_depth") || 0) * 100) + " cm" }
            }
        }
    }

    // ── clouds
    Card {
        id: cCloud
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "cloud"; title: "clouds"
        context: dt.n(dt.h("cloud_cover")) + "% cover"
        Column {
            anchors.fill: parent
            spacing: Theme.px(10)
            Repeater {
                model: [["high", "cloud_cover_high", "above 8 km"], ["middle", "cloud_cover_mid", "3 – 8 km"], ["low", "cloud_cover_low", "below 3 km"]]
                Column {
                    required property var modelData
                    width: parent.width
                    spacing: Theme.px(4)
                    Row {
                        width: parent.width
                        Txt { text: modelData[0]; font.weight: Theme.wStrong; width: parent.width * 0.4 }
                        Txt { text: modelData[2]; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; width: parent.width * 0.4 }
                        Txt { text: dt.n(dt.h(modelData[1])) + "%"; horizontalAlignment: Text.AlignRight; width: parent.width * 0.2; font.weight: Theme.wStrong }
                    }
                    Meter { width: parent.width; frac: (dt.h(modelData[1]) || 0) / 100; fill: Theme.textBody }
                }
            }
        }
    }

    // ── sun
    Card {
        id: cSun
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "sun-horizon"; title: "sun"
        readonly property real rise: dt.wx.dy ? dt.wx.msOf(dt.wx.d("sunrise")) : 0
        readonly property real set: dt.wx.dy ? dt.wx.msOf(dt.wx.d("sunset")) : 0
        readonly property real len: dt.wx.d("daylight_duration") || 0
        readonly property real change: dt.wx.dy && dt.wx.today > 0 ? len - dt.wx.dy.daylight_duration[dt.wx.today - 1] : 0
        context: Sky.dur(len) + " of day"
        Column {
            anchors.fill: parent
            spacing: Theme.px(4)
            SunArc {
                width: parent.width; height: parent.height - info.height - gold.height - parent.spacing * 2
                frac: cSun.set > cSun.rise ? (dt.wx.now - cSun.rise) / (cSun.set - cSun.rise) : 0.5
                nightLen: cSun.len > 0 ? (86400 - cSun.len) / cSun.len : 1
            }
            Row {
                id: info
                width: parent.width
                Txt { width: parent.width / 3; text: "↑ " + Sky.hm(dt.wx.d("sunrise")); font.weight: Theme.wStrong }
                Txt {
                    width: parent.width / 3; horizontalAlignment: Text.AlignHCenter
                    text: (cSun.change >= 0 ? "+" : "−") + Math.abs(Math.round(cSun.change / 60)) + " min"
                    color: Theme.textMuted; font.pixelSize: Theme.fsSmall
                }
                Txt { width: parent.width / 3; horizontalAlignment: Text.AlignRight; text: "↓ " + Sky.hm(dt.wx.d("sunset")); font.weight: Theme.wStrong }
            }
            // the photographers' hours: golden (sun 6° to −4°), blue (−4° to −6°), this evening
            Txt {
                id: gold
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                readonly property var p: dt.wx.place
                readonly property var g6: p ? Sky.sunCross(dt.wx.now, p.lat, p.lon, 6) : null
                readonly property var g4: p ? Sky.sunCross(dt.wx.now, p.lat, p.lon, -4) : null
                readonly property var b6: p ? Sky.sunCross(dt.wx.now, p.lat, p.lon, -6) : null
                visible: !!g6 && !isNaN(g4.set)
                text: visible ? "golden " + dt.wx.clock(isNaN(g6.set) ? g6.noon : g6.set) + "–" + dt.wx.clock(g4.set) + "  ·  blue " + dt.wx.clock(g4.set) + "–" + dt.wx.clock(b6.set) : ""
                color: Theme.yellow; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
            }
        }
    }

    // ── moon
    Card {
        id: cMoon
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "moon-stars"; title: "moon"
        readonly property real ph: Sky.moonPhase(dt.wx.now)
        context: Math.round(Sky.moonLit(dt.wx.now) * 100) + "% lit"
        Row {
            anchors.fill: parent
            spacing: Theme.s4
            MoonDisc { width: Math.min(parent.height * 0.8, parent.width * 0.4); height: width; phase: cMoon.ph; anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                Txt { text: Sky.moonName(dt.wx.now); font.weight: Theme.wStrong }
                Txt { text: "day " + Math.floor(Sky.moonAge(dt.wx.now) + 1) + " of 29.5"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Txt { text: "full " + Qt.formatDate(new Date(Sky.nextPhase(dt.wx.now, 0.5)), "ddd d MMM"); color: Theme.textBody; font.pixelSize: Theme.fsSmall }
                Txt { text: "new " + Qt.formatDate(new Date(Sky.nextPhase(dt.wx.now, 0)), "ddd d MMM"); color: Theme.textBody; font.pixelSize: Theme.fsSmall }
            }
        }
    }

    // ── the models side by side: their temperatures for the next two days, their rain; how far apart
    // they are is how sure the forecast is
    Card {
        id: cModels
        Layout.fillWidth: true; Layout.columnSpan: Math.min(2, dt.columns); Layout.preferredHeight: dt.cardH
        icon: "chart-line"; title: "models"
        readonly property var m: dt.wx.models
        // from this hour, 48 hours
        readonly property int from: m ? Math.max(0, m.time.indexOf(dt.wx.localNow.slice(0, 13) + ":00")) : 0
        readonly property var spread: {
            if (!m || !m.list.length) return null;
            const at = from + 24, ts = m.list.map(x => x.temp[at]).filter(v => v !== null && v !== undefined);
            const rs = m.list.map(x => x.rain.slice(from, from + 24).reduce((a, b) => a + (b || 0), 0));
            return { t: ts.length ? Math.max(...ts) - Math.min(...ts) : 0, rmin: Math.min(...rs), rmax: Math.max(...rs) };
        }
        readonly property var colors: [Theme.primary, Theme.tertiary, Theme.secondary, Theme.orange, Theme.green]
        context: !spread ? "loading…" : spread.t < 1.5 ? "they agree: a sure forecast" : spread.t < 4 ? "they differ a little" : "they disagree: an unsure forecast"
        Row {
            anchors.fill: parent
            spacing: Theme.s4
            visible: !!cModels.m
            Canvas {
                id: mc
                width: parent.width - legendCol.width - parent.spacing
                height: parent.height
                readonly property var m: cModels.m
                onMChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d"), w = width, h = height - Theme.px(14);
                    c.reset();
                    if (!m || !m.list.length) return;
                    const f = cModels.from, n = 48;
                    let lo = Infinity, hi = -Infinity;
                    for (const x of m.list) for (let i = f; i < f + n; i++) { const v = x.temp[i]; if (v !== null && v !== undefined) { lo = Math.min(lo, v); hi = Math.max(hi, v); } }
                    lo -= 1; hi += 1;
                    const X = i => (i - f) / (n - 1) * w, Y = v => h - (v - lo) / (hi - lo) * h;
                    // midnights
                    c.strokeStyle = "" + Theme.hair; c.lineWidth = 1;
                    for (let i = f; i < f + n; i++) if (m.time[i] && m.time[i].endsWith("T00:00")) { c.beginPath(); c.moveTo(X(i), 0); c.lineTo(X(i), h); c.stroke(); }
                    m.list.forEach((x, k) => {
                        c.strokeStyle = "" + cModels.colors[k % cModels.colors.length];
                        c.lineWidth = 2;
                        c.beginPath();
                        let started = false;
                        for (let i = f; i < f + n; i++) {
                            const v = x.temp[i];
                            if (v === null || v === undefined) continue;
                            if (!started) { c.moveTo(X(i), Y(v)); started = true; } else c.lineTo(X(i), Y(v));
                        }
                        c.stroke();
                    });
                    c.fillStyle = "" + Theme.textFaint;
                    c.font = Theme.canvasFont(Theme.fsMicro);
                    c.fillText(dt.wx.t(hi - 1), 2, Theme.fsMicro + 1);
                    c.fillText(dt.wx.t(lo + 1), 2, h - 3);
                    c.fillText("now", 0, height - 2);
                    c.fillText("+24 h", X(f + 24) - 12, height - 2);
                    c.fillText("+48 h", w - 30, height - 2);
                }
            }
            Column {
                id: legendCol
                width: Theme.px(190)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(5)
                Repeater {
                    model: cModels.m ? cModels.m.list : []
                    Row {
                        required property var modelData
                        required property int index
                        width: legendCol.width
                        spacing: Theme.s2
                        Rectangle { width: Theme.px(10); height: Theme.px(3); radius: 1; color: cModels.colors[index % cModels.colors.length]; anchors.verticalCenter: parent.verticalCenter }
                        Txt { text: modelData.name; width: Theme.px(104); font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; elide: Text.ElideRight }
                        Txt {
                            text: dt.wx.mm(modelData.rain.slice(cModels.from, cModels.from + 24).reduce((a, b) => a + (b || 0), 0))
                            color: Theme.textMuted; font.pixelSize: Theme.fsCaption
                        }
                    }
                }
                Txt {
                    width: legendCol.width; wrapMode: Text.Wrap
                    text: cModels.spread ? "rain in the next 24 h · tomorrow at this hour " + Math.round(cModels.spread.t * (dt.wx.tempUnit === "F" ? 1.8 : 1)) + "° apart" : ""
                    color: Theme.textFaint; font.pixelSize: Theme.fsMicro
                }
            }
        }
    }

    // ── the air
    Card {
        id: cAir
        Layout.fillWidth: true; Layout.columnSpan: Math.min(2, dt.columns); Layout.preferredHeight: dt.cardH
        icon: "leaf"; title: "air quality"
        readonly property var air: dt.wx.air
        readonly property real eaqi: air ? air.european_aqi || 0 : 0
        context: air ? "US AQI " + dt.n(air.us_aqi) : "no data here"
        Row {
            anchors.fill: parent
            spacing: Theme.s4
            visible: !!cAir.air
            Column {
                width: Theme.px(120)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Big { value: dt.n(cAir.eaqi); unit: "EAQI"; tint: Sky.aqiColor(cAir.eaqi, Theme) }
                Txt { text: Sky.aqiWord(cAir.eaqi); font.weight: Theme.wStrong }
            }
            Grid {
                width: parent.width - Theme.px(120) - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                columns: 2
                columnSpacing: Theme.s4
                rowSpacing: Theme.px(8)
                readonly property real cw: (width - columnSpacing) / 2
                Repeater {
                    // name, key, the EU's guide level (µg/m³) the bar fills up to
                    model: [["PM2.5", "pm2_5", 25], ["PM10", "pm10", 50], ["O₃ ozone", "ozone", 120], ["NO₂", "nitrogen_dioxide", 40],
                            ["SO₂", "sulphur_dioxide", 125], ["CO", "carbon_monoxide", 4000], ["dust", "dust", 50], ["aerosol depth", "aerosol_optical_depth", 1]]
                    Column {
                        required property var modelData
                        readonly property real v: dt.wx.air ? dt.wx.air[modelData[1]] || 0 : 0
                        width: parent.cw
                        spacing: Theme.px(3)
                        Row {
                            width: parent.width
                            Txt { text: modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; width: parent.width * 0.55 }
                            Txt { text: modelData[1] === "aerosol_optical_depth" ? parent.parent.v.toFixed(2) : Math.round(parent.parent.v) + " µg/m³"; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; width: parent.width * 0.45; horizontalAlignment: Text.AlignRight }
                        }
                        Meter {
                            width: parent.width; height: Theme.px(4)
                            frac: parent.v / modelData[2]
                            fill: parent.v > modelData[2] ? Theme.orange : parent.v > modelData[2] * 0.5 ? Theme.yellow : Theme.green
                        }
                    }
                }
            }
        }
    }

    // ── pollen (Europe only)
    Card {
        id: cPol
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "flower"; title: "pollen"
        readonly property var air: dt.wx.air
        readonly property bool has: !!air && air.birch_pollen !== null && air.birch_pollen !== undefined
        context: has ? "grains/m³" : "Europe only"
        Column {
            anchors.fill: parent
            spacing: Theme.px(5)
            visible: cPol.has
            Repeater {
                model: [["Grass", "grass_pollen"], ["Birch", "birch_pollen"], ["Alder", "alder_pollen"], ["Ragweed", "ragweed_pollen"], ["Mugwort", "mugwort_pollen"], ["Olive", "olive_pollen"]]
                Row {
                    required property var modelData
                    readonly property real v: dt.wx.air ? dt.wx.air[modelData[1]] || 0 : 0
                    width: parent.width
                    Txt { text: modelData[0]; width: parent.width * 0.38; font.pixelSize: Theme.fsSmall }
                    Txt { text: Sky.pollenWord(parent.v); width: parent.width * 0.38; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; color: parent.v >= 50 ? Theme.orange : parent.v >= 10 ? Theme.yellow : parent.v >= 1 ? Theme.textBody : Theme.textFaint }
                    Txt { text: Math.round(parent.v); width: parent.width * 0.24; horizontalAlignment: Text.AlignRight; font.pixelSize: Theme.fsSmall; color: Theme.textMuted }
                }
            }
        }
        Note { visible: !cPol.has; anchors.centerIn: parent; text: "The pollen model covers Europe only." }
    }

    // ── the atmosphere above
    Card {
        id: cAtm
        Layout.fillWidth: true; Layout.columnSpan: Math.min(2, dt.columns); Layout.preferredHeight: dt.cardH
        icon: "mountains"; title: "atmosphere"
        readonly property real cape: dt.h("cape") || 0
        readonly property real li: dt.h("lifted_index") || 0
        context: Sky.capeWord(cape).toLowerCase() + " · " + Sky.liftedWord(li).toLowerCase()
        Grid {
            anchors.fill: parent
            columns: 4
            spacing: Theme.s2
            readonly property real cw: (width - spacing * 3) / 4
            Kv { width: parent.cw; key: "CAPE"; value: dt.n(dt.h("cape")) + " J/kg"; valueColor: dt.h("cape") >= 1000 ? Theme.orange : Theme.textPrimary }
            Kv { width: parent.cw; key: "lifted index"; value: dt.n(dt.h("lifted_index"), 1) }
            Kv { width: parent.cw; key: "inhibition (CIN)"; value: dt.n(dt.h("convective_inhibition")) + " J/kg" }
            Kv { width: parent.cw; key: "freezing level"; value: dt.n(dt.h("freezing_level_height")) + " m" }
            Kv { width: parent.cw; key: "mixing layer"; value: dt.n(dt.h("boundary_layer_height")) + " m" }
            Kv { width: parent.cw; key: "850 hPa · 1.5 km"; value: dt.wx.t(dt.h("temperature_850hPa"), true) }
            Kv { width: parent.cw; key: "500 hPa · " + (dt.n(dt.h("geopotential_height_500hPa") / 10)) + " dam"; value: dt.wx.t(dt.h("temperature_500hPa"), true) }
            Kv { width: parent.cw; key: "lapse 850–500"; value: dt.h("temperature_850hPa") !== undefined ? (dt.h("temperature_850hPa") - dt.h("temperature_500hPa")).toFixed(0) + " K" : "—" }
            Kv { width: parent.cw; key: "solar radiation"; value: dt.n(dt.h("shortwave_radiation")) + " W/m²" }
            Kv { width: parent.cw; key: "sunshine today"; value: Sky.dur(dt.wx.d("sunshine_duration")) }
            Kv { width: parent.cw; key: "evapotranspiration"; value: dt.n(dt.wx.d("et0_fao_evapotranspiration"), 1) + " mm/day" }
            Kv { width: parent.cw; key: "vapour deficit"; value: dt.n(dt.h("vapour_pressure_deficit"), 2) + " kPa" }
        }
    }

    // ── soil
    Card {
        id: cSoil
        Layout.fillWidth: true; Layout.preferredHeight: dt.cardH
        icon: "plant"; title: "soil"
        context: (dt.h("soil_temperature_0cm") || 0) <= 0 ? "frozen at the surface" : ""
        Column {
            anchors.fill: parent
            spacing: Theme.px(6)
            Repeater {
                model: [["surface", "soil_temperature_0cm"], ["6 cm", "soil_temperature_6cm"], ["18 cm", "soil_temperature_18cm"]]
                Row {
                    required property var modelData
                    width: parent.width
                    Txt { text: modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; width: parent.width * 0.5 }
                    Txt { text: dt.wx.t(dt.h(modelData[1]), true); font.weight: Theme.wStrong; width: parent.width * 0.5; horizontalAlignment: Text.AlignRight }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Theme.hair }
            Repeater {
                model: [["moisture 0–1 cm", "soil_moisture_0_to_1cm"], ["moisture 3–9 cm", "soil_moisture_3_to_9cm"]]
                Column {
                    required property var modelData
                    width: parent.width
                    spacing: Theme.px(3)
                    Row {
                        width: parent.width
                        Txt { text: modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; width: parent.width * 0.6 }
                        Txt { text: Math.round((dt.h(modelData[1]) || 0) * 100) + " %"; font.weight: Theme.wStrong; width: parent.width * 0.4; horizontalAlignment: Text.AlignRight }
                    }
                    Meter { width: parent.width; height: Theme.px(4); frac: (dt.h(modelData[1]) || 0) / 0.5; fill: Theme.primary }
                }
            }
        }
    }
}
