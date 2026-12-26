import QtQuick
import Shade
import "Sky.js" as Sky

// The weather map, as on zoom.earth: one layer at a time over a light map, with a timeline.
//   radar      RainViewer: the last two hours, every ten minutes
//   clouds     EUMETSAT Meteosat infrared: the last three hours, every fifteen minutes, day and night
//              (through the app's shade-proxy: scheme, tileproxy.cpp: EUMETSAT sends no CORS header)
//   the model  Open-Meteo, the next 48 hours: temperature, feels like, wind and gusts (with the
//              wind's flow drawn), rain, snow, clouds, humidity, dew point, pressure (with isobars),
//              thunderstorm energy, visibility
// compact: the card on the forecast page: the radar only, no picker.
Rectangle {
    id: wm
    required property var wx
    property bool compact: false
    signal expand()
    radius: Theme.rounding
    color: Theme.inner
    clip: true

    readonly property var layerList: [
        { id: "radar", name: "Radar", icon: "cloud-rain", kind: "radar", sub: "rain and snow seen by radar, the last two hours" },
        { id: "clouds", name: "Satellite", icon: "globe-hemisphere-west", kind: "sat", sub: "Meteosat infrared, the last three hours: Europe, Africa, the Atlantic" },
        { id: "temp", name: "Temperature", icon: "thermometer-simple", kind: "model", unit: "temp" },
        { id: "feels", name: "Feels like", icon: "person-simple", kind: "model", unit: "temp" },
        { id: "wind", name: "Wind", icon: "wind", kind: "model", unit: "wind" },
        { id: "gust", name: "Gusts", icon: "tornado", kind: "model", unit: "wind" },
        { id: "rain", name: "Precipitation", icon: "drop", kind: "model", unit: "mm" },
        { id: "snow", name: "Snowfall", icon: "snowflake", kind: "model", unit: "cm" },
        { id: "cloud", name: "Cloud cover", icon: "cloud", kind: "model", unit: "%" },
        { id: "humidity", name: "Humidity", icon: "drop-half", kind: "model", unit: "%" },
        { id: "dew", name: "Dew point", icon: "drop-simple", kind: "model", unit: "temp" },
        { id: "pressure", name: "Pressure", icon: "gauge", kind: "model", unit: "hPa" },
        { id: "cape", name: "Thunderstorms", icon: "cloud-lightning", kind: "model", unit: "J/kg" },
        { id: "visibility", name: "Visibility", icon: "eye", kind: "model", unit: "km" }
    ]
    property string layerId: compact ? "radar" : Store.value("weather/mapLayer", "radar")
    readonly property var cur: { const id = layerId; return layerList.find(l => l.id === id) || layerList[0] }   // read first: a read inside find() isn't tracked
    function setLayer(id) { layerId = id; if (!compact) Store.setValue("weather/mapLayer", id) }
    property bool flowOn: Store.flag("weather/flow", true)

    // ── the timeline: times (ms) of the frames or hours, the one shown, playing
    property var times: []
    property var model: ({ field: "", times: [], ramp: [] })   // the model's hours, for the field fetched last
    function nowIndex() { return Math.max(0, times.findIndex(t => t > Date.now() - 3600000)) }
    property int index: 0
    property bool playing: false
    property var ramp: []
    property bool loading: false
    property string error: ""
    Timer {
        interval: wm.index === wm.times.length - 1 ? 1400 : wm.cur.kind === "model" ? 650 : 420
        repeat: true
        running: wm.playing && wm.visible && wm.times.length > 1
        onTriggered: wm.index = (wm.index + 1) % wm.times.length
    }
    onIndexChanged: show()
    function show() {
        if (cur.kind === "model") map.call("wxHour", index);
        else map.call("showFrame", cur.kind, index, cur.kind === "radar" ? 0.8 : 0.85);
    }

    // ── radar frames (RainViewer) and satellite times (Meteosat, every 15 min, ~30 min behind)
    property var radarFrames: []
    function loadRadar() {
        const x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            let d = null;
            try { d = JSON.parse(x.responseText); } catch (e) {}
            if (!d || !d.radar) { wm.error = "radar unavailable"; return; }
            wm.radarFrames = d.radar.past.map(f => ({ key: "" + f.time, time: f.time * 1000, url: d.host + f.path + "/256/{z}/{x}/{y}/2/1_1.png" }));
            if (wm.cur.kind === "radar") wm.apply();
        };
        x.open("GET", "https://api.rainviewer.com/public/weather-maps.json");
        x.send();
    }
    Timer { interval: 5 * 60000; repeat: true; running: wm.visible; onTriggered: { wm.loadRadar(); if (wm.cur.kind === "sat") wm.apply() } }
    function satFrames() {
        const step = 15 * 60000, last = Math.floor((Date.now() - 30 * 60000) / step) * step, out = [];
        for (let t = last - 12 * step; t <= last; t += step) {
            const iso = new Date(t).toISOString().slice(0, 19) + "Z";
            out.push({ key: "" + t, time: t, url: "shade-proxy:https://view.eumetsat.int/geoserver/wms?service=WMS&version=1.3.0&request=GetMap&layers=msg_fes:ir108&styles=&format=image/png&transparent=true&crs=EPSG:3857&bbox={bbox-epsg-3857}&width=512&height=512&time=" + iso });
        }
        return out;
    }

    // the layer on the map: a series of frames, or the model's field
    function apply() {
        if (!cur) return;            // still being built
        playing = false;
        error = "";
        const k = cur.kind;
        map.call("setSeries", "radar", k === "radar" && radarFrames.length ? { frames: radarFrames, index: radarFrames.length - 1, opacity: 0.8, maxzoom: 7, attribution: "Radar © RainViewer" } : null);
        const sat = k === "sat" ? satFrames() : [];
        map.call("setSeries", "sat", k === "sat" ? { frames: sat, index: sat.length - 1, opacity: 0.85, maxzoom: 9, tileSize: 512, attribution: "Meteosat © EUMETSAT" } : null);
        map.call("wxField", k === "model" ? cur.id : null);
        if (k === "radar") { times = radarFrames.map(f => f.time); index = times.length - 1; ramp = radarRamp; }
        else if (k === "sat") { times = sat.map(f => f.time); index = times.length - 1; ramp = []; }
        else if (model.field === cur.id) { times = model.times; ramp = model.ramp; index = nowIndex(); }
        else { times = []; index = 0; ramp = []; }
    }
    onCurChanged: apply()
    readonly property var radarRamp: [[0, "#9ad8ff"], [1, "#2f8fe0"], [2, "#1fbf5a"], [3, "#f4e04d"], [4, "#f49b2c"], [5, "#e5362b"], [6, "#b92390"]]

    // the value under the pointer
    property var hover: null
    function fmt(v) {
        if (v === null || v === undefined || isNaN(v)) return "";
        switch (cur.unit) {
        case "temp": return wx.t(v, true);
        case "wind": return wx.wind(v);
        case "mm": return (v < 10 ? v.toFixed(1) : Math.round(v)) + " mm/h";
        case "cm": return v.toFixed(1) + " cm/h";
        case "%": return Math.round(v) + " %";
        case "hPa": return Math.round(v) + " hPa";
        case "J/kg": return Math.round(v) + " J/kg" + (v > 1000 ? " · strong storms possible" : v > 300 ? " · storms possible" : "");
        case "km": return (v >= 10000 ? ">10" : (v / 1000).toFixed(v < 1000 ? 1 : 0)) + " km";
        }
        return "" + v;
    }

    WebMap {
        id: map
        anchors.fill: parent
        anchors.margins: Theme.px(1)
        mapStyle: "positron"
        rotate: false
        startLat: wm.wx.place ? wm.wx.place.lat : 45
        startLon: wm.wx.place ? wm.wx.place.lon : 10
        startZoom: wm.compact ? 5.4 : 5.8
        extraScripts: ["qrc:/ShadeWeather/web/wxlayers.js"]
        onReadyChanged: if (ready) home()
        function home() {
            const p = wm.wx.place;
            if (!p) return;
            call("flyTo", p.lat, p.lon, wm.compact ? 5.4 : 5.8);
            call("setMarkers", "place", [{ id: "p", lat: p.lat, lon: p.lon, kind: "place" }]);
        }
        Connections { target: wm.wx; function onPlaceChanged() { map.home() } }
        onEvent: e => {
            if (e.type === "wxTimes") {
                wm.model = { field: e.field, times: e.times, ramp: e.ramp || [] };
                if (wm.cur.id !== e.field) return;
                wm.times = e.times;
                wm.ramp = wm.model.ramp;
                wm.index = wm.nowIndex();
                wm.show();
            }
            else if (e.type === "wxLoading") { wm.loading = e.on; if (e.error) wm.error = e.error; }
            else if (e.type === "wxValue") wm.hover = e.v === null ? null : e;
        }
    }
    Component.onCompleted: { map.call("wxFlow", flowOn); apply(); loadRadar() }

    // ── the value under the pointer
    Rectangle {
        visible: !!wm.hover && wm.cur.kind === "model"
        x: wm.hover ? Math.min(wm.width - width - Theme.s2, wm.hover.x + Theme.px(16)) : 0
        y: wm.hover ? Math.max(Theme.s2, wm.hover.y - height - Theme.px(8)) : 0
        width: hv.implicitWidth + Theme.px(14)
        height: hv.implicitHeight + Theme.px(8)
        radius: Theme.rControl
        color: Qt.rgba(1, 1, 1, 0.92)
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, 0.15)
        Row {
            id: hv
            anchors.centerIn: parent
            spacing: Theme.px(5)
            Icon { visible: wm.hover && wm.hover.dir !== null && wm.hover.dir !== undefined; name: "navigation-arrow"; size: Theme.px(12); color: "#333"; rotation: wm.hover && wm.hover.dir !== null ? wm.hover.dir - 135 + 180 : 0; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: wm.hover ? wm.fmt(wm.hover.v) + (wm.hover.dir !== null && wm.hover.dir !== undefined ? " from " + Sky.compass(wm.hover.dir) : "") : ""; color: "#222"; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // ── the layers (full view): a column of chips on the left
    Column {
        visible: !wm.compact
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: Theme.s2
        spacing: Theme.px(3)
        Repeater {
            model: wm.layerList
            Rectangle {
                required property var modelData
                required property int index
                readonly property bool on: wm.layerId === modelData.id
                width: Theme.px(164)
                height: Theme.px(30)
                radius: Theme.rControl
                color: on ? Theme.primary : la.containsMouse ? Qt.lighter(Theme.panelSolid, 1.35) : Qt.rgba(Theme.panelSolid.r, Theme.panelSolid.g, Theme.panelSolid.b, 0.92)
                Icon { id: li; x: Theme.px(9); anchors.verticalCenter: parent.verticalCenter; name: modelData.icon; size: Theme.px(14); color: parent.on ? Theme.primaryInk : Theme.primary }
                Txt { anchors.left: li.right; anchors.leftMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: modelData.name; color: parent.on ? Theme.primaryInk : Theme.textPrimary; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall }
                MouseArea { id: la; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wm.setLayer(modelData.id) }
                Tip { target: la; text: modelData.sub || "the forecast model (Open-Meteo), the next 48 hours" }
                // a gap between what was seen and what's forecast
                Rectangle { visible: index === 1; anchors.top: parent.bottom; anchors.topMargin: Theme.px(1); width: parent.width; height: Theme.px(1); color: "transparent" }
            }
        }
    }

    // ── buttons on the right
    Column {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.s2
        spacing: Theme.px(4)
        IconButton { compact: true; icon: wm.compact ? "corners-out" : "corners-in"; tip: wm.compact ? "the weather map" : "back to the forecast"; onClicked: wm.expand(); color: hovered ? Theme.hoverBg : Theme.soft(Theme.panelSolid, 0.9) }
        IconButton { compact: true; icon: "plus"; tip: "zoom in"; onClicked: map.call("zoomBy", 1); color: hovered ? Theme.hoverBg : Theme.soft(Theme.panelSolid, 0.9) }
        IconButton { compact: true; icon: "minus"; tip: "zoom out"; onClicked: map.call("zoomBy", -1); color: hovered ? Theme.hoverBg : Theme.soft(Theme.panelSolid, 0.9) }
        IconButton { compact: true; icon: "crosshair-simple"; tip: "back to the place"; onClicked: map.home(); color: hovered ? Theme.hoverBg : Theme.soft(Theme.panelSolid, 0.9) }
        IconButton {
            visible: !wm.compact && (wm.layerId === "wind" || wm.layerId === "gust")
            compact: true; icon: "wind"; tip: wm.flowOn ? "hide the wind's flow" : "show the wind's flow"
            fg: wm.flowOn ? Theme.primary : Theme.textPrimary
            color: hovered ? Theme.hoverBg : Theme.soft(Theme.panelSolid, 0.9)
            onClicked: { wm.flowOn = !wm.flowOn; Store.setValue("weather/flow", wm.flowOn); map.call("wxFlow", wm.flowOn) }
        }
    }

    // ── the timeline and the legend
    Rectangle {
        id: bar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.s2
        anchors.bottomMargin: wm.compact ? Theme.s2 : Theme.px(22)
        height: Theme.px(44) + (legend.visible ? legend.height + Theme.px(6) : 0)
        radius: Theme.rControl
        color: Theme.soft(Theme.panelSolid, 0.94)
        IconButton {
            id: play
            compact: true
            x: Theme.px(6)
            y: Theme.px(6)
            icon: wm.playing ? "pause" : "play"
            tip: wm.playing ? "pause (space)" : wm.cur.kind === "model" ? "play the next two days" : "play the last hours"
            onClicked: { if (!wm.playing && wm.index === wm.times.length - 1) wm.index = 0; wm.playing = !wm.playing }
        }
        Column {
            id: now
            anchors.left: play.right
            anchors.leftMargin: Theme.s2
            y: Theme.px(6)
            width: Theme.px(wm.compact ? 92 : 112)
            Txt {
                text: wm.error.length ? wm.error : wm.times[wm.index] ? (wm.cur.kind === "model" ? Qt.formatDateTime(new Date(wm.times[wm.index]), "ddd HH:mm") : Qt.formatTime(new Date(wm.times[wm.index]), "HH:mm")) : wm.loading ? "loading…" : "…"
                color: wm.error.length ? Theme.orange : Theme.textPrimary; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall
            }
            Txt {
                text: {
                    const t = wm.times[wm.index];
                    if (!t) return wm.cur.name;
                    const m = Math.round((t - Date.now()) / 60000);
                    if (m > -60 && m <= 0 && wm.cur.kind === "model") return "now";
                    return m < 0 ? (m > -60 ? -m + " min ago" : Math.floor(-m / 60) + " h " + (-m % 60) + " min ago") : "in " + (m < 60 ? m + " min" : Math.round(m / 60) + " h");
                }
                color: Theme.textFaint; font.pixelSize: Theme.fsMicro
            }
        }
        // the frames: a tick each, the hours (or days) labelled; click or drag to pick
        Item {
            id: line
            anchors.left: now.right
            anchors.leftMargin: Theme.s2
            anchors.right: parent.right
            anchors.rightMargin: Theme.s3 + Theme.px(6)
            y: 0
            height: Theme.px(44)
            readonly property int n: wm.times.length
            function xOf(i) { return n > 1 ? i / (n - 1) * width : 0 }
            Rectangle { y: parent.height / 2 - 1; width: parent.width; height: Theme.px(2); radius: 1; color: Theme.line }
            Rectangle { y: parent.height / 2 - 1; width: line.xOf(wm.index); height: Theme.px(2); radius: 1; color: Theme.primary }
            Repeater {
                model: line.n
                Item {
                    required property int index
                    readonly property date t: new Date(wm.times[index] || 0)
                    readonly property bool hourly: wm.cur.kind === "model"
                    readonly property bool major: hourly ? t.getHours() === 0 : t.getMinutes() === 0
                    readonly property bool label: hourly ? t.getHours() === 0 || (t.getHours() % 6 === 0 && line.width > Theme.px(500)) : t.getMinutes() === 0
                    x: line.xOf(index)
                    y: parent.height / 2
                    Rectangle { visible: !parent.hourly || parent.t.getHours() % 3 === 0; anchors.centerIn: parent; width: Theme.px(parent.major ? 2 : 1); height: parent.major ? Theme.px(12) : Theme.px(6); color: index <= wm.index ? Theme.primary : Theme.tick }
                    Txt {
                        visible: parent.label
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Theme.px(7)
                        text: parent.hourly && parent.t.getHours() === 0 ? Qt.formatDate(parent.t, "ddd") : Qt.formatTime(parent.t, "HH:mm")
                        color: parent.major ? Theme.textMuted : Theme.textFaint; font.pixelSize: Theme.fsMicro; font.weight: parent.major ? Theme.wStrong : Theme.wBody
                    }
                }
            }
            // now, on the model's timeline
            Rectangle {
                visible: wm.cur.kind === "model" && line.n > 1
                readonly property real f: line.n > 1 ? (Date.now() - wm.times[0]) / (wm.times[line.n - 1] - wm.times[0]) : 0
                x: Math.max(0, f) * line.width
                y: Theme.px(6)
                width: Theme.px(1); height: Theme.px(10)
                color: Theme.tertiary
            }
            Rectangle {
                x: line.xOf(wm.index) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(12); height: width; radius: width / 2
                color: Theme.textPrimary; border.width: Theme.px(2); border.color: Theme.base
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function pick(x) { wm.playing = false; wm.index = Math.max(0, Math.min(line.n - 1, Math.round(x / Math.max(1, line.width) * (line.n - 1)))) }
                onPressed: mouse => pick(mouse.x)
                onPositionChanged: mouse => { if (pressed) pick(mouse.x) }
            }
        }
        // the colours and what they mean
        Item {
            id: legend
            visible: !wm.compact && wm.ramp.length > 1
            x: Theme.s3
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(6)
            width: parent.width - Theme.s3 * 2
            height: Theme.px(24)
            readonly property real lo: wm.ramp.length ? wm.ramp[0][0] : 0
            readonly property real hi: wm.ramp.length ? wm.ramp[wm.ramp.length - 1][0] : 1
            Canvas {
                id: grad
                width: parent.width
                height: Theme.px(8)
                readonly property var ramp: wm.ramp
                onRampChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    if (ramp.length < 2) return;
                    const g = c.createLinearGradient(0, 0, width, 0);
                    for (const r of ramp) g.addColorStop((r[0] - legend.lo) / Math.max(1e-6, legend.hi - legend.lo), r[1]);
                    c.fillStyle = g;
                    c.fillRect(0, 0, width, height);
                    c.strokeStyle = "" + Theme.line;
                    c.strokeRect(0.5, 0.5, width - 1, height - 1);
                }
            }
            Repeater {
                model: wm.cur.kind === "radar" ? ["light", "moderate", "heavy", "extreme"] : wm.ramp.filter((r, i) => i % (wm.ramp.length > 8 ? 2 : 1) === 0 && !(r[0] === 0 && wm.cur.unit !== "temp" && wm.cur.unit !== "wind" && wm.cur.unit !== "%"))
                Txt {
                    required property var modelData
                    required property int index
                    readonly property real f: typeof modelData === "string" ? index / 3 : (modelData[0] - legend.lo) / Math.max(1e-6, legend.hi - legend.lo)
                    x: Math.max(0, Math.min(legend.width - width, f * legend.width - width / 2))
                    y: Theme.px(11)
                    text: typeof modelData === "string" ? modelData : wm.fmt(modelData[0]).replace(/ · .*/, "")
                    color: Theme.textMuted; font.pixelSize: Theme.fsMicro
                }
            }
        }
    }
    Keys.onSpacePressed: wm.playing = !wm.playing
}
