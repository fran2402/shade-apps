import QtQuick
import Shade
import ShadeOrganizer

// A month as weeks, Monday first: each day with as many of its events as fit (all-day ones as
// bars, the rest with their time), "+n more" for the others. Click a day to see it alone, an
// event to change it, double click a day for a new event.
Item {
    id: mo
    required property var app
    required property var cal
    property date month: new Date()
    signal openEvent(var ev)
    signal openDay(date day)
    signal newEvent(date day, int hour)

    readonly property date first: { const d = new Date(month.getFullYear(), month.getMonth(), 1); d.setDate(1 - (d.getDay() + 6) % 7); return d }
    readonly property int weeks: {
        const last = new Date(month.getFullYear(), month.getMonth() + 1, 0);
        return Math.ceil(((last - first) / 86400000 + 1) / 7);
    }
    readonly property real cellW: width / 7
    readonly property real cellH: (height - headRow.height) / weeks
    readonly property real chipH: Theme.px(19)

    Row {
        id: headRow
        height: Theme.px(26)
        Repeater {
            model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
            delegate: Text {
                required property string modelData
                width: mo.cellW; height: headRow.height
                leftPadding: Theme.s2; verticalAlignment: Text.AlignVCenter
                text: modelData; color: Theme.textFaint
                font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 1
            }
        }
    }

    Grid {
        anchors.top: headRow.bottom
        columns: 7
        Repeater {
            model: mo.weeks * 7
            delegate: Rectangle {
                id: cell
                required property int index
                readonly property date day: new Date(mo.first.getFullYear(), mo.first.getMonth(), mo.first.getDate() + index)
                readonly property bool inMonth: day.getMonth() === mo.month.getMonth()
                readonly property bool isToday: mo.app.sameDay(day, mo.app.today)
                readonly property var evs: mo.cal.eventsOn(day).slice().sort((a, b) => (b.allDay - a.allDay) || (a.start - b.start))
                readonly property int fits: Math.max(0, Math.floor((height - Theme.px(30)) / (mo.chipH + Theme.px(2))))
                readonly property int shownN: evs.length > fits ? Math.max(0, fits - 1) : evs.length
                width: mo.cellW
                height: mo.cellH
                color: cm.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                border.width: 1
                border.color: Theme.hair
                MouseArea {
                    id: cm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mo.openDay(cell.day)
                    onDoubleClicked: mo.newEvent(cell.day, 9)
                }
                Rectangle {
                    x: Theme.px(4); y: Theme.px(4)
                    width: Math.max(Theme.px(24), dn.implicitWidth + Theme.px(10)); height: Theme.px(22); radius: height / 2
                    color: cell.isToday ? Theme.primary : "transparent"
                    Text {
                        id: dn
                        anchors.centerIn: parent
                        text: cell.day.getDate() === 1 ? Qt.formatDate(cell.day, "d MMM") : cell.day.getDate()
                        color: cell.isToday ? Theme.primaryInk : !cell.inMonth ? Theme.tick : cell.day.getDay() % 6 === 0 ? Theme.secondary : Theme.textPrimary
                        font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: cell.isToday ? Theme.wHeavy : Theme.wStrong
                    }
                }
                Column {
                    x: Theme.px(3); y: Theme.px(28)
                    width: parent.width - Theme.px(6)
                    spacing: Theme.px(2)
                    Repeater {
                        model: cell.evs.slice(0, cell.shownN)
                        delegate: Rectangle {
                            required property var modelData
                            width: parent.width; height: mo.chipH; radius: Theme.px(3)
                            color: modelData.allDay ? Theme.soft(modelData.color, 0.3) : em.containsMouse ? Theme.hoverBg : "transparent"
                            opacity: cell.inMonth ? 1 : 0.55
                            Rectangle { visible: !modelData.allDay; x: Theme.px(4); anchors.verticalCenter: parent.verticalCenter
                                width: Theme.px(6); height: width; radius: width / 2; color: modelData.color }
                            Text {
                                x: modelData.allDay ? Theme.px(5) : Theme.px(14)
                                width: parent.width - x - Theme.px(3)
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: (modelData.allDay ? "" : mo.app.hm(modelData.start) + " ") + modelData.title
                                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                            }
                            MouseArea { id: em; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mo.openEvent(modelData) }
                        }
                    }
                    Text {
                        visible: cell.evs.length > cell.shownN
                        leftPadding: Theme.px(4)
                        text: "+" + (cell.evs.length - cell.shownN) + " more"
                        color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                    }
                }
            }
        }
    }
}
