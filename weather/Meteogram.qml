import QtQuick
import Shade
import "Sky.js" as Sky

// Hour by hour: 48 hours from `start` (now, or a day picked in the list) as a meteogram. The sky
// in icons along the top, nights shaded, midnights marked; one group of variables at a time
// (temperature, precipitation, wind, pressure, humidity, clouds, sun, upper air). Hover reads out
// every series at that hour.
Card {
    id: mg
    required property var wx
    property int start: 0
    readonly property int hours: 48
    property string mode: Store.value("weather/graph", "temp")
    onModeChanged: Store.setValue("weather/graph", mode)
    icon: "chart-line"
    title: "hour by hour"
    context: wx.hr && wx.hr.time[start] ? Qt.formatDate(new Date(wx.msOf(wx.hr.time[start])), "ddd d MMM") + " · " + wx.hr.time[start].slice(11, 16) + " · 48 h" : ""

    readonly property var modes: [
        { id: "temp", text: "Temperature", icon: "thermometer-simple" },
        { id: "rain", text: "Precipitation", icon: "drop" },
        { id: "wind", text: "Wind", icon: "wind" },
        { id: "pressure", text: "Pressure", icon: "gauge" },
        { id: "humid", text: "Humidity", icon: "drop-half" },
        { id: "cloud", text: "Clouds", icon: "cloud" },
        { id: "sun", text: "Sun & UV", icon: "sun" },
        { id: "air", text: "Upper air", icon: "mountains" }
    ]

    // the values shown: slices of the hourly series, in display units
    function slice(key, conv) {
        const H = wx.hr;
        if (!H || !H[key]) return [];
        const out = [];
        for (let i = start; i < Math.min(H.time.length, start + hours); i++) {
            const v = H[key][i];
            out.push(v === null || v === undefined ? NaN : conv ? conv(v) : v);
        }
        return out;
    }
    readonly property var plot: {
        if (!wx.hr) return null;
        const T = v => wx.tv(v), W = v => wx.wv(v), tu = wx.tLabel, wu = " " + wx.windUnit;
        switch (mode) {
        case "temp": return { left: { unit: tu, pad: 2 }, series: [
            { label: "temperature", vals: slice("temperature_2m", T), color: Theme.orange, kind: "area", unit: tu },
            { label: "feels like", vals: slice("apparent_temperature", T), color: Theme.tertiary, kind: "dash", unit: tu },
            { label: "dew point", vals: slice("dew_point_2m", T), color: Theme.secondary, kind: "line", unit: tu, thin: true },
            { label: "wet bulb", vals: slice("wet_bulb_temperature_2m", T), color: Theme.primary, kind: "dash", unit: tu, thin: true, hidden: true } ] };
        case "rain": return { left: { unit: " mm", min: 0, minTop: 2 }, right: { unit: " %", min: 0, max: 100 }, series: [
            { label: "rain", vals: slice("rain", null).map((v, i) => v + (slice("showers", null)[i] || 0)), color: Theme.primary, kind: "bar", unit: " mm", stack: 0 },
            { label: "snow (water)", vals: slice("snowfall", v => v * 0.7), color: Theme.textPrimary, kind: "bar", unit: " mm", stack: 1 },
            { label: "chance", vals: slice("precipitation_probability", null), color: Theme.tertiary, kind: "line", axis: "r", unit: " %" } ] };
        case "wind": return { left: { unit: wu, min: 0, minTop: W(20) }, arrows: slice("wind_direction_10m", null), series: [
            { label: "gusts", vals: slice("wind_gusts_10m", W), color: Theme.tertiary, kind: "area", unit: wu, soft: true },
            { label: "wind", vals: slice("wind_speed_10m", W), color: Theme.primary, kind: "line", unit: wu },
            { label: "at 1.5 km (850 hPa)", vals: slice("wind_speed_850hPa", W), color: Theme.secondary, kind: "dash", unit: wu, thin: true } ] };
        case "pressure": return { left: { unit: " hPa", pad: 2 }, series: [
            { label: "sea level", vals: slice("pressure_msl", null), color: Theme.secondary, kind: "area", unit: " hPa" },
            { label: "surface", vals: slice("surface_pressure", null), color: Theme.textMuted, kind: "dash", unit: " hPa", thin: true, hidden: true } ] };
        case "humid": return { left: { unit: " %", min: 0, max: 100 }, right: { unit: " km", min: 0, minTop: 10 }, series: [
            { label: "humidity", vals: slice("relative_humidity_2m", null), color: Theme.secondary, kind: "area", unit: " %" },
            { label: "visibility", vals: slice("visibility", v => v / 1000), color: Theme.textMuted, kind: "dash", axis: "r", unit: " km", digits: 1 },
            { label: "vapour pressure deficit", vals: slice("vapour_pressure_deficit", null), color: Theme.orange, kind: "line", axis: "r", unit: " kPa", thin: true, hidden: true, digits: 2 } ] };
        case "cloud": return { left: { unit: " %", min: 0, max: 100 }, bands: [
            { label: "high", vals: slice("cloud_cover_high", null) },
            { label: "middle", vals: slice("cloud_cover_mid", null) },
            { label: "low", vals: slice("cloud_cover_low", null) } ], series: [
            { label: "total", vals: slice("cloud_cover", null), color: Theme.textPrimary, kind: "line", unit: " %" },
            { label: "high", vals: slice("cloud_cover_high", null), color: Theme.textFaint, kind: "none", unit: " %" },
            { label: "middle", vals: slice("cloud_cover_mid", null), color: Theme.textMuted, kind: "none", unit: " %" },
            { label: "low", vals: slice("cloud_cover_low", null), color: Theme.textBody, kind: "none", unit: " %" } ] };
        case "sun": return { left: { unit: "", min: 0, minTop: 4 }, right: { unit: " W/m²", min: 0, minTop: 200 }, series: [
            { label: "sunshine", vals: slice("sunshine_duration", v => v / 60), color: Theme.yellow, kind: "barr", axis: "none", unit: " min", max: 60 },
            { label: "UV index", vals: slice("uv_index", null), color: Theme.orange, kind: "line", unit: "", digits: 1, uv: true },
            { label: "radiation", vals: slice("shortwave_radiation", null), color: Theme.textMuted, kind: "dash", axis: "r", unit: " W/m²", thin: true } ] };
        case "air": return { left: { unit: tu, pad: 2 }, right: { unit: " m", min: 0, minTop: 1000 }, series: [
            { label: "at 1.5 km (850 hPa)", vals: slice("temperature_850hPa", T), color: Theme.orange, kind: "line", unit: tu },
            { label: "at 5.5 km (500 hPa)", vals: slice("temperature_500hPa", T), color: Theme.primary, kind: "line", unit: tu, thin: true },
            { label: "freezing level", vals: slice("freezing_level_height", null), color: Theme.secondary, kind: "dash", axis: "r", unit: " m" },
            { label: "CAPE", vals: slice("cape", null), color: Theme.tertiary, kind: "barr", axis: "none", unit: " J/kg", max: 2000 } ] };
        }
        return null;
    }
    function range(axis) {
        const p = plot;
        if (!p || !p[axis]) return null;
        const a = p[axis];
        let lo = Infinity, hi = -Infinity;
        for (const s of p.series) {
            if (off(s) || s.kind === "barr" || s.kind === "none" || (s.axis || "l") !== (axis === "left" ? "l" : "r")) continue;
            for (const v of s.vals) if (!isNaN(v)) { lo = Math.min(lo, v); hi = Math.max(hi, v); }
            if (s.kind === "bar") lo = Math.min(lo, 0);
        }
        if (lo === Infinity) { lo = 0; hi = 1; }
        if (a.min !== undefined) lo = a.min;
        if (a.max !== undefined) hi = a.max;
        if (a.minTop !== undefined) hi = Math.max(hi, a.minTop);
        if (a.pad) { lo -= a.pad; hi += a.pad; }
        if (hi - lo < 1e-6) hi = lo + 1;
        // round outward to a tidy step
        const step = niceStep((hi - lo) / 4);
        if (a.min === undefined) lo = Math.floor(lo / step) * step;
        if (a.max === undefined) hi = Math.ceil(hi / step) * step;
        return { lo: lo, hi: hi, step: step, unit: a.unit };
    }
    function niceStep(x) {
        const e = Math.pow(10, Math.floor(Math.log10(x))), m = x / e;
        return (m <= 1 ? 1 : m <= 2 ? 2 : m <= 2.5 ? 2.5 : m <= 5 ? 5 : 10) * e;
    }
    readonly property var lax: range("left")
    readonly property var rax: range("right")
    property int hover: -1
    property var hidden: ({})           // label → true (hidden) / false (shown, for those hidden at first)
    function off(s) { return s.hidden ? hidden[s.label] !== false : hidden[s.label] === true }

    head: Seg {
        model: mg.modes.map(m => ({ text: m.text, icon: m.icon }))
        iconsOnly: mg.width < Theme.px(1100)
        currentIndex: Math.max(0, mg.modes.findIndex(m => m.id === mg.mode))
        onActivated: i => mg.mode = mg.modes[i].id
        height: Theme.controlSm
    }

    Column {
        anchors.fill: parent
        spacing: Theme.px(4)

        // the sky along the top: an icon every two hours, the hour every three
        Item {
            id: sky
            width: parent.width
            height: Theme.px(40)
            readonly property real col: (width - graph.padL - graph.padR) / mg.hours
            Repeater {
                model: mg.wx.hr ? mg.hours : 0
                Item {
                    required property int index
                    readonly property int i: mg.start + index
                    x: graph.padL + index * sky.col
                    width: sky.col
                    height: sky.height
                    visible: index % 2 === 0
                    Txt {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: mg.wx.hr.time[parent.i] ? mg.wx.hr.time[parent.i].slice(11, 13) : ""
                        visible: index % 4 === 0 || sky.col > Theme.px(26)
                        color: mg.wx.hr.time[parent.i] && mg.wx.hr.time[parent.i].endsWith("00:00") ? Theme.textPrimary : Theme.textFaint
                        font.pixelSize: Theme.fsMicro
                    }
                    Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        name: Sky.icon(mg.wx.h("weather_code", parent.i), mg.wx.h("is_day", parent.i) === 1)
                        size: Math.min(Theme.px(18), sky.col * 1.7)
                        weight: "duotone"
                        color: Sky.tone(mg.wx.h("weather_code", parent.i), mg.wx.h("is_day", parent.i) === 1, Theme)
                    }
                }
            }
        }

        Item {
            id: graph
            width: parent.width
            height: parent.height - sky.height - legend.height - parent.spacing * 2
            readonly property real padL: Theme.px(44)
            readonly property real padR: mg.rax ? Theme.px(52) : Theme.px(8)
            readonly property real padT: Theme.px(6)
            readonly property real padB: Theme.px(18)
            readonly property real pw: width - padL - padR
            readonly property real ph: height - padT - padB
            readonly property real col: pw / mg.hours
            function xAt(i) { return padL + (i + 0.5) * col }
            function yAt(v, r) { return padT + ph * (1 - (v - r.lo) / (r.hi - r.lo)) }

            Canvas {
                id: canvas
                anchors.fill: parent
                renderStrategy: Canvas.Cooperative
                property var deps: [mg.plot, mg.hidden, mg.start, mg.lax, mg.rax, Theme.primary, width, height]
                onDepsChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    const p = mg.plot, H = mg.wx.hr;
                    if (!p || !H || !(graph.ph >= 8) || !(graph.pw >= 8)) return;
                    const g = graph, L = mg.lax, R = mg.rax, n = Math.min(mg.hours, H.time.length - mg.start);
                    const font = Theme.fsMicro + "px '" + Theme.font + "'";
                    c.font = "600 " + font;

                    // nights
                    c.fillStyle = Qt.rgba(0, 0, 0, 0.16);
                    for (let i = 0; i < n; i++)
                        if (H.is_day[mg.start + i] === 0) c.fillRect(g.padL + i * g.col, g.padT, g.col + 0.5, g.ph);
                    // grid and axis labels
                    c.lineWidth = 1;
                    c.strokeStyle = Theme.hair;
                    c.fillStyle = Theme.textFaint;
                    if (L) for (let v = L.lo; v <= L.hi + 1e-9; v += L.step) {
                        const y = Math.round(g.yAt(v, L)) + 0.5;
                        c.beginPath(); c.moveTo(g.padL, y); c.lineTo(g.padL + g.pw, y); c.stroke();
                        c.textAlign = "right"; c.textBaseline = "middle";
                        c.fillText(fmt(v, L.step) + (v === L.hi ? L.unit.trim() === "%" ? "%" : "" : ""), g.padL - 6, y);
                    }
                    if (R) for (let v = R.lo; v <= R.hi + 1e-9; v += R.step) {
                        c.textAlign = "left"; c.textBaseline = "middle";
                        c.fillText(fmt(v, R.step), g.padL + g.pw + 6, g.yAt(v, R));
                    }
                    // midnights, with the day
                    c.strokeStyle = Theme.divider;
                    c.textAlign = "left"; c.textBaseline = "bottom";
                    for (let i = 0; i < n; i++) {
                        const t = H.time[mg.start + i];
                        if (!t.endsWith("T00:00")) continue;
                        const x = Math.round(g.padL + i * g.col) + 0.5;
                        c.beginPath(); c.moveTo(x, g.padT); c.lineTo(x, g.padT + g.ph); c.stroke();
                        c.fillStyle = Theme.textMuted;
                        c.fillText(Qt.formatDate(new Date(mg.wx.msOf(t)), "ddd d"), x + 4, g.height - 2);
                    }
                    // cloud layers as three bands of shade
                    if (p.bands) {
                        const bh = g.ph / 3;
                        for (let b = 0; b < 3; b++)
                            for (let i = 0; i < n; i++) {
                                const v = p.bands[b].vals[i] / 100;
                                if (!(v > 0)) continue;
                                c.fillStyle = Qt.rgba(Theme.textBody.r, Theme.textBody.g, Theme.textBody.b, 0.08 + 0.5 * v);
                                c.fillRect(g.padL + i * g.col, g.padT + b * bh + 2, g.col + 0.5, bh - 4);
                            }
                        c.fillStyle = Theme.textFaint;
                        c.textAlign = "left"; c.textBaseline = "top";
                        for (let b = 0; b < 3; b++) c.fillText(p.bands[b].label, g.padL + 4, g.padT + b * bh + 4);
                    }
                    // series
                    let stackBase = [];
                    for (const s of p.series) {
                        if (mg.off(s) || s.kind === "none") continue;
                        const r = s.axis === "r" ? R : L;
                        if (s.kind === "bar") {
                            c.fillStyle = s.color;
                            for (let i = 0; i < n; i++) {
                                const v = s.vals[i];
                                if (!(v > 0)) continue;
                                const base = s.stack ? (stackBase[i] || 0) : 0;
                                const y0 = g.yAt(base, r), y1 = g.yAt(base + v, r);
                                c.fillRect(g.padL + i * g.col + g.col * 0.18, y1, g.col * 0.64, Math.max(1, y0 - y1));
                                stackBase[i] = base + v;
                            }
                            continue;
                        }
                        if (s.kind === "barr") {      // relative bars along the bottom (sunshine, CAPE)
                            for (let i = 0; i < n; i++) {
                                const v = s.vals[i];
                                if (!(v > 0)) continue;
                                const hh = Math.min(1, v / s.max) * g.ph * 0.35;
                                c.fillStyle = Qt.rgba(s.color.r, s.color.g, s.color.b, 0.55);
                                c.fillRect(g.padL + i * g.col + g.col * 0.1, g.padT + g.ph - hh, g.col * 0.8, hh);
                            }
                            continue;
                        }
                        // lines and areas
                        const pts = [];
                        for (let i = 0; i < n; i++) if (!isNaN(s.vals[i])) pts.push([g.xAt(i), g.yAt(s.vals[i], r)]);
                        if (pts.length < 2) continue;
                        const path = () => {
                            c.beginPath();
                            c.moveTo(pts[0][0], pts[0][1]);
                            for (let k = 1; k < pts.length - 1; k++) {
                                const mx = (pts[k][0] + pts[k + 1][0]) / 2, my = (pts[k][1] + pts[k + 1][1]) / 2;
                                c.quadraticCurveTo(pts[k][0], pts[k][1], mx, my);
                            }
                            c.lineTo(pts[pts.length - 1][0], pts[pts.length - 1][1]);
                        };
                        if (s.kind === "area") {
                            path();
                            c.lineTo(pts[pts.length - 1][0], g.padT + g.ph);
                            c.lineTo(pts[0][0], g.padT + g.ph);
                            c.closePath();
                            const grad = c.createLinearGradient(0, g.padT, 0, g.padT + g.ph);
                            grad.addColorStop(0, Qt.rgba(s.color.r, s.color.g, s.color.b, s.soft ? 0.16 : 0.28));
                            grad.addColorStop(1, Qt.rgba(s.color.r, s.color.g, s.color.b, 0.02));
                            c.fillStyle = grad;
                            c.fill();
                        }
                        path();
                        c.setLineDash(s.kind === "dash" ? [4, 4] : []);
                        c.lineWidth = s.thin ? 1.5 : 2.25;
                        c.lineJoin = "round";
                        c.strokeStyle = s.soft ? Qt.rgba(s.color.r, s.color.g, s.color.b, 0.7) : s.color;
                        c.stroke();
                        c.setLineDash([]);
                    }
                    // wind direction: an arrow every three hours, pointing where the wind goes
                    if (p.arrows) {
                        c.strokeStyle = Theme.textMuted;
                        c.lineWidth = 1.5;
                        for (let i = 1; i < n; i += 3) {
                            const d = p.arrows[i];
                            if (isNaN(d)) continue;
                            const a = (d + 180) * Math.PI / 180, x = g.xAt(i), y = g.padT + 10, l = 7;
                            const dx = Math.sin(a) * l, dy = -Math.cos(a) * l;
                            c.beginPath();
                            c.moveTo(x - dx, y - dy); c.lineTo(x + dx, y + dy);
                            c.moveTo(x + dx, y + dy); c.lineTo(x + dx - (dx * 0.5 - dy * 0.4), y + dy - (dy * 0.5 + dx * 0.4));
                            c.moveTo(x + dx, y + dy); c.lineTo(x + dx - (dx * 0.5 + dy * 0.4), y + dy - (dy * 0.5 - dx * 0.4));
                            c.stroke();
                        }
                    }
                    // now
                    const ni = mg.wx.nowIndex - mg.start;
                    if (ni >= 0 && ni < n) {
                        const mins = +mg.wx.localNow.slice(14, 16) / 60;
                        const x = Math.round(g.padL + (ni + mins) * g.col) + 0.5;
                        c.strokeStyle = Theme.primary;
                        c.lineWidth = 1.5;
                        c.beginPath(); c.moveTo(x, g.padT); c.lineTo(x, g.padT + g.ph); c.stroke();
                    }
                }
                function fmt(v, step) { return step < 1 ? v.toFixed(step < 0.1 ? 2 : 1) : Math.round(v) }
            }

            // hover: a line, a dot per series and the values beside it
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: mouse => {
                    const i = Math.floor((mouse.x - graph.padL) / graph.col);
                    mg.hover = i >= 0 && i < mg.hours ? i : -1;
                }
                onExited: mg.hover = -1
            }
            Rectangle {
                visible: mg.hover >= 0
                x: Math.round(graph.xAt(mg.hover))
                y: graph.padT
                width: 1
                height: graph.ph
                color: Theme.textMuted
            }
            Repeater {
                model: mg.plot && mg.hover >= 0 ? mg.plot.series.filter(s => (s.kind === "line" || s.kind === "area" || s.kind === "dash") && !mg.off(s)) : []
                Rectangle {
                    required property var modelData
                    readonly property real v: modelData.vals[mg.hover]
                    visible: !isNaN(v)
                    width: Theme.px(8); height: width; radius: width / 2
                    color: modelData.color
                    border.width: Theme.px(2); border.color: Theme.base
                    x: graph.xAt(mg.hover) - width / 2
                    y: graph.yAt(v, modelData.axis === "r" ? mg.rax : mg.lax) - height / 2
                }
            }
            Rectangle {
                id: readout
                visible: mg.hover >= 0 && !!mg.plot
                readonly property int i: mg.start + mg.hover
                x: { const px = graph.xAt(mg.hover); return px + width + Theme.px(16) > graph.width ? px - width - Theme.px(12) : px + Theme.px(12) }
                y: graph.padT + Theme.px(4)
                width: rcol.implicitWidth + Theme.px(20)
                height: rcol.implicitHeight + Theme.px(14)
                radius: Theme.rControl
                color: Theme.panelSolid
                border.width: 1
                border.color: Theme.line
                Column {
                    id: rcol
                    x: Theme.px(10)
                    y: Theme.px(7)
                    spacing: Theme.px(3)
                    Row {
                        spacing: Theme.s2
                        Icon { name: Sky.icon(mg.wx.h("weather_code", readout.i), mg.wx.h("is_day", readout.i) === 1); size: Theme.px(14); color: Theme.textPrimary; anchors.verticalCenter: parent.verticalCenter }
                        Txt {
                            text: mg.wx.hr && mg.wx.hr.time[readout.i] ? Qt.formatDate(new Date(mg.wx.msOf(mg.wx.hr.time[readout.i])), "ddd") + " " + mg.wx.hr.time[readout.i].slice(11, 16) + " · " + Sky.word(mg.wx.h("weather_code", readout.i)) : ""
                            font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall
                        }
                    }
                    Repeater {
                        model: mg.plot ? mg.plot.series : []
                        Row {
                            required property var modelData
                            readonly property real v: mg.hover >= 0 && modelData.vals[mg.hover] !== undefined ? modelData.vals[mg.hover] : NaN
                            visible: !isNaN(v)
                            spacing: Theme.s2
                            Rectangle { width: Theme.px(8); height: Theme.px(8); radius: Theme.px(2); color: modelData.color; anchors.verticalCenter: parent.verticalCenter }
                            Txt { text: modelData.label; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; width: Theme.px(130) }
                            Txt {
                                text: (modelData.digits ? v.toFixed(modelData.digits) : Math.round(v)) + modelData.unit
                                      + (modelData.uv ? " · " + Sky.uvWord(v).toLowerCase() : "")
                                font.weight: Theme.wStrong; font.pixelSize: Theme.fsCaption
                            }
                        }
                    }
                    Row {
                        visible: mg.mode === "wind"
                        spacing: Theme.s2
                        Rectangle { width: Theme.px(8); height: Theme.px(8); radius: Theme.px(2); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                        Txt { text: "from"; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; width: Theme.px(130) }
                        Txt { text: Sky.compass(mg.wx.h("wind_direction_10m", readout.i)) + " · " + Sky.beaufort(mg.wx.h("wind_speed_10m", readout.i) || 0).name.toLowerCase(); font.weight: Theme.wStrong; font.pixelSize: Theme.fsCaption }
                    }
                }
            }
        }

        // the legend: click a series to show or hide it
        Flow {
            id: legend
            width: parent.width
            spacing: Theme.px(14)
            leftPadding: graph.padL
            Repeater {
                model: mg.plot ? mg.plot.series.filter(s => s.kind !== "none") : []
                Item {
                    id: entry
                    required property var modelData
                    readonly property bool off: mg.off(modelData)
                    width: er.implicitWidth
                    height: er.implicitHeight
                    opacity: off ? 0.4 : 1
                    Row {
                        id: er
                        spacing: Theme.px(6)
                        Rectangle {
                            width: Theme.px(14); height: entry.modelData.kind === "bar" || entry.modelData.kind === "barr" ? Theme.px(8) : Theme.px(3)
                            radius: Theme.px(1)
                            color: entry.modelData.color
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Txt { text: entry.modelData.label; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const h = Object.assign({}, mg.hidden);
                            h[entry.modelData.label] = !entry.off;
                            mg.hidden = h;
                        }
                    }
                }
            }
        }
    }
}
