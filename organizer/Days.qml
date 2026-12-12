import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// A run of days (one: the day view, seven: the week): all-day events on top, the hours below
// with the events in their calendar's colour, a line at now. Click an empty hour for a new event
// there, an event to change it, a day's heading to see that day alone.
Item {
    id: wk
    required property var app
    required property var cal
    signal openEvent(var ev)
    signal newEvent(date day, int hour)

    readonly property real hourH: Theme.px(56)
    readonly property int firstHour: 0
    property var days: []
    signal openDay(date day)
    readonly property real gutter: Theme.px(48)
    readonly property real colW: (width - gutter - Theme.px(8)) / Math.max(1, days.length)

    // events side by side when they overlap
    function layout(evs) {
        const out = [];
        let group = [], end = 0;
        const flush = () => {
            const cols = [];
            for (const e of group) {
                let c = cols.findIndex(t => t <= e.start);
                if (c < 0) { c = cols.length; cols.push(0); }
                cols[c] = e.end;
                out.push({ ev: e, col: c });
            }
            for (const o of out.slice(out.length - group.length)) o.cols = cols.length;
            group = [];
        };
        for (const e of evs) {
            if (group.length && e.start >= end) flush();
            group.push(e);
            end = Math.max(end, +e.end);
        }
        if (group.length) flush();
        return out;
    }

    // ── the days and their all-day events
    Row {
        id: dayRow
        x: wk.gutter
        Repeater {
            model: wk.days
            delegate: Item {
                required property var modelData
                readonly property bool isToday: wk.app.sameDay(modelData, wk.app.today)
                readonly property var allDay: wk.cal.events.length >= 0 ? wk.cal.eventsOn(modelData).filter(e => e.allDay) : []
                width: wk.colW
                height: Theme.px(40) + allDayH
                readonly property real allDayH: wk.maxAllDay * Theme.px(22)
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDate(modelData, wk.days.length === 1 ? "dddd" : "ddd").toUpperCase()
                        color: parent.parent.isToday ? Theme.primary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 1 }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.px(26); height: width; radius: width / 2
                        color: parent.parent.isToday ? Theme.primary : "transparent"
                        Text { anchors.centerIn: parent; text: modelData.getDate(); color: parent.parent.parent.isToday ? Theme.primaryInk : Theme.textPrimary
                            font.family: Theme.font; font.pixelSize: Theme.fsLarge; font.weight: Theme.wHeavy }
                        MouseArea { anchors.fill: parent; enabled: wk.days.length > 1; cursorShape: Qt.PointingHandCursor; onClicked: wk.openDay(modelData) }
                    }
                }
                Column {
                    y: Theme.px(40)
                    x: Theme.px(2)
                    width: parent.width - Theme.px(4)
                    spacing: Theme.px(2)
                    Repeater {
                        model: parent.parent.allDay
                        delegate: Rectangle {
                            required property var modelData
                            width: parent.width; height: Theme.px(20); radius: Theme.px(3)
                            color: Theme.soft(modelData.color, 0.28)
                            border.width: 1; border.color: Theme.soft(modelData.color, 0.6)
                            Text { x: Theme.px(5); anchors.verticalCenter: parent.verticalCenter; width: parent.width - Theme.px(8); elide: Text.ElideRight
                                text: modelData.title; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: wk.openEvent(modelData) }
                        }
                    }
                }
            }
        }
    }
    readonly property int maxAllDay: { let m = 0; for (const d of days) m = Math.max(m, cal.eventsOn(d).filter(e => e.allDay).length + (cal.events.length * 0)); return m }

    Flickable {
        id: flick
        anchors.top: dayRow.bottom
        anchors.topMargin: Theme.s1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentHeight: 24 * wk.hourH
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        Component.onCompleted: contentY = Math.max(0, Math.min(7.5, wk.app.today.getHours() - 2)) * wk.hourH

        // hours
        Repeater {
            model: 24
            delegate: Item {
                required property int index
                y: index * wk.hourH
                width: flick.width
                height: wk.hourH
                Text { visible: index > 0; y: -implicitHeight / 2; width: wk.gutter - Theme.s2; horizontalAlignment: Text.AlignRight
                    text: String(index).padStart(2, "0") + ":00"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
                Rectangle { x: wk.gutter; width: flick.width - wk.gutter - Theme.px(8); height: 1; color: Theme.hair }
            }
        }
        // the columns
        Repeater {
            model: wk.days
            delegate: Item {
                id: colItem
                required property var modelData
                required property int index
                x: wk.gutter + index * wk.colW
                width: wk.colW
                height: flick.contentHeight
                readonly property bool isToday: wk.app.sameDay(modelData, wk.app.today)
                Rectangle { anchors.fill: parent; color: colItem.isToday ? Qt.rgba(1, 1, 1, 0.03) : "transparent"; border.width: 0 }
                Rectangle { width: 1; height: parent.height; color: Theme.hair }
                MouseArea {
                    anchors.fill: parent
                    onClicked: (m) => wk.newEvent(colItem.modelData, Math.floor(m.y / wk.hourH))
                    cursorShape: Qt.PointingHandCursor
                }
                Repeater {
                    model: wk.cal.events.length >= 0 ? wk.layout(wk.cal.eventsOn(colItem.modelData).filter(e => !e.allDay)) : []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var ev: modelData.ev
                        readonly property date day0: new Date(colItem.modelData.getFullYear(), colItem.modelData.getMonth(), colItem.modelData.getDate())
                        readonly property real h0: Math.max(0, (ev.start - day0) / 3600000)
                        readonly property real h1: Math.min(24, (ev.end - day0) / 3600000)
                        x: Theme.px(2) + modelData.col * (colItem.width - Theme.px(4)) / modelData.cols
                        width: (colItem.width - Theme.px(4)) / modelData.cols - Theme.px(2)
                        y: h0 * wk.hourH + 1
                        height: Math.max(Theme.px(20), (h1 - h0) * wk.hourH - 2)
                        radius: Theme.px(4)
                        color: Theme.soft(ev.color, ev.end < wk.app.today ? 0.16 : 0.3)
                        border.width: 1
                        border.color: Theme.soft(ev.color, 0.65)
                        clip: true
                        Rectangle { width: Theme.px(3); height: parent.height; color: ev.color }
                        Column {
                            x: Theme.px(7); y: Theme.px(3)
                            width: parent.width - Theme.px(10)
                            Text { width: parent.width; text: ev.title; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy }
                            Text { width: parent.width; text: wk.app.hm(ev.start) + " – " + wk.app.hm(ev.end) + (ev.location ? " · " + ev.location : "")
                                elide: Text.ElideRight; visible: parent.parent.height > Theme.px(34)
                                color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: wk.openEvent(ev) }
                    }
                }
                // now
                Rectangle {
                    visible: colItem.isToday
                    y: (wk.app.today.getHours() + wk.app.today.getMinutes() / 60) * wk.hourH
                    width: parent.width; height: Theme.px(2); color: Theme.red
                    Rectangle { x: -Theme.px(4); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(8); height: width; radius: width / 2; color: Theme.red }
                }
            }
        }
    }
}
