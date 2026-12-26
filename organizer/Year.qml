import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// The year at a glance: twelve months, days with events tinted (deeper for busier days), today
// filled. Click a day to see it, a month's name to see that month.
Flickable {
    id: yr
    required property var app
    required property var cal
    property int year: new Date().getFullYear()
    signal openDay(date day)
    signal openMonth(date month)

    readonly property int cols: width >= Theme.px(1100) ? 4 : width >= Theme.px(640) ? 3 : 2
    readonly property real gap: Theme.s4
    readonly property real monthW: (width - Theme.px(8) - gap * (cols - 1)) / cols
    readonly property real cell: monthW / 7

    contentHeight: grid.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: Scroll {}

    Grid {
        id: grid
        columns: yr.cols
        columnSpacing: yr.gap
        rowSpacing: yr.gap
        Repeater {
            model: 12
            delegate: Column {
                id: mcol
                required property int index
                readonly property date month: new Date(yr.year, index, 1)
                readonly property date first: { const d = new Date(yr.year, index, 1); d.setDate(1 - (d.getDay() + 6) % 7); return d }
                readonly property bool thisMonth: yr.app.today.getFullYear() === yr.year && yr.app.today.getMonth() === index
                width: yr.monthW
                spacing: Theme.px(2)
                Txt {
                    text: Qt.formatDate(mcol.month, "MMMM").toUpperCase()
                    color: mcol.thisMonth ? Theme.primary : mh.containsMouse ? Theme.textPrimary : Theme.textBody
                    font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; font.letterSpacing: 1
                    bottomPadding: Theme.px(4)
                    MouseArea { id: mh; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: yr.openMonth(mcol.month) }
                }
                Grid {
                    columns: 7
                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]
                        delegate: Txt {
                            required property string modelData
                            width: yr.cell; height: Theme.px(18)
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: modelData; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                        }
                    }
                    Repeater {
                        model: 42
                        delegate: Rectangle {
                            required property int index
                            readonly property date day: new Date(mcol.first.getFullYear(), mcol.first.getMonth(), mcol.first.getDate() + index)
                            readonly property bool inMonth: day.getMonth() === mcol.index
                            readonly property bool isToday: inMonth && yr.app.sameDay(day, yr.app.today)
                            readonly property int n: inMonth ? yr.cal.eventsOn(day).length : 0
                            width: yr.cell; height: Math.min(yr.cell, Theme.px(26))
                            radius: Theme.px(3)
                            color: isToday ? Theme.primary : n > 0 ? Theme.soft(Theme.tertiary, Math.min(0.55, 0.14 + n * 0.1))
                                 : dm.containsMouse && inMonth ? Theme.hoverBg : "transparent"
                            Txt {
                                anchors.centerIn: parent
                                visible: parent.inMonth
                                text: parent.day.getDate()
                                color: parent.isToday ? Theme.primaryInk : parent.day.getDay() % 6 === 0 ? Theme.secondary : Theme.textPrimary
                                font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: parent.isToday ? Theme.wHeavy : parent.n > 0 ? Theme.wStrong : Theme.wBody
                            }
                            MouseArea { id: dm; anchors.fill: parent; enabled: parent.inMonth; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: yr.openDay(parent.day) }
                        }
                    }
                }
            }
        }
    }
}
