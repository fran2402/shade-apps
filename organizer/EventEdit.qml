import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// A new event, or one to change: what, when (a day and two times, or all day), which calendar,
// where, notes. Deleting a repeating one asks: this time, or every time.
Popup {
    id: ed
    required property var app
    required property var cal
    signal message(string text, string kind)

    property var ev: null            // null: a new one
    property bool allDay: false
    property string calName: ""
    property bool askScope: false

    width: Math.min(parent ? parent.width - Theme.s4 * 2 : 600, Theme.px(480))
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? Math.max(Theme.s3, parent.height / 5) : 0
    modal: true
    padding: Theme.s4

    function pad(n) { return String(n).padStart(2, "0") }
    function create(day, hour) {
        ev = null;
        const h = hour === undefined ? Math.min(22, app.today.getHours() + 1) : hour;
        title.text = "";
        date.text = Qt.formatDate(day || app.today, "yyyy-MM-dd");
        start.text = pad(h) + ":00";
        end.text = pad(Math.min(23, h + 1)) + ":00";
        allDay = false;
        calName = cal.defaultCal ? cal.defaultCal.name : "";
        place.text = "";
        notes.text = "";
        askScope = false;
        open();
        title.input.forceActiveFocus();
    }
    function edit(e) {
        ev = e;
        title.text = e.title;
        date.text = Qt.formatDate(e.start, "yyyy-MM-dd");
        start.text = Qt.formatTime(e.start, "HH:mm");
        end.text = Qt.formatTime(e.end, "HH:mm");
        allDay = e.allDay;
        calName = cal.calOf(e.cal).name;
        place.text = e.location;
        notes.text = e.description;
        askScope = false;
        open();
    }
    function parseDay(s) {
        const m = s.trim().match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/);
        return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null;
    }
    function save() {
        const d = parseDay(date.text);
        const t = /^\d{1,2}:\d\d$/;
        if (!title.text.trim().length) { title.input.forceActiveFocus(); return; }
        if (!d) { date.input.forceActiveFocus(); return; }
        if (!allDay && (!t.test(start.text) || !t.test(end.text))) { start.input.forceActiveFocus(); return; }
        const o = { title: title.text.trim(), date: d, allDay: allDay, startTime: start.text, endTime: end.text,
                    calendar: calName, location: place.text, description: notes.text };
        const done = (ok) => { if (ok) { ed.message(ev ? "event changed" : "event added", "done"); ed.close() } else ed.message(cal.error, "warn") };
        if (ev) cal.updateEvent(ev, o, done); else cal.addEvent(o, done);
    }
    function remove(scope) {
        cal.deleteEvent(ev, scope, (ok) => { if (ok) { ed.message("event deleted", "done"); ed.close() } else ed.message(cal.error, "warn") });
    }

    contentItem: Column {
        spacing: Theme.s2
        Keys.onReturnPressed: (e) => { if (!notes.activeFocus) ed.save(); else e.accepted = false }
        Section { width: parent.width; icon: ed.ev ? "calendar-check" : "calendar-plus"; text: ed.ev ? "event" : "new event"
            context: ed.ev && ed.ev.recurring ? "repeats" : "" }
        Field { id: title; width: parent.width; icon: "text-t"; placeholder: "Title" }
        Row {
            width: parent.width
            spacing: Theme.s2
            Field { id: date; width: Theme.px(150); icon: "calendar-blank"; placeholder: "2026-12-24" }
            Field { id: start; visible: !ed.allDay; width: Theme.px(96); icon: "clock"; placeholder: "09:00" }
            Txt { visible: !ed.allDay; anchors.verticalCenter: parent.verticalCenter; text: "–"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsBody }
            Field { id: end; visible: !ed.allDay; width: Theme.px(80); placeholder: "10:00" }
        }
        Row {
            spacing: Theme.s2
            Toggle { on: ed.allDay; onToggled: (v) => ed.allDay = v; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: "all day"; color: Theme.textBody; font.family: Theme.font; font.pixelSize: Theme.fsBody; anchors.verticalCenter: parent.verticalCenter }
            Item { width: Theme.s4; height: 1 }
            Drop {
                width: Theme.px(200)
                options: ed.cal.calendars.map(c => c.name)
                current: ed.calName
                onPicked: (i, v) => ed.calName = ed.cal.calendars[i].name
            }
        }
        Field { id: place; width: parent.width; icon: "map-pin"; placeholder: "Location" }
        Rectangle {
            width: parent.width
            height: Theme.px(80)
            radius: Theme.rControl
            color: Theme.inner
            border.width: notes.activeFocus ? Theme.px(2) : 0
            border.color: Theme.primary
            C.TextArea {
                id: notes
                anchors.fill: parent
                wrapMode: TextEdit.Wrap
                color: Theme.textPrimary
                font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody
                placeholderText: "Notes"
                placeholderTextColor: Theme.textFaint
                background: null
            }
        }
        Item {
            width: parent.width
            height: Theme.control
            Row {
                visible: !!ed.ev
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Button { visible: !ed.askScope; kind: "danger"; icon: "trash"; text: "delete"; onClicked: ed.ev.recurring ? ed.askScope = true : ed.remove("") }
                Button { visible: ed.askScope; kind: "danger"; text: "this time"; onClicked: ed.remove("one") }
                Button { visible: ed.askScope; kind: "danger"; text: "every time"; onClicked: ed.remove("series") }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Button { text: "cancel"; onClicked: ed.close() }
                Button { kind: "primary"; icon: "check"; text: ed.ev ? "save" : "add"; onClicked: ed.save() }
            }
        }
        Txt {
            visible: !!ed.ev && ed.ev.recurring
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Changes apply to every time it repeats."
            color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
        }
    }
}
