import QtQuick
import QtQuick.Window
import Shade
import ShadeOrganizer

// shade organizer: mail, the calendar and tasks on one page. Left: the month, the mail folders,
// the calendars and task lists. Middle: the mail (list and the message open) or the calendar (a
// day, week, month or the year). Right:
// the next seven days and the tasks. Mail through Herald's accounts (IMAP / SMTP), the calendar
// and tasks through chroncal, which syncs them.
Window {
    id: win
    width: Store.number("organizer/width", 1600)
    height: Store.number("organizer/height", 960)
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    color: Theme.windowTint
    title: (view === "calendar" ? calTitle() : folderName) + " — Organizer"

    // mail · calendar (older settings said inbox · week)
    property string view: Store.value("organizer/view", "mail") === "week" || Store.value("organizer/view", "mail") === "calendar" ? "calendar" : "mail"
    property string calMode: Store.value("organizer/calMode", "week")    // day · week · month · year
    function toggleView() { view = view === "mail" ? "calendar" : "mail" }
    readonly property bool wide: width >= Theme.px(1320)
    readonly property bool medium: width >= Theme.px(1040)

    // ── mail state
    property var accounts: []
    property string acct: ""                        // an account's id, or "*": every inbox
    property var folders: ({})                      // acct → [{path, name, role, unread, total}]
    property string folder: "INBOX"
    readonly property var folderInfo: (folders[acct] || []).find(f => f.path === folder) || ({ name: "Inbox", role: "inbox" })
    readonly property string folderName: acct === "*" ? "all inboxes" : folderInfo.name || folder
    property var unread: ({})                       // acct → count
    property var items: []
    property int total: 0
    property bool listing: false
    property string chip: "all"                     // all · unread · starred · invite
    property string query: ""
    property var openItem: null                     // the list's row: a conversation
    property var thread: []                         // its messages, oldest first
    property var bodies: ({})                       // keyOf(message) → the message read
    property var expanded: ({})                     // keyOf(message) → open in the reader
    property var message: null                      // the newest message read: what R, F, a task answer
    property bool drafting: false                   // a new message fills the reading pane
    property var addedEvents: ({})                  // invite uid → true, this session
    property string fromName: Store.value("organizer/fromName", "")
    property string taskList: ""                    // a calendar's name: the tasks show only that list

    readonly property var acctInfo: accounts.find(a => a.id === acct) || accounts[0] || null
    function acctOf(id) { return accounts.find(a => a.id === id) || { name: id, email: "" } }

    function loadAccounts() {
        Mail.call("accounts", {}, function (ok, data) {
            if (!ok) { mailError = data; return; }
            mailError = "";
            win.accounts = data;
            if (!data.length) return;
            const saved = Store.value("organizer/acct", "");
            win.acct = saved === "*" && data.length > 1 ? "*" : data.find(a => a.id === saved) ? saved : data[0].id;
            for (const a of data) loadFolders(a.id);
            loadList();
            poll();
            pendingOpen();
        });
    }
    property string mailError: ""
    function loadFolders(id) {
        Mail.call("folders", { acct: id }, function (ok, data) {
            if (!ok) return;
            const f = Object.assign({}, win.folders);
            f[id] = data;
            win.folders = f;
            const inbox = data.find(x => x.role === "inbox");
            if (inbox && inbox.unread !== undefined) { const u = Object.assign({}, win.unread); u[id] = inbox.unread; win.unread = u; }
        });
    }
    function pick(id, path) {
        acct = id;
        folder = path || "INBOX";
        Store.setValue("organizer/acct", id);
        chip = "all";
        closeThread();
        if (view !== "mail") view = "mail";
        loadList();
    }
    function pickRole(role) {
        if (acct === "*") { if (role === "inbox") return pick("*", "INBOX"); acct = accounts[0].id; }
        const f = (folders[acct] || []).find(x => x.role === role);
        if (f) pick(acct, f.path);
        else if (role === "starred") { pick(acct, "INBOX"); chip = "starred"; loadList(); }
    }
    // The lists come from the helper's local copy (instant); a folder not copied yet comes from the
    // server. quiet: the same list again because its folder changed (as many rows, the scroll kept).
    signal refreshing()
    property int listGen: 0
    function loadList(more, quiet) {
        if (!acct.length) return;
        const gen = ++listGen;
        if (quiet) refreshing();
        else if (!more) { items = []; total = 0 }      // never the last folder's messages under this one's name
        listing = !quiet;
        Mail.call("list", { acct: acct, folder: folder, offset: more ? items.length : 0, limit: quiet ? Math.max(60, items.length) : 60,
                            filter: chip === "all" ? "" : chip, query: query },
                  function (ok, data) {
                      if (gen !== win.listGen) return;
                      win.listing = false;
                      if (!ok) { toast.show(data, "warn"); return; }
                      win.items = more ? win.items.concat(data.items) : data.items;
                      win.total = data.total;
                      if (!more && !win.openItem && !win.drafting && win.items.length && win.medium) win.read(win.items[0], false);
                  });
    }
    // ── a conversation open: its messages from the copy, the newest and the unread ones read
    function keyOf(x) { return x.acct + "/" + x.folder + "/" + x.uid }
    function sameThread(a, b) { return !!a && !!b && a.acct === b.acct && (a.thread && b.thread ? a.thread === b.thread : a.uid === b.uid && a.folder === b.folder) }
    function isOpen(x) { return sameThread(openItem, x) }
    function threadPeople(list) {
        const out = [];
        for (const x of list) { const n = x.mine ? "me" : (x.from || "").split(" ")[0].replace(/["']/g, ""); if (n && out.indexOf(n) < 0) out.push(n) }
        return out;
    }
    property int threadGen: 0
    function read(item, markSeen) {
        if (drafting) { reader.newDraft.keep(); drafting = false }
        const same = sameThread(openItem, item);
        openItem = item;
        if (!same) { thread = [item]; bodies = {}; expanded = {}; message = null }
        const gen = ++threadGen;
        const opened = (list) => {
            const ex = Object.assign({}, expanded);
            // every message open (a closed one opens again only if it was closed in this conversation)
            if (!same || !Object.keys(ex).length) list.forEach(x => ex[keyOf(x)] = true);
            else list.forEach(x => { if (ex[keyOf(x)] === undefined) ex[keyOf(x)] = true });
            expanded = ex;
            for (const x of list) if (ex[keyOf(x)]) load(x, markSeen);
            if (markSeen !== false && !item.seen) {
                patch(item, { seen: true });
                const u = Object.assign({}, unread); u[item.acct] = Math.max(0, (u[item.acct] || 1) - 1); unread = u;
            }
        };
        Mail.call("thread", { acct: item.acct, thread: item.thread || "", folder: item.folder, uid: item.uid }, function (ok, d) {
            if (gen !== win.threadGen) return;
            const list = ok && d.items.length ? d.items : [item];
            // known now: the conversation it's in (opened by UID alone, the list's row had none)
            if (!win.openItem.thread && list.length && list[0].thread) win.openItem = Object.assign({}, list.find(x => x.uid === item.uid && x.folder === item.folder) || list[list.length - 1], { seen: item.seen });
            // the same messages again (a refresh): leave the reader as it is
            // (the row it was opened from is only a stand-in until then)
            if (list.map(keyOf).join() !== win.thread.map(keyOf).join() || win.thread.some(x => !x.date)) win.thread = list;
            opened(list);
        });
    }
    function refreshThread() { if (openItem) read(openItem, false) }
    Timer { id: threadRefresh; interval: 600; onTriggered: win.refreshThread() }
    function closeThread() { openItem = null; thread = []; bodies = {}; expanded = {}; message = null }
    function toggle(x) {
        const k = keyOf(x), ex = Object.assign({}, expanded);
        ex[k] = !ex[k];
        expanded = ex;
        if (ex[k]) load(x, true);
    }
    // one message's text (once; the answer for a conversation since closed is dropped)
    function load(x, markSeen) {
        const k = keyOf(x), gen = threadGen;
        if (bodies[k]) return;
        Mail.call("read", { acct: x.acct, folder: x.folder, uid: x.uid, markSeen: markSeen !== false, remote: remoteFor(x.fromAddr) },
                  function (ok, data) {
                      if (gen !== win.threadGen && !sameThread(win.openItem, x)) return;
                      if (!ok) { toast.show(data, "warn"); return; }
                      const b = Object.assign({}, win.bodies); b[k] = data; win.bodies = b;
                      if (!win.message || new Date(data.date) >= new Date(win.message.date)) win.message = data;
                  });
    }
    // pictures from the web: per sender, once allowed
    function remoteFor(addr) { return (Store.list("organizer/remoteOk") || []).indexOf((addr || "").toLowerCase()) >= 0 }
    function allowRemote(addr) {
        addr = (addr || "").toLowerCase();
        Store.pushRecent("organizer/remoteOk", addr, 500);
        const b = Object.assign({}, bodies);
        const again = thread.filter(x => (x.fromAddr || "").toLowerCase() === addr && b[keyOf(x)]);
        for (const x of again) delete b[keyOf(x)];
        bodies = b;
        for (const x of again) load(x, false);
    }
    function patch(item, change) {
        items = items.map(x => sameThread(x, item) ? Object.assign({}, x, change) : x);
        if (sameThread(openItem, item)) openItem = Object.assign({}, openItem, change);
    }
    function nextAfter(item) {
        const i = items.findIndex(x => sameThread(x, item));
        return items[i + 1] || items[i - 1] || null;
    }
    // archive · trash · junk · inbox (moves) and seen / flagged (flags): the whole conversation
    // as it is in this folder (a star goes on its newest message, as Gmail's does)
    function act(kind, item) {
        item = item || openItem;
        if (!item) return;
        const uids = item.uids && item.uids.length ? item.uids : [item.uid];
        if (kind === "seen" || kind === "flagged") {
            const on = !item[kind];
            patch(item, kind === "seen" ? { seen: on } : { flagged: on });
            Mail.call("flag", { acct: item.acct, folder: item.folder, uids: kind === "flagged" && on ? [item.uid] : uids, flag: kind, on: on },
                      (ok, d) => { if (!ok) toast.show(d, "warn") });
            if (kind === "seen" && !on && isOpen(item)) closeThread();
            return;
        }
        const next = nextAfter(item);
        items = items.filter(x => !sameThread(x, item));
        if (isOpen(item)) { closeThread(); if (next) read(next) }
        const done = (ok, d) => {
            if (!ok) { toast.show(d, "warn"); loadList(); return; }
            toast.show(kind === "delete" ? (d.gone ? "deleted" : "moved to the trash") : "moved to " + (kind === "move" ? d.to : kind), "done");
            loadFolders(item.acct);
        };
        if (kind === "delete") Mail.call("delete", { acct: item.acct, folder: item.folder, uids: uids }, done);
        else Mail.call("move", { acct: item.acct, folder: item.folder, uids: uids, to: kind }, done);
    }
    function poll() {
        Mail.call("poll", {}, function (ok, d) {
            if (!ok) return;
            const u = {};
            for (const c of d.counts) u[c.acct] = c.unread;
            win.unread = u;
            if (d.new.length) {
                const n = d.new[0];
                Os.detach(["notify-send", "-a", "Organizer", "-i", "mail-unread", d.new.length > 1 ? d.new.length + " new messages" : n.from, n.subject]);
                win.pendingOpen();
            }
        });
    }
    Timer { interval: 60000; running: Mail.ready; repeat: true; onTriggered: win.poll() }
    Timer { id: refresh; interval: 400; onTriggered: if (!win.listing) win.loadList(false, true) }
    Timer { id: folderCounts; interval: 1500; onTriggered: win.accounts.forEach(a => win.loadFolders(a.id)) }
    property var mirror: ({})                   // acct → {done, total, left}: the download of the copy
    Connections {
        target: Mail
        function onEvent(name, data) {
            if (name === "ready") win.loadAccounts();
            else if (name === "sent") toast.show("sent: " + (data.subject || ""), "done");
            else if (name === "error") toast.show(data.message, "warn");
            else if (name === "changed") {
                // the folder on screen changed in the copy (new mail, read elsewhere…): show it, once
                // the burst is over
                if (data.folder === win.folder && (win.acct === data.acct || win.acct === "*") && !win.query.length) refresh.restart();
                // a reply sent, a message come in: the conversation open shows it
                if (win.openItem && win.openItem.acct === data.acct && !win.drafting) threadRefresh.restart();
                if (data.folder === "INBOX") folderCounts.restart();
            }
            else if (name === "mirror") { const m = Object.assign({}, win.mirror); m[data.acct] = data; win.mirror = m }
        }
    }

    // ── calendar state
    Calendar { id: cal }
    // local AI (Settings → Local AI → Organizer): summaries, dates and tasks found, reply drafts, the morning's digest
    MailAi { id: mailAi; app: win; cal: cal }
    readonly property alias mailAi: mailAi
    function aiThread() { if (openItem && thread.length && !drafting) mailAi.request(reader.openKey, thread, bodies) }
    onThreadChanged: Qt.callLater(aiThread)
    onBodiesChanged: Qt.callLater(aiThread)
    onItemsChanged: if ((acct === "*" || folderInfo.role === "inbox") && chip === "all" && !query.length) Qt.callLater(() => mailAi.requestDigest(items))
    Connections { target: Ai; function onConfigChanged() { win.aiThread() } }
    property date today: new Date()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: win.today = new Date() }
    property date selected: new Date()
    readonly property date weekStart: mondayOf(selected)
    function mondayOf(d) { const x = new Date(d.getFullYear(), d.getMonth(), d.getDate()); x.setDate(x.getDate() - (x.getDay() + 6) % 7); return x }
    function weekNumber(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        return Math.ceil(((t - new Date(Date.UTC(t.getUTCFullYear(), 0, 1))) / 86400000 + 1) / 7);
    }
    function showDay(d) {
        selected = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        loadShown();
    }
    // the events of what the calendar shows (the whole year in the year view)
    function loadShown() {
        const s = selected;
        if (calMode === "year") cal.ensure(new Date(s.getFullYear(), 0, 1), new Date(s.getFullYear() + 1, 0, 1));
        else if (calMode === "month") cal.ensure(new Date(s.getFullYear(), s.getMonth(), -7), new Date(s.getFullYear(), s.getMonth() + 1, 14));
        else cal.ensure(new Date(weekStart.getTime() - 7 * 86400000), new Date(weekStart.getTime() + 14 * 86400000));
    }
    function setCalMode(m) {
        calMode = m;
        view = "calendar";
        loadShown();
    }
    // back or on by one day / week / month / year
    function calStep(n) {
        const s = selected;
        if (calMode === "day") showDay(new Date(s.getFullYear(), s.getMonth(), s.getDate() + n));
        else if (calMode === "week") showDay(new Date(s.getFullYear(), s.getMonth(), s.getDate() + 7 * n));
        else if (calMode === "month") showDay(new Date(s.getFullYear(), s.getMonth() + n, Math.min(s.getDate(), 28)));
        else showDay(new Date(s.getFullYear() + n, s.getMonth(), Math.min(s.getDate(), 28)));
    }
    function calTitle() {
        const s = selected;
        if (calMode === "day") return Qt.formatDate(s, "dddd d MMMM yyyy");
        if (calMode === "month") return Qt.formatDate(s, "MMMM yyyy");
        if (calMode === "year") return String(s.getFullYear());
        const e = new Date(weekStart.getFullYear(), weekStart.getMonth(), weekStart.getDate() + 6);
        return Qt.formatDate(weekStart, "d MMM") + " – " + Qt.formatDate(e, "d MMM yyyy") + " · week " + weekNumber(weekStart);
    }
    function sameDay(a, b) { return a && b && a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate() }
    function hm(d) { return Qt.formatTime(d, "HH:mm") }

    // ── writing: in the reading pane, a new message in the whole of it, a reply under the conversation
    function compose(o) {
        o = o || {};
        if (o.inReplyTo) { reader.replyBox.begin(message, "reply"); return }
        drafting = true;
        reader.newDraft.start(o);
    }
    function notify(m, k) { toast.show(m, k || "warn") }
    function reply(all) { if (message && !drafting) reader.replyBox.begin(message, all ? "all" : "reply") }
    function forward() { if (message && !drafting) reader.replyBox.begin(message, "forward") }
    // sent: the folders that show it change; the conversation gets the copy when Sent is in step
    function sentFrom(f) {
        if (folderInfo.role === "sent" || folderInfo.role === "drafts") loadList();
        Mail.call("poll", {}, () => {});
    }
    function taskFromMail() {
        if (!message) return;
        cal.addTask(message.subject.replace(/^(re|fwd?):\s*/i, ""), { description: "from mail: " + message.subject + " · " + (message.from[0] ? message.from[0].addr : "") },
                    (ok) => toast.show(ok ? "added to the tasks" : cal.error, ok ? "done" : "warn"));
    }
    function addInvite(m) {
        const inv = (m || message) && (m || message).invite;
        if (!inv) return;
        const done = (ok) => {
            if (ok) { const a = Object.assign({}, addedEvents); a[inv.uid || inv.title] = true; addedEvents = a; toast.show("added to the calendar", "done") }
            else toast.show(cal.error, "warn");
        };
        if (inv.file) cal.importInvite(inv.file, cal.defaultCal ? cal.defaultCal.name : "", done);
        else {
            const s = new Date(inv.start), e = inv.end ? new Date(inv.end) : new Date(s.getTime() + 3600000);
            cal.addEvent({ title: inv.title, date: s, allDay: inv.allday, startTime: hm(s), endTime: hm(e), location: inv.location }, done);
        }
    }

    Component.onCompleted: {
        if (Mail.ready) loadAccounts();
        loadShown();
    }
    // what it was started (or, already running, asked) for: {view: mail|calendar, message: "acct:uid",
    // target: a mailto: link, an .ics file or a webcal:// link}
    property var wanted: null                    // a message to open once its account is known
    function handle(o) {
        if (o.view === "mail" || o.view === "calendar") view = o.view;
        const t = o.target || "";
        if (t.startsWith("mailto:")) {
            const u = t.slice(7), q = u.indexOf("?");
            const to = decodeURIComponent(q >= 0 ? u.slice(0, q) : u).split(",").filter(x => x.length);
            const params = {};
            if (q >= 0) for (const kv of u.slice(q + 1).split("&")) { const i = kv.indexOf("="); params[kv.slice(0, i).toLowerCase()] = decodeURIComponent(kv.slice(i + 1).replace(/\+/g, " ")) }
            Qt.callLater(() => win.compose({ to: to, cc: params.cc ? params.cc.split(",") : [], subject: params.subject || "", body: params.body || "" }));
        } else if (/^webcals?:\/\//.test(t)) {
            // chroncal has no feed subscriptions: fetch it once and add what's in it
            view = "calendar";
            const file = Os.cacheDir("shade-organizer") + "/webcal.ics";
            Os.run(["curl", "-fsSL", "-o", file, "https://" + t.replace(/^webcals?:\/\//, "")], function (code) {
                if (code !== 0) { toast.show("Could not fetch the calendar", "warn"); return; }
                cal.importInvite(file, cal.defaultCal ? cal.defaultCal.name : "", (ok) => toast.show(ok ? "its events are in the calendar" : cal.error, ok ? "done" : "warn"));
            }, "", 60000);
        } else if (/\.(ics|ical|ifb|icalendar)$/i.test(t)) {
            view = "calendar";
            cal.importInvite(t.replace(/^file:\/\//, ""), cal.defaultCal ? cal.defaultCal.name : "",
                             (ok) => toast.show(ok ? "added to the calendar" : cal.error, ok ? "done" : "warn"));
        }
        if (o.message) { view = "mail"; wanted = o.message; pendingOpen(); }
        raiseWin();
    }
    // the message asked for: in the inbox of its account (the desk's mail widget lists inboxes)
    function pendingOpen() {
        if (!wanted || !accounts.length) return;
        // "acct:uid", or "acct:uid@folder" (the local AI's sources, from any folder)
        const at = wanted.indexOf("@", wanted.lastIndexOf(":"));
        const where = at > 0 ? wanted.slice(at + 1) : "INBOX";
        const w = at > 0 ? wanted.slice(0, at) : wanted;
        const i = w.lastIndexOf(":");
        const id = w.slice(0, i), uid = parseInt(w.slice(i + 1));
        wanted = null;
        if (!accounts.find(a => a.id === id)) { toast.show("no account " + id, "warn"); return; }
        if (acct !== id || folder !== where || chip !== "all" || query.length) pick(id, where);
        const known = items.find(x => x.acct === id && (x.uid === uid || (x.uids || []).indexOf(uid) >= 0));
        const item = { acct: id, folder: where, uid: uid, seen: false };
        read(known || item, true);
    }
    function raiseWin() { if (visibility === Window.Minimized) showNormal(); raise(); requestActivate() }
    onClosing: {
        Store.setValue("organizer/width", width);
        Store.setValue("organizer/height", height);
        Store.setValue("organizer/view", view);
        Store.setValue("organizer/calMode", calMode);
    }

    // ── keys
    Shortcut { sequences: Keymap.create; onActivated: win.compose() }
    Shortcut { sequence: "Ctrl+Shift+E"; onActivated: eventEdit.create(win.selected) }
    Shortcut { sequence: "Ctrl+T"; onActivated: agenda.focusTask() }
    Shortcut { sequences: Keymap.find; onActivated: search.input.forceActiveFocus() }
    // mail ⇄ calendar
    Shortcut { sequences: Keymap.view(1); onActivated: win.view = "mail" }
    Shortcut { sequences: Keymap.view(2); onActivated: win.view = "calendar" }
    Shortcut { sequences: [...Keymap.nextView, ...Keymap.previousView]; onActivated: win.toggleView() }
    // the calendar's views
    Shortcut { sequence: "D"; enabled: win.view === "calendar"; onActivated: win.setCalMode("day") }
    Shortcut { sequence: "W"; enabled: win.view === "calendar"; onActivated: win.setCalMode("week") }
    Shortcut { sequence: "M"; enabled: win.view === "calendar"; onActivated: win.setCalMode("month") }
    Shortcut { sequence: "Y"; enabled: win.view === "calendar"; onActivated: win.setCalMode("year") }
    Shortcut { sequences: Keymap.reload; onActivated: { win.loadList(); cal.reload(); win.poll() } }
    Shortcut { sequence: "R"; enabled: win.view === "mail" && !!win.message && !win.drafting; onActivated: win.reply(false) }
    Shortcut { sequence: "Shift+R"; enabled: win.view === "mail" && !!win.message && !win.drafting; onActivated: win.reply(true) }
    Shortcut { sequence: "F"; enabled: win.view === "mail" && !!win.message && !win.drafting; onActivated: win.forward() }
    Shortcut { sequence: "E"; enabled: win.view === "mail" && !!win.openItem; onActivated: win.act("archive") }
    Shortcut { sequences: Keymap.remove; enabled: win.view === "mail" && !!win.openItem; onActivated: win.act("delete") }
    Shortcut { sequence: "S"; enabled: win.view === "mail" && !!win.openItem; onActivated: win.act("flagged") }
    Shortcut { sequence: "U"; enabled: win.view === "mail" && !!win.openItem; onActivated: win.act("seen") }
    Shortcut { sequences: ["J", "Down"]; enabled: win.view === "mail"; onActivated: mailList.step(1) }
    Shortcut { sequences: ["K", "Up"]; enabled: win.view === "mail"; onActivated: mailList.step(-1) }
    Shortcut { sequences: ["Left", "H"]; enabled: win.view === "calendar"; onActivated: win.calStep(-1) }
    Shortcut { sequences: ["Right", "L"]; enabled: win.view === "calendar"; onActivated: win.calStep(1) }
    Shortcut { sequence: "T"; enabled: win.view === "calendar"; onActivated: win.showDay(new Date()) }

    AppKeys { anchors.fill: parent }

    Item {
        id: root
        anchors.fill: parent
        anchors.leftMargin: Theme.padX
        anchors.rightMargin: Theme.padX
        anchors.bottomMargin: Theme.padY

        // ── the line on top: who, search, inbox / week, new mail / event / task
        Item {
            id: bar
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.controlSm + Theme.px(4)
            Txt {
                id: who
                visible: win.wide
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(250)
                elide: Text.ElideRight
                text: (win.acct === "*" ? "all accounts" : win.acctInfo ? win.acctInfo.email || win.acctInfo.name : (win.mailError || "mail"))
                      + " · week " + win.weekNumber(win.view === "calendar" ? win.weekStart : win.today)
                color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
            }
            Field {
                id: search
                anchors.left: who.visible ? who.right : parent.left
                anchors.leftMargin: who.visible ? Theme.s3 : 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(Theme.px(440), parent.width - tools.width - (who.visible ? who.width : 0) - Theme.s4 * 2)
                height: Theme.controlSm
                icon: "magnifying-glass"
                placeholder: "Search"
                onAccepted: { win.query = text.trim(); win.view = "mail"; win.closeThread(); win.loadList() }
                onEscaped: { text = ""; if (win.query.length) { win.query = ""; win.loadList() } }
                input.onTextChanged: if (!text.length && win.query.length) { win.query = ""; win.loadList() }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                // mail ⇄ calendar: the icons alone (Ctrl+1 · Ctrl+2, Ctrl+Tab flips)
                Seg {
                    height: Theme.controlSm
                    iconsOnly: true
                    model: [{ text: "mail (Ctrl+1)", icon: "envelope-simple" }, { text: "calendar (Ctrl+2)", icon: "calendar-blank" }]
                    currentIndex: win.view === "calendar" ? 1 : 0
                    onActivated: (i) => win.view = i ? "calendar" : "mail"
                }
                Item { width: Theme.s2; height: 1 }
                Button { compact: true; icon: "plus"; text: "mail"; tip: "write (Ctrl+N)"; enabled: win.accounts.length > 0; onClicked: win.compose() }
                Button { compact: true; icon: "plus"; text: "event"; tip: "new event (Ctrl+Shift+E)"; enabled: cal.available; onClicked: eventEdit.create(win.selected) }
                Button { compact: true; icon: "plus"; text: "task"; tip: "new task (Ctrl+T)"; enabled: cal.available; onClicked: agenda.focusTask() }
            }
        }

        Sidebar {
            id: side
            visible: win.medium
            app: win
            cal: cal
            width: Theme.px(232)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.bottom: parent.bottom
        }

        Item {
            id: middle
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.left: side.visible ? side.right : parent.left
            anchors.leftMargin: side.visible ? Theme.s4 : 0
            anchors.right: agenda.visible ? agenda.left : parent.right
            anchors.rightMargin: agenda.visible ? Theme.s4 : 0
            anchors.bottom: parent.bottom

            Item {
                anchors.fill: parent
                visible: win.view === "mail"
                MailList {
                    id: mailList
                    app: win
                    width: reader.visible ? Math.max(Theme.px(300), Math.min(Theme.px(400), parent.width * 0.42)) : parent.width
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
                Reader {
                    id: reader
                    visible: parent.width >= Theme.px(640) || !!win.openItem || win.drafting
                    app: win
                    cal: cal
                    anchors.left: parent.width >= Theme.px(640) ? mailList.right : parent.left
                    anchors.leftMargin: parent.width >= Theme.px(640) ? Theme.s3 : 0
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
            }
            CalView {
                anchors.fill: parent
                visible: win.view === "calendar"
                app: win
                cal: cal
                onOpenEvent: (ev) => eventEdit.edit(ev)
                onNewEvent: (d, h) => eventEdit.create(d, h)
            }
            Toast { id: toast }
        }

        Agenda {
            id: agenda
            visible: win.wide
            app: win
            cal: cal
            width: Theme.px(300)
            anchors.top: bar.bottom
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            onOpenEvent: (ev) => eventEdit.edit(ev)
        }
    }

    EventEdit { id: eventEdit; app: win; cal: cal; parent: root; onMessage: (m, k) => toast.show(m, k) }
    Connections { target: cal; function onErrorChanged() { if (cal.error.length) toast.show(cal.error, "warn") } }
}
