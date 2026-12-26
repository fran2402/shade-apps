import QtQuick
import Shade

// Calendars, events and tasks, all from chroncal (its CLI, JSON out): reading a window of days,
// and every change through chroncal too, so its CalDAV sync carries them to the server.
QtObject {
    id: cal
    readonly property bool available: Os.has("chroncal")
    property var calendars: []            // [{id, name, color, is_default, remote_url}]
    property var hidden: Store.value("organizer/hiddenCals", []) || []
    property var events: []               // [{id, uid, title, start, end, allDay, cal, color, location, description, recurring, instance}]
    property var todos: []                // [{id, uid, title, due, done, cal, color, description, priority}]
    property string error: ""
    property bool syncing: false
    property date from: new Date(0)
    property date to: new Date(0)
    signal changed()

    function iso(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function calOf(id) { return calendars.find(c => c.id === id) || { name: "", color: Theme.primary } }
    function shown(id) { return hidden.indexOf(id) < 0 }
    function toggle(id) {
        const h = hidden.slice();
        const i = h.indexOf(id);
        if (i >= 0) h.splice(i, 1); else h.push(id);
        hidden = h;
        Store.setValue("organizer/hiddenCals", h);
    }
    readonly property var defaultCal: calendars.find(c => c.is_default) || calendars[0] || null

    function run(args, cb, failMsg) {
        if (!available) { error = "chroncal is not installed"; if (cb) cb(false, null); return; }
        Os.run(["chroncal"].concat(args).concat(["-o", "json"]), function (code, out, err) {
            let data = null;
            try { data = out.trim().length ? JSON.parse(out) : null; } catch (e) {}
            if (code !== 0) {
                let msg = err.trim();
                try { msg = JSON.parse(msg).error || msg; } catch (e) {}
                cal.error = (failMsg ? failMsg + ": " : "") + (msg || "chroncal failed");
                if (cb) cb(false, cal.error);
                return;
            }
            cal.error = "";
            if (cb) cb(true, data);
        }, "", 60000);
    }

    // an RFC 3339 time from chroncal → a local Date; all-day: the date as written
    function parseTime(s, allDay) {
        if (!s) return null;
        if (allDay) { const m = s.match(/^(\d{4})-(\d\d)-(\d\d)/); return new Date(+m[1], +m[2] - 1, +m[3]); }
        return new Date(s);
    }
    function loadCalendars(then) {
        run(["calendar", "list"], function (ok, data) {
            if (ok && Array.isArray(data)) {
                cal.calendars = data;
                // events that came first get their calendar's colour now
                cal.events = cal.events.map(e => Object.assign({}, e, { color: cal.calOf(e.cal).color || Theme.primary }));
            }
            if (then) then();
        });
    }
    property int loadGen: 0
    function load(f, t) {
        if (f) from = f;
        if (t) to = t;
        const gen = ++loadGen;                 // only the newest window counts
        run(["event", "list", "--from", iso(from), "--to", iso(to)], function (ok, data) {
            if (gen !== cal.loadGen || !ok || !Array.isArray(data)) return;
            cal.events = data.filter(e => e.status !== "CANCELLED").map(e => {
                const c = cal.calOf(e.calendar_id);
                const start = cal.parseTime(e.instance_time || e.start_time, e.all_day);
                let end = cal.parseTime(e.end_time, e.all_day);
                if (e.instance_time && e.start_time && e.end_time)       // an occurrence keeps the series' length
                    end = new Date(start.getTime() + (new Date(e.end_time) - new Date(e.start_time)));
                return { id: e.id, uid: e.uid, title: e.title || "(untitled)", start: start, end: end || start, allDay: !!e.all_day,
                         cal: e.calendar_id, color: Qt.lighter(c.color || Theme.primary, 1.0), location: e.location || "", description: e.description || "",
                         recurring: !!(e.recurrence_rule || e.recurrence_id || e.instance_time), instance: e.instance_time || "" };
            }).sort((a, b) => a.start - b.start);
            cal.changed();
        });
        loadTodos();
    }
    function loadTodos() {
        run(["todo", "list", "--all"], function (ok, data) {
            if (!ok || !Array.isArray(data)) return;
            const recent = Date.now() - 2 * 86400000;
            cal.todos = data.filter(t => t.status !== "CANCELLED" && (t.status !== "COMPLETED" || !t.completed_at || new Date(t.completed_at) > recent))
                .map(t => ({ id: t.id, uid: t.uid, title: t.summary || "(untitled)", due: t.due_date ? t.due_date.slice(0, 10) : "",
                             done: t.status === "COMPLETED", cal: t.calendar_id, color: Qt.lighter(cal.calOf(t.calendar_id).color || Theme.primary, 1.0),
                             description: t.description || "", priority: t.priority || 0 }))
                .sort((a, b) => (a.done - b.done) || ((a.due || "9999") < (b.due || "9999") ? -1 : (a.due || "9999") > (b.due || "9999") ? 1 : 0));
            cal.changed();
        });
    }
    function reload() { loadCalendars(() => load()) }
    Component.onCompleted: {
        // the app may already have asked for a window (ensure); else around now
        if (+from === +to) {
            const t = new Date();
            from = new Date(t.getFullYear(), t.getMonth() - 1, 1);
            to = new Date(t.getFullYear(), t.getMonth() + 3, 1);
        }
        reload();
    }

    // the shown events by day ("yyyy-MM-dd" → [events]): an event is on its first day and on every
    // day it still runs into (all-day ends are exclusive). Built once per change, so a month or a
    // year of days can ask cheaply.
    readonly property var byDay: {
        const m = {};
        for (const e of events) {
            if (!shown(e.cal)) continue;
            const d = new Date(e.start.getFullYear(), e.start.getMonth(), e.start.getDate());
            for (let n = 0; n < 400; n++) {
                const k = iso(d);
                (m[k] || (m[k] = [])).push(e);
                d.setDate(d.getDate() + 1);
                if (d >= e.end) break;
            }
        }
        return m;
    }
    function eventsOn(day) { return byDay[iso(day)] || [] }
    // events for [lo, hi) at hand: load a window around it when it isn't
    function ensure(lo, hi) {
        if (lo >= from && hi <= to) return;
        load(new Date(lo.getFullYear(), lo.getMonth() - 1, 1), new Date(hi.getFullYear(), hi.getMonth() + 2, 1));
    }

    // ── changes
    // {title, date (Date), allDay, startTime "HH:MM", endTime "HH:MM", endDate (Date, all-day), calendar (name), location, description}
    function eventArgs(o) {
        const a = ["--date", iso(o.date)];
        if (!o.allDay) {
            a.push("--time", o.startTime);
            if (o.endTime) a.push("--end-time", o.endTime);
        } else if (o.endDate && iso(o.endDate) !== iso(o.date)) {
            a.push("--end-date", iso(o.endDate));
        }
        if (o.calendar) a.push("--calendar", o.calendar);
        if (o.location !== undefined) a.push("--location", o.location);
        if (o.description !== undefined) a.push("--description", o.description);
        return a;
    }
    function addEvent(o, cb) {
        run(["event", "add", o.title].concat(eventArgs(o)), function (ok, d) { if (ok) cal.load(); if (cb) cb(ok, d) }, "Could not add the event");
    }
    function updateEvent(ev, o, cb) {
        const args = ["event", "update", String(ev.id), "--title", o.title].concat(eventArgs(o));
        run(args, function (ok, d) { if (ok) cal.load(); if (cb) cb(ok, d) }, "Could not change the event");
    }
    // scope: "one" (this occurrence) · "series" · "" (not recurring)
    function deleteEvent(ev, scope, cb) {
        const args = ["event", "delete", String(ev.id), "--yes"];
        if (ev.recurring && scope === "one" && ev.instance) args.push("--recurrence-id", ev.instance);
        else if (ev.recurring) args.push("--series");
        run(args, function (ok, d) { if (ok) cal.load(); if (cb) cb(ok, d) }, "Could not delete the event");
    }
    function importInvite(file, calendarName, cb) {
        const args = ["ical", "import", file];
        if (calendarName) args.push("--calendar", calendarName);
        run(args, function (ok, d) { if (ok) cal.load(); if (cb) cb(ok, d) }, "Could not add the invitation");
    }

    // "reply to Ivan tomorrow #thesis" → {title, due, list}
    function parseTask(textIn) {
        let t = " " + textIn.trim() + " ";
        let due = "", list = "";
        const now = new Date();
        const day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const add = (n) => new Date(day0.getTime() + n * 86400000);
        const lm = t.match(/\s#([\w-]+)\s/);
        if (lm) { list = lm[1]; t = t.replace(lm[0], " "); }
        const months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
        const days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
        let m;
        if ((m = t.match(/\s(today|tonight)\s/i))) { due = iso(day0); t = t.replace(m[0], " "); }
        else if ((m = t.match(/\s(tomorrow|tmrw|tmr)\s/i))) { due = iso(add(1)); t = t.replace(m[0], " "); }
        else if ((m = t.match(/\sin (\d+) (day|days|week|weeks)\s/i))) { due = iso(add(+m[1] * (m[2].startsWith("week") ? 7 : 1))); t = t.replace(m[0], " "); }
        else if ((m = t.match(/\s(\d{4}-\d\d-\d\d)\s/))) { due = m[1]; t = t.replace(m[0], " "); }
        else if ((m = t.match(/\s(\d{1,2})[ .\/-]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s/i))
              || (m = t.match(/\s(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.? (\d{1,2})\s/i))) {
            const dd = /^\d/.test(m[1]) ? +m[1] : +m[2], mm = months.indexOf((/^\d/.test(m[1]) ? m[2] : m[1]).toLowerCase().slice(0, 3));
            let d = new Date(now.getFullYear(), mm, dd);
            if (d < day0) d = new Date(now.getFullYear() + 1, mm, dd);
            due = iso(d); t = t.replace(m[0], " ");
        } else if ((m = t.match(/\s(\d{1,2})\/(\d{1,2})\s/))) {
            let d = new Date(now.getFullYear(), +m[2] - 1, +m[1]);
            if (d < day0) d = new Date(now.getFullYear() + 1, +m[2] - 1, +m[1]);
            due = iso(d); t = t.replace(m[0], " ");
        } else if ((m = t.match(/\s(next )?(sun|mon|tue|wed|thu|fri|sat)[a-z]*\s/i))) {
            const want = days.indexOf(m[2].toLowerCase());
            let n = (want - day0.getDay() + 7) % 7;
            if (n === 0 || m[1]) n += 7;
            due = iso(add(n)); t = t.replace(m[0], " ");
        }
        t = t.replace(/\s(at )?\d{1,2}[:.]\d\d\s/, " ");     // a time: the due date carries the day
        return { title: t.replace(/\s+/g, " ").trim(), due: due, list: list };
    }
    function addTask(textIn, extra, cb) {
        const p = parseTask(textIn);
        if (!p.title.length) return;
        const args = ["todo", "add", p.title];
        if (p.due) args.push("--due", p.due);
        const c = p.list ? calendars.find(c => c.name.toLowerCase() === p.list.toLowerCase()) : null;
        if (c) args.push("--calendar", c.name);
        else if (extra && extra.calendar) args.push("--calendar", extra.calendar);
        if (extra && extra.description) args.push("--description", extra.description);
        run(args, function (ok, d) { if (ok) cal.loadTodos(); if (cb) cb(ok, d) }, "Could not add the task");
    }
    function setDone(t, done) {
        // shown at once; chroncal confirms
        todos = todos.map(x => x.id === t.id ? Object.assign({}, x, { done: done }) : x);
        run(done ? ["todo", "complete", String(t.id)] : ["todo", "update", String(t.id), "--status", "NEEDS-ACTION"],
            function () { cal.loadTodos() }, "Could not change the task");
    }
    function deleteTask(t) {
        todos = todos.filter(x => x.id !== t.id);
        run(["todo", "delete", String(t.id), "--yes"], function () { cal.loadTodos() }, "Could not delete the task");
    }
    function sync() {
        if (syncing) return;
        syncing = true;
        Os.run(["chroncal", "sync", "run"], function (code, out, err) {
            cal.syncing = false;
            cal.error = code === 0 ? "" : "sync: " + (err.trim().split("\n").pop() || "failed");
            cal.reload();
        }, "", 180000);
    }
}
