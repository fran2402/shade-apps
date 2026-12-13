import QtQuick
import Shade
import "Sky.js" as Sky

// Now: the sky in one icon and the temperature large, how it feels, the day's range, what the next
// hours bring (15-minute precipitation as bars, then when the next rain comes), how it compares with
// yesterday, and the day in a sentence.
Rectangle {
    id: now
    required property var wx
    readonly property var cur: wx.cur
    readonly property bool day: cur ? cur.is_day === 1 : true
    radius: Theme.rounding
    color: Theme.inner

    Column {
        anchors.fill: parent
        anchors.margins: Theme.px(18)
        spacing: Theme.s3

        Row {
            spacing: Theme.px(18)
            Icon {
                name: Sky.icon(now.cur ? now.cur.weather_code : 3, now.day)
                weight: "duotone"
                size: Theme.px(84)
                color: Sky.tone(now.cur ? now.cur.weather_code : 3, now.day, Theme)
                anchors.verticalCenter: parent.verticalCenter
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                Row {
                    spacing: Theme.px(2)
                    Txt { id: big; text: now.cur ? now.wx.t(now.cur.temperature_2m) : "—"; font.pixelSize: Theme.fs(64); font.weight: Theme.wHeavy; color: Theme.textPrimary }
                    Txt { text: now.wx.tempUnit; font.pixelSize: Theme.fs(20); font.weight: Theme.wStrong; color: Theme.textMuted; anchors.top: big.top; anchors.topMargin: Theme.px(10) }
                }
                Txt { text: now.cur ? Sky.word(now.cur.weather_code) : ""; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong; color: Theme.textPrimary }
                Txt {
                    text: now.cur ? "feels " + now.wx.t(now.cur.apparent_temperature) + "  ·  ↑ " + now.wx.t(now.wx.d("temperature_2m_max")) + "  ↓ " + now.wx.t(now.wx.d("temperature_2m_min")) : ""
                    color: Theme.textMuted
                    font.pixelSize: Theme.fsBody
                }
                Txt {
                    visible: text.length > 0
                    text: now.wx.yesterdayText
                    color: now.wx.vsYesterday >= 1 ? Theme.orange : now.wx.vsYesterday <= -1 ? Theme.secondary : Theme.textFaint
                    font.pixelSize: Theme.fsSmall
                    font.weight: Theme.wStrong
                }
            }
        }

        // the next six hours, a bar a quarter hour
        Column {
            width: parent.width
            spacing: Theme.px(6)
            visible: !!now.wx.mq
            Row {
                width: parent.width
                spacing: Theme.s2
                Icon { id: umb; name: "umbrella"; size: Theme.px(14); color: Theme.primary; y: Theme.px(3) }
                // dry for six hours: when it comes after that
                Txt {
                    width: parent.width - umb.width - parent.spacing
                    wrapMode: Text.Wrap
                    textFormat: Text.StyledText
                    text: now.wx.nowcast + (now.wx.nowcast.startsWith("No ") && now.wx.nextRain.length ? "<font color=\"" + Theme.textMuted + "\">  ·  " + now.wx.nextRain + "</font>" : "")
                    color: Theme.textPrimary; font.weight: Theme.wStrong; font.pixelSize: Theme.fsBody
                }
            }
            Item {
                id: bars
                width: parent.width
                height: Theme.px(46)
                readonly property int start: {
                    const M = now.wx.mq, t = now.wx.localNow;
                    if (!M) return -1;
                    return M.time.indexOf(t.slice(0, 14) + ["00", "15", "30", "45"][Math.floor(+t.slice(14, 16) / 15)]);
                }
                readonly property var vals: {
                    const out = [];
                    if (start < 0) return out;
                    for (let i = 0; i < 24; i++) out.push(now.wx.mq.precipitation[start + i] || 0);
                    return out;
                }
                readonly property real peak: Math.max(1, ...vals)
                Rectangle { width: parent.width; height: 1; color: Theme.hair; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(14) }
                Repeater {
                    model: bars.vals.length
                    Rectangle {
                        required property int index
                        readonly property real v: bars.vals[index]
                        readonly property real w: (bars.width - Theme.px(2) * 23) / 24
                        x: index * (w + Theme.px(2))
                        width: w
                        height: v > 0 ? Math.max(Theme.px(2), (bars.height - Theme.px(16)) * Math.sqrt(v / bars.peak)) : Theme.px(1)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.px(14)
                        radius: Theme.px(1)
                        color: v > 0 ? Theme.primary : Theme.line
                    }
                }
                Repeater {
                    model: [0, 8, 16, 23]
                    Txt {
                        required property int modelData
                        visible: bars.start >= 0
                        x: Math.min(bars.width - implicitWidth, modelData * bars.width / 24)
                        anchors.bottom: parent.bottom
                        text: modelData === 0 ? "now" : bars.start >= 0 && now.wx.mq.time[bars.start + modelData] ? now.wx.mq.time[bars.start + modelData].slice(11, 16) : ""
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsMicro
                    }
                }
            }
        }

        Txt {
            width: parent.width
            text: now.wx.summary
            wrapMode: Text.Wrap
            color: Theme.textBody
            font.pixelSize: Theme.fsBody
            lineHeight: 1.15
        }

        Grid {
            width: parent.width
            columns: 4
            spacing: Theme.s2
            readonly property real cw: (width - spacing * 3) / 4
            Kv { width: parent.cw; key: "wind " + now.wx.windUnit; value: now.cur ? now.wx.wind(now.cur.wind_speed_10m, false) + " " + Sky.compass(now.cur.wind_direction_10m) : "—" }
            Kv { width: parent.cw; key: "gusts"; value: now.cur ? now.wx.wind(now.cur.wind_gusts_10m, false) : "—" }
            Kv { width: parent.cw; key: "humidity"; value: now.cur ? now.cur.relative_humidity_2m + " %" : "—" }
            Kv { width: parent.cw; key: "rain chance"; value: now.wx.h("precipitation_probability") !== undefined ? now.wx.h("precipitation_probability") + " %" : "—" }
        }
    }
}
