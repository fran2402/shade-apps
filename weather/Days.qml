import QtQuick
import Shade
import "Sky.js" as Sky

// Sixteen days: the sky, the chance and amount of precipitation, the day's range as a bar on one
// scale for all of them (today's bar holds a dot at the temperature now), and the strongest wind.
// A click shows that day in the meteogram.
Card {
    id: days
    required property var wx
    property int picked: wx.today
    signal pick(int day)
    icon: "calendar-blank"
    title: "16 days"
    context: "click a day for its hours"

    readonly property int first: wx.today
    readonly property int count: wx.dy ? wx.dy.time.length - first : 0
    readonly property real lo: { let m = Infinity; if (wx.dy) for (let i = first; i < wx.dy.time.length; i++) m = Math.min(m, wx.dy.temperature_2m_min[i]); return m }
    readonly property real hi: { let m = -Infinity; if (wx.dy) for (let i = first; i < wx.dy.time.length; i++) m = Math.max(m, wx.dy.temperature_2m_max[i]); return m }
    // a temperature's colour, cold to hot
    function heat(c) {
        return c < -5 ? Theme.tertiary : c < 3 ? Theme.primary : c < 12 ? Theme.secondary : c < 20 ? Theme.green : c < 27 ? Theme.yellow : c < 32 ? Theme.orange : Theme.red;
    }

    Column {
        anchors.fill: parent
        spacing: Theme.px(2)
        Repeater {
            model: days.count
            delegate: Rectangle {
                id: row
                required property int index
                readonly property int i: days.first + index
                readonly property var dd: days.wx.dy
                readonly property real tmin: dd.temperature_2m_min[i]
                readonly property real tmax: dd.temperature_2m_max[i]
                readonly property bool here: days.picked === i
                width: parent.width
                height: (parent.height - Theme.px(2) * (days.count - 1)) / Math.max(1, days.count)
                radius: Theme.rControl
                color: here ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
                border.width: here ? 1 : 0
                border.color: Theme.primary

                Txt {
                    id: dn
                    x: Theme.s2
                    width: Theme.px(74)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.index === 0 ? "Today" : row.index === 1 ? "Tomorrow" : Qt.formatDate(new Date(days.wx.msOf(row.dd.time[row.i] + "T12:00")), "ddd d")
                    font.weight: row.index === 0 ? Theme.wHeavy : Theme.wStrong
                    color: Theme.textPrimary
                }
                Icon {
                    id: ic
                    anchors.left: dn.right
                    anchors.verticalCenter: parent.verticalCenter
                    name: Sky.icon(row.dd.weather_code[row.i], true)
                    weight: "duotone"
                    size: Theme.px(20)
                    color: Sky.tone(row.dd.weather_code[row.i], true, Theme)
                }
                // precipitation: the chance, and how much
                Column {
                    id: pr
                    anchors.left: ic.right
                    anchors.leftMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(64)
                    readonly property int chance: row.dd.precipitation_probability_max[row.i] || 0
                    readonly property real sum: row.dd.precipitation_sum[row.i] || 0
                    Txt {
                        text: pr.chance + "%"
                        color: pr.chance >= 50 ? Theme.primary : pr.chance >= 20 ? Theme.textBody : Theme.textFaint
                        font.pixelSize: Theme.fsSmall
                        font.weight: Theme.wStrong
                    }
                    Txt {
                        visible: pr.sum >= 0.1 && row.height > Theme.px(30)
                        text: days.wx.mm(pr.sum) + (row.dd.snowfall_sum[row.i] >= 0.5 ? " ❄" : "")
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsMicro
                    }
                }
                Txt {
                    id: lot
                    anchors.left: pr.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(34)
                    horizontalAlignment: Text.AlignRight
                    text: days.wx.t(row.tmin)
                    color: Theme.textMuted
                    font.weight: Theme.wStrong
                }
                // the range bar
                Item {
                    id: track
                    anchors.left: lot.right
                    anchors.leftMargin: Theme.s2
                    anchors.right: hit.left
                    anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.px(6)
                    readonly property real span: Math.max(1, days.hi - days.lo)
                    Rectangle { anchors.fill: parent; radius: height / 2; color: Theme.line }
                    Rectangle {
                        x: track.width * (row.tmin - days.lo) / track.span
                        width: Math.max(height, track.width * (row.tmax - row.tmin) / track.span)
                        height: parent.height
                        radius: height / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: days.heat(row.tmin) }
                            GradientStop { position: 1; color: days.heat(row.tmax) }
                        }
                    }
                    Rectangle {
                        visible: row.index === 0 && !!days.wx.cur
                        readonly property real t: days.wx.cur ? days.wx.cur.temperature_2m : 0
                        width: Theme.px(10); height: width; radius: width / 2
                        x: track.width * (Math.max(days.lo, Math.min(days.hi, t)) - days.lo) / track.span - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.textPrimary
                        border.width: Theme.px(2)
                        border.color: Theme.base
                    }
                }
                Txt {
                    id: hit
                    anchors.right: wind.left
                    anchors.rightMargin: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(34)
                    text: days.wx.t(row.tmax)
                    color: Theme.textPrimary
                    font.weight: Theme.wStrong
                }
                // the wind: strongest gust and where it comes from
                Row {
                    id: wind
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(96)
                    spacing: Theme.px(6)
                    Icon {
                        name: "navigation-arrow"
                        size: Theme.px(12)
                        color: Theme.textMuted
                        // the arrow points where the wind blows to
                        rotation: (row.dd.wind_direction_10m_dominant[row.i] || 0) - 135
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: days.wx.wind(row.dd.wind_gusts_10m_max[row.i], false)
                        color: row.dd.wind_gusts_10m_max[row.i] >= 60 ? Theme.orange : Theme.textBody
                        font.pixelSize: Theme.fsSmall
                        font.weight: Theme.wStrong
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt { text: days.wx.windUnit; color: Theme.textFaint; font.pixelSize: Theme.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea {
                    id: hov
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { days.picked = row.i; days.pick(row.i) }
                }
            }
        }
    }
}
