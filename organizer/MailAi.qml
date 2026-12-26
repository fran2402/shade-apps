import QtQuick
import Shade

// What the local model makes of mail (Settings → Local AI → Organizer): a conversation's summary
// (cited by message, [n]), the dates in it worth a calendar entry and the tasks it asks for, a few
// short replies; today's inbox as "since this morning". The model runs only when you ask (each has
// its chip: nothing is read on opening), and all of it is a suggestion: nothing is sent, booked or
// filed until you take it. Results are kept on disk
// (~/.cache/shade-organizer/ai), so a conversation opened again doesn't ask the model again.
QtObject {
    id: ai
    required property var app
    required property var cal
    property var insights: ({})          // conversation key → {busy, summary, sources, events, tasks, replies, seconds, model, error}
    property var digest: null            // {busy, items: [{kind: reply|event|know, text, uid, event}], seconds, n, error}
    property var dismissed: Store.list("organizer/aiDismissed")
    property int jobId: 0
    property int draftJob: 0
    property int actionsJob: 0
    property int digestJob: 0
    readonly property string dir: Os.cacheDir("shade-organizer") + "/ai"

    readonly property bool anyThread: Ai.can["mail.summary"] || Ai.can["mail.events"] || Ai.can["mail.replies"]

    function fileOf(key) { return dir + "/" + key.replace(/[^A-Za-z0-9._-]/g, "_") + ".json" }
    function set(key, o) { const m = Object.assign({}, insights); m[key] = o; insights = m }
    function dismiss(id) { dismissed = Store.pushRecent("organizer/aiDismissed", id, 400) }
    function isDismissed(id) { return dismissed.indexOf(id) >= 0 }

    function plain(t) { return String(t || "").replace(/\r/g, "").replace(/\n{3,}/g, "\n\n").trim() }
    // the day, and the week ahead spelled out: "on Thursday" is a lookup, not arithmetic the model gets wrong
    function today() {
        const d = new Date(), next = [];
        for (let i = 1; i <= 7; i++) next.push(Qt.formatDate(new Date(d.getFullYear(), d.getMonth(), d.getDate() + i), "dddd yyyy-MM-dd"));
        return Qt.formatDate(d, "dddd yyyy-MM-dd") + " (coming days: " + next.join(", ") + ")";
    }

    // ── a conversation. Opening one only gathers its text (and what was found before, from disk);
    // dates and tasks, the summary and reply drafts each wait for their chip.
    property var ctx: ({})               // key → {parts, sources, n, total, sentDay, text} for the later passes
    function sysPrompt() {
        return "You help the user with their mail. Today is " + today() + ". The user is " + (app.fromName || "the reader")
             + ". Always write to the user as 'you': never by name and never as he or she. Reply with JSON only.";
    }
    function list(a) { return Array.prototype.slice.call(a || []) }
    function save(key) { const r = insights[key]; if (r && !r.busy && !r.actionsBusy && !r.error) { Os.mkpath(dir); Os.writeJson(fileOf(key), r) } }
    function patch(key, o) { set(key, Object.assign({}, insights[key] || {}, o)) }

    function request(key, thread, bodies) {
        if (!anyThread || !key || !thread.length) return;
        const lastBody = bodies[app.keyOf(thread[thread.length - 1])];
        if (!lastBody) return;                     // the text isn't here yet

        // the messages, oldest first, numbered for the citations
        const parts = [], sources = [];
        let total = 0;
        for (let i = 0; i < thread.length; i++) {
            const t = thread[i], b = bodies[app.keyOf(t)];
            const text = plain(b ? b.text : t.snippet).slice(0, i === thread.length - 1 ? 6000 : 1500);
            total += text.length;
            parts.push("[" + (i + 1) + "] From " + (t.mine ? "me" : (t.from || t.fromAddr)) + ", " + Qt.formatDateTime(new Date(t.date), "ddd d MMM yyyy HH:mm")
                       + "\nSubject: " + (t.subject || "") + "\n" + text);
            sources.push({ n: i + 1, label: (t.mine ? "me" : (t.from || t.fromAddr)), sub: Qt.formatDate(new Date(t.date), "d MMM") });
        }
        const newest = new Date(thread[thread.length - 1].date);
        const c = Object.assign({}, ctx);
        c[key] = { parts: parts, sources: sources, n: thread.length, total: total, text: parts.join("\n\n").toLowerCase(),
                   sentDay: new Date(newest.getFullYear(), newest.getMonth(), newest.getDate()) };
        ctx = c;

        const have = insights[key];
        if (have && have.n === thread.length) return;
        const cached = Os.readJson(fileOf(key));
        set(key, cached && cached.n === thread.length ? cached : { n: thread.length, sources: sources });
    }
    // dates and tasks not looked for yet (an empty list means looked, none found)
    function canFind(key) { const r = insights[key]; return !!ctx[key] && Ai.can["mail.events"] && !!r && r.events === undefined && !r.actionsBusy }
    // a long one is worth summing up; a short one, alone, isn't
    function canSummarize(key) { const c = ctx[key]; return !!c && Ai.can["mail.summary"] && (c.total > 700 || c.n > 2) }

    // ── dates and tasks, by the quick model
    function findActions(key) {
        const c = ctx[key];
        if (!c || !insights[key] || insights[key].actionsBusy) return;
        const now = new Date(), day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const schema = { type: "object", properties: {
                events: { type: "array", maxItems: 2, items: { type: "object", properties: {
                    title: { type: "string" }, weekday: { type: "string" }, date: { type: "string" }, start: { type: "string" } }, required: ["title", "weekday", "date", "start"] } },
                tasks: { type: "array", maxItems: 2, items: { type: "object", properties: { title: { type: "string" }, due: { type: "string" } }, required: ["title", "due"] } } },
            required: ["events", "tasks"] };
        // few and short: every word the model writes costs time on the CPU
        const ask = "events: at most two meetings or occasions the mail itself gives a day for, that you would put in your calendar: a short title, "
            + "the weekday only if the mail writes it (else empty), date as YYYY-MM-DD, start as HH:MM only if the mail gives a time (else empty). "
            + "Never guess a date or a time that isn't in the mail. Only future ones; a deadline is a task, not an event. Usually there are none: then an empty list.\n"
            + "tasks: at most two things you are asked to do, each a short imperative of a few words, due as YYYY-MM-DD or empty. An empty list if nothing is asked.";
        // "on Thursday": the model names the day right but may count the date wrong; the nearest date with
        // that weekday (within three days of its guess) is the one meant, if the mail really says the day
        const names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
        const fixDay = (e) => {
            if (e.start === "00:00") e = Object.assign({}, e, { start: "" });     // "no time" written as midnight
            const want = names.indexOf(String(e.weekday || "").trim().toLowerCase());
            const d = /^\d{4}-\d\d-\d\d$/.test(e.date || "") ? new Date(e.date + "T12:00:00") : null;
            if (want < 0 || !d || d.getDay() === want || c.text.indexOf(names[want]) < 0) return e;
            let best = null;
            for (let k = -3; k <= 3; k++) {
                const x = new Date(d.getFullYear(), d.getMonth(), d.getDate() + k, 12);
                if (x.getDay() === want && x >= day0 && (!best || Math.abs(k) < Math.abs(best.k))) best = { k: k, x: x };
            }
            return best ? Object.assign({}, e, { date: Qt.formatDate(best.x, "yyyy-MM-dd") }) : e;
        };
        // a date on or before the day it was sent is the mail's own date, not something to come
        // and the mail must name that day itself (its weekday, its day and month, or today / tomorrow):
        // a small model otherwise turns the date the mail was sent into a meeting
        const months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
        const named = (d) => c.text.indexOf(names[d.getDay()]) >= 0 || /\b(today|tomorrow|tonight|vandaag|morgen|danas|sutra)\b/.test(c.text)
            || (new RegExp("\\b0?" + d.getDate() + "(st|nd|rd|th)?\\b").test(c.text) && new RegExp("\\b" + months[d.getMonth()]).test(c.text))
            || c.text.indexOf(Qt.formatDate(d, "yyyy-MM-dd")) >= 0 || new RegExp("\\b0?" + d.getDate() + "[./-]0?" + (d.getMonth() + 1) + "\\b").test(c.text);
        const real = (e) => {
            if (!e.title || !/^\d{4}-\d\d-\d\d$/.test(e.date || "")) return false;
            const d = new Date(e.date + "T12:00:00");
            return d >= day0 && d > c.sentDay && named(d);
        };
        patch(key, { actionsBusy: true });
        const t0 = Date.now();
        ai.actionsJob = Ai.chat([{ role: "system", content: sysPrompt() }, { role: "user", content: c.parts.join("\n\n") }, { role: "user", content: ask }],
                           { role: "quick", format: schema, label: "looking for dates and tasks", temperature: 0.1, max: 160 }, null, (ok, text) => {
            const o = ok ? Ai.parse(text) : null;
            patch(key, { actionsBusy: false, actionsSeconds: (Date.now() - t0) / 1000,
                         events: o ? list(o.events).map(fixDay).filter(real) : [],
                         tasks: o ? list(o.tasks).filter(t => t.title).slice(0, 2) : [] });
            save(key);
        });
    }

    // ── the summary, when asked for
    function summarize(key) {
        const c = ctx[key], r = insights[key];
        if (!c || !canSummarize(key) || (r && (r.busy || r.summary))) return;
        const schema = { type: "object", properties: { summary: { type: "string" } }, required: ["summary"] };
        const ask = "summary: two or three plain sentences on what the conversation is about and what is asked of you, "
            + (c.n > 1 ? "citing messages as [n] after each fact." : "without citations.");
        patch(key, { busy: true, error: "" });
        const t0 = Date.now();
        ai.jobId = Ai.chat([{ role: "system", content: sysPrompt() }, { role: "user", content: c.parts.join("\n\n") }, { role: "user", content: ask }],
                           { format: schema, label: "reading " + c.n + (c.n === 1 ? " message" : " messages"), temperature: 0.2 }, null, (ok, text) => {
            const o = ok ? Ai.parse(text) : null;
            if (!o) { patch(key, { busy: false, error: ok ? "The model returned an invalid response. Try again." : text }); return; }
            patch(key, { busy: false, seconds: (Date.now() - t0) / 1000, model: Ai.label(Ai.model("text")),
                         summary: String(o.summary || "").replace(c.n > 1 ? /$^/ : /\s*\[\d+\]/g, "") });
            save(key);
        });
    }

    // ── reply drafts, when asked for (the chip over the reply); `again`: three others in place of those
    // shown (↻), told what those said so it doesn't write them twice
    function draftReplies(key, again) {
        const c = ctx[key], r = insights[key];
        if (!c || !Ai.can["mail.replies"] || !r || r.drafting || (!again && r.replies && r.replies.length)) return;
        const before = again ? list(r.replies) : [];
        const schema = { type: "object", properties: { replies: { type: "array", maxItems: 3, items: { type: "object", properties: {
                             label: { type: "string" }, text: { type: "string" } }, required: ["label", "text"] } } }, required: ["replies"] };
        const me = String(app.fromName || "").trim().split(/\s+/)[0];
        const ask = "replies: three different replies you could send to the newest message, in the language it is written in, each taking a different "
            + "line (say yes, say no or not now, ask what is unclear…, whichever fit). label is 2 to 5 words saying what it does. "
            + "text is the whole mail, ready to send: a greeting with the sender's name, then one to three short paragraphs that answer what the "
            + "newest message actually says and asks, point by point, in the tone it was written in (formal stays formal), with nothing made up "
            + "that the conversation doesn't give, and a closing line and sign-off" + (me ? " with the name " + me : " without a name") + ". "
            + "Separate paragraphs with a blank line. Not one sentence: a real mail."
            + (before.length ? "\nWrite three that differ from these, which weren't right: " + before.map(x => x.label).join("; ") + "." : "");
        patch(key, { drafting: true });
        ai.draftJob = Ai.chat([{ role: "system", content: sysPrompt() }, { role: "user", content: c.parts.join("\n\n") }, { role: "user", content: ask }],
                              { format: schema, label: "drafting replies", temperature: again ? 0.7 : 0.4 }, null, (ok, text) => {
            const o = ok ? Ai.parse(text) : null;
            const got = o ? list(o.replies).filter(x => x.label && x.text).slice(0, 3)
                                .map(x => ({ label: x.label, text: String(x.text).replace(/\r/g, "").replace(/\n{3,}/g, "\n\n").trim() })) : [];
            // nothing back on a redo: keep the ones there were
            patch(key, { drafting: false, replies: got.length ? got : before });
            save(key);
        });
    }
    // ── a message not in English, into English, when asked: streamed into its card as it is written
    property var translations: ({})      // message key → {busy, text, error, seconds, job}
    readonly property var english: ["the", "and", "of", "you", "your", "for", "that", "with", "this", "are", "have", "will", "please",
                                    "from", "would", "our", "can", "not", "be", "it", "at", "or", "if", "has", "was", "they", "which", "is"]
    // a cheap look, no model: how much of it is the small words every English text is full of
    function foreign(text) {
        const words = String(text || "").split("\n").filter(l => !/^\s*>/.test(l)).join(" ")
                      .replace(/https?:\S+/g, " ").toLowerCase().match(/[a-z\u00c0-\u024f']+/g) || [];
        const some = words.slice(0, 400), hits = some.filter(w => english.indexOf(w) >= 0).length;
        // a line or two: foreign only when it shows it (letters English has none of) and has no English in it
        if (words.length < 8) return words.length >= 3 && hits === 0 && /[\u00c0-\u024f]/.test(some.join(""));
        return hits / some.length < 0.05;
    }
    function trFile(key) { return dir + "/" + key.replace(/[^A-Za-z0-9._-]/g, "_") + ".en.json" }
    function setTr(key, v) { const o = Object.assign({}, translations); if (v === undefined) delete o[key]; else o[key] = v; translations = o }
    function translation(key) {
        if (translations[key]) return translations[key];
        const c = Os.readJson(trFile(key));
        return c && c.text ? c : null;
    }
    // the English so far, out of the JSON as it streams in ({"language": "…", "english": "…)
    function partEnglish(sofar) {
        const m = /"english"\s*:\s*"/.exec(sofar);
        if (!m) return "";
        return sofar.slice(m.index + m[0].length).replace(/"\s*}?\s*$/, "").replace(/\\n/g, "\n").replace(/\\"/g, "\"").replace(/\\\\/g, "\\");
    }
    function squash(t) { return String(t).toLowerCase().replace(/[^a-z0-9\u00c0-\u024f]+/g, "") }
    function translate(key, text) {
        if (!Ai.can["mail.translate"] || (translations[key] && translations[key].busy)) return;
        const cached = Os.readJson(trFile(key));
        // (one that came back untranslated, from before the check, is done again)
        if (cached && cached.text && squash(cached.text) !== squash(plain(text).slice(0, 6000))) { setTr(key, cached); return; }
        const t0 = Date.now();
        setTr(key, { busy: true, text: "", error: "" });
        // The answer is JSON, its language named first and the English after: a short mail that
        // reads like an instruction ("cut along the green line") otherwise comes back as it was,
        // the small model taking it for a message to it rather than a text to translate.
        const src = plain(text).slice(0, 6000);
        const job = Ai.chat([{ role: "system", content: "You translate mail into English. Keep the meaning, names, numbers and dates exactly, and every web or mail address "
                                                      + "letter for letter, untranslated; keep paragraphs and lists." },
                             { role: "user", content: "Say which language this mail is in, then give it in English.\n\n" + src }],
                            { role: "translate", label: "translating a mail", temperature: 0.2,
                              format: { type: "object", required: ["language", "english"],
                                        properties: { language: { type: "string" }, english: { type: "string" } } } },
                            (sofar) => { if (translations[key] && translations[key].busy) setTr(key, Object.assign({}, translations[key], { text: partEnglish(sofar) })) },
                            (ok, out) => {
            if (!translations[key]) return;                        // closed meanwhile
            const o = ok ? Ai.parse(out) : null;
            const en = o && o.english ? String(o.english).trim() : "";
            const same = en.length > 0 && squash(en) === squash(src);
            const done = { busy: false, text: same ? "" : en, error: !ok ? out : !en.length ? "The translation is empty. Try again." : same ? "The text was not translated. Try again." : "",
                           seconds: (Date.now() - t0) / 1000, model: Ai.label(Ai.model("translate")) };
            setTr(key, done);
            if (ok && done.text) { Os.mkpath(dir); Os.writeJson(trFile(key), done) }
        });
        setTr(key, Object.assign({}, translations[key], { job: job }));
    }
    function untranslate(key) {
        const t = translations[key];
        if (t && t.busy) Ai.cancel(t.job);
        setTr(key, { hidden: true });
    }

    function stop(key) {
        Ai.cancel(jobId);
        if (insights[key] && insights[key].busy) patch(key, { busy: false });
    }
    function stopFinding(key) {
        Ai.cancel(actionsJob);
        if (insights[key] && insights[key].actionsBusy) { const o = Object.assign({}, insights[key]); delete o.actionsBusy; delete o.events; delete o.tasks; set(key, o) }
    }
    function stopDrafts(key) {
        Ai.cancel(draftJob);
        if (insights[key] && insights[key].drafting) patch(key, { drafting: false });
    }
    function forget(key) { set(key, undefined); Os.write(fileOf(key), "") }

    function stopDigest() {
        Ai.cancel(digestJob);
        if (digest && digest.busy) digest = { offer: true, sig: digest.sig, count: digest.count };
    }

    // which calendar a date found in mail goes into: the one picked last (Store), else the default
    property string calName: Store.value("organizer/aiCalendar", "")
    readonly property string calNow: (cal.calendars.find(c => c.name === calName) || cal.defaultCal || { name: "" }).name
    function pickCal(name) { calName = name; Store.setValue("organizer/aiCalendar", name) }

    // a date found in mail → the calendar; a task → the task list
    function addEvent(e, key, cb) {
        const s = new Date(e.date + "T" + (e.start && /^\d\d?:\d\d$/.test(e.start) ? e.start : "09:00") + ":00");
        const allDay = !!e.allDay || !e.start;
        const end = e.end && /^\d\d?:\d\d$/.test(e.end) ? e.end : Qt.formatTime(new Date(s.getTime() + 3600000), "HH:mm");
        ai.cal.addEvent({ title: e.title, date: s, allDay: allDay, startTime: Qt.formatTime(s, "HH:mm"), endTime: end, location: e.location || "",
                         calendar: calNow }, (ok) => {
            if (ok) dismiss(key + "|event|" + e.title);
            app.notify(ok ? "added to " + (calNow || "the calendar") : ai.cal.error, ok ? "done" : "warn");
            if (cb) cb(ok);
        });
    }
    function addTask(t, key) {
        ai.cal.addTask(t.title + (t.due ? " " + t.due : ""), { description: app.message ? "from mail: " + app.message.subject : "" }, (ok) => {
            if (ok) dismiss(key + "|task|" + t.title);
            app.notify(ok ? "added to the tasks" : ai.cal.error, ok ? "done" : "warn");
        });
    }

    // ── since this morning: today's inbox in three kinds of line. A new list only offers it (or shows
    // what was read before for the same mail); the model reads when the chip is pressed.
    // `fresh`: read again even if this mail was read before (the ↻ on the box)
    function requestDigest(items, run, fresh) {
        if (!Ai.can["mail.digest"]) { digest = null; return; }
        const d0 = new Date(); d0.setHours(0, 0, 0, 0);
        const todays = items.filter(x => new Date(x.date) >= d0 && !x.mine).slice(0, 25);
        if (!todays.length) { digest = null; return; }
        const sig = todays.map(x => x.uid).join(",");
        if (digest && digest.sig === sig && !(run && (digest.offer || fresh))) return;
        if (digest && digest.busy) return;
        const cached = fresh ? null : Os.readJson(dir + "/digest.json");
        if (cached && cached.sig === sig) { digest = cached; return; }
        if (!run) { digest = { offer: true, sig: sig, count: todays.length }; return; }
        const lines = todays.map((x, i) => "[" + (i + 1) + "] from " + (x.from || x.fromAddr) + " at " + Qt.formatTime(new Date(x.date), "HH:mm")
                                          + " · " + (x.subject || "") + " · " + plain(x.snippet).slice(0, 300));
        const schema = { type: "object", properties: { items: { type: "array", items: { type: "object", properties: {
            kind: { type: "string", enum: ["reply", "event", "know"] }, n: { type: "integer" }, text: { type: "string" },
            date: { type: "string" }, start: { type: "string" }, title: { type: "string" } }, required: ["kind", "n", "text"] } } }, required: ["items"] };
        const sys = "Today is " + today() + ". From the user's mail that came in today, pick at most three lines worth knowing: "
            + "'reply' for one that waits for the user's answer, 'event' for one with a date to put in the calendar (date YYYY-MM-DD, start HH:MM, title), "
            + "'know' for news the user should simply know. text is at most eight words, starting with what it is about. n is the message number. "
            + "Skip newsletters and adverts. JSON only.";
        digest = { busy: true, sig: sig, count: todays.length };
        const t0 = Date.now();
        ai.digestJob = Ai.chat([{ role: "system", content: sys }, { role: "user", content: lines.join("\n") }],
                               { format: schema, label: "reading " + todays.length + " messages", temperature: 0.2 }, null, (ok, text) => {
            const o = ok ? Ai.parse(text) : null;
            if (!o) { digest = { busy: false, sig: sig, count: todays.length, items: [], error: ok ? "" : text }; return; }
            const out = Array.prototype.slice.call(o.items || []).filter(x => x.n >= 1 && x.n <= todays.length).slice(0, 3).map(x => Object.assign({}, x, { item: todays[x.n - 1] }));
            digest = { busy: false, sig: sig, count: todays.length, items: out, seconds: (Date.now() - t0) / 1000 };
            Os.mkpath(dir);
            Os.writeJson(dir + "/digest.json", digest);
        });
    }
}
