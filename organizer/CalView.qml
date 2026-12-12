import QtQuick
import Shade
import ShadeOrganizer

// The calendar: a day, a week, a month or the year, around app.selected. The head moves back and
// forth by one of them (← →), T comes back to today, D W M Y switch.
Item {
    id: cv
    required property var app
    required property var cal
    signal openEvent(var ev)
    signal newEvent(date day, int hour)

    readonly property string mode: app.calMode
    readonly property date sel: app.selected

    Item {
        id: head
        width: parent.width
        height: Theme.px(30)
        Row {
            spacing: Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            IconButton { compact: true; icon: "caret-left"; tip: "back a " + cv.mode + " (←)"; onClicked: cv.app.calStep(-1) }
            IconButton { compact: true; icon: "caret-right"; tip: "on a " + cv.mode + " (→)"; onClicked: cv.app.calStep(1) }
            Button { compact: true; text: "today"; tip: "T"; onClicked: cv.app.showDay(new Date()) }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: Theme.s2
                text: cv.app.calTitle()
                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wHeavy
            }
        }
        Seg {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.controlSm
            model: [{ text: "day", key: "D" }, { text: "week", key: "W" }, { text: "month", key: "M" }, { text: "year", key: "Y" }]
            currentIndex: ["day", "week", "month", "year"].indexOf(cv.mode)
            onActivated: (i) => cv.app.setCalMode(["day", "week", "month", "year"][i])
        }
    }

    Item {
        anchors.top: head.bottom
        anchors.topMargin: Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        Days {
            anchors.fill: parent
            visible: cv.mode === "day" || cv.mode === "week"
            app: cv.app
            cal: cv.cal
            days: {
                if (cv.mode === "day") return [new Date(cv.sel.getFullYear(), cv.sel.getMonth(), cv.sel.getDate())];
                const w = cv.app.weekStart, d = [];
                for (let i = 0; i < 7; i++) d.push(new Date(w.getFullYear(), w.getMonth(), w.getDate() + i));
                return d;
            }
            onOpenEvent: (ev) => cv.openEvent(ev)
            onNewEvent: (d, h) => cv.newEvent(d, h)
            onOpenDay: (d) => { cv.app.showDay(d); cv.app.setCalMode("day") }
        }
        Month {
            anchors.fill: parent
            visible: cv.mode === "month"
            app: cv.app
            cal: cv.cal
            month: new Date(cv.sel.getFullYear(), cv.sel.getMonth(), 1)
            onOpenEvent: (ev) => cv.openEvent(ev)
            onNewEvent: (d, h) => cv.newEvent(d, h)
            onOpenDay: (d) => { cv.app.showDay(d); cv.app.setCalMode("day") }
        }
        Year {
            anchors.fill: parent
            visible: cv.mode === "year"
            app: cv.app
            cal: cv.cal
            year: cv.sel.getFullYear()
            onOpenDay: (d) => { cv.app.showDay(d); cv.app.setCalMode("day") }
            onOpenMonth: (m) => { cv.app.showDay(m); cv.app.setCalMode("month") }
        }
    }
}
