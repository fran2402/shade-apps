import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// Writing, in the reading pane (never over it). Two shapes of one thing:
//  · "new": the whole pane is the message being written: from, to / cc / bcc with the addresses you
//    write to most suggested, subject, the text, attachments, send now or later. Closed with
//    something written, it's kept in drafts.
//  · "reply": a field under the conversation. Type into it and it opens into a reply to the newest
//    message; reply · all · forward switch who it goes to. The quoted text rides along unseen
//    (••• puts it in the text to edit).
// The text: **bold**, _italic_, [links](…), - lists and > quotes become formatting.
Item {
    id: cp
    required property var app
    property string mode: "new"             // new · reply
    signal closed()

    property string acct: ""
    property var to: []
    property var cc: []
    property var bcc: []
    property bool showCc: false
    property bool showBcc: false
    property var files: []
    property var extra: ({})                // inReplyTo, references, replyTo
    property var draftUid: null
    property bool sending: false
    property string kind: "reply"           // reply · all · forward (reply mode)
    property string quote: ""               // what goes under the text when it's sent
    property bool editPeople: false         // reply mode: the address rows instead of the "to …" line
    property bool pinned: false             // reply mode: opened on purpose (R, a button), stays open while empty
    property var source: null               // the message replied to
    // local AI (Settings → Local AI → Reply drafts): replies to pick, and the picked one as ghost
    // text in the empty field (orchid) until Tab takes it; typing anything else drops it
    property var drafts: []                 // [{label, text}]
    property bool drafting: false           // the model is writing them (asked for by the chip)
    property bool canDraft: false           // none yet: the chip offers them
    signal wantsDrafts()
    signal redoDrafts()                     // three new ones in place of those shown
    signal stopDrafts()
    property string ghost: ""
    function useDraft(d) {
        if (!kindWas.length) answer(app.message, "reply");
        pinned = true;
        ghost = d.text;
        body.forceActiveFocus();
    }
    function takeGhost() { body.text = ghost; ghost = ""; body.cursorPosition = body.length }

    readonly property bool isNew: mode === "new"
    readonly property bool written: body.text.trim().length > 0 || files.length > 0
    readonly property bool open: isNew || pinned || written || body.activeFocus
    readonly property bool fullRows: isNew || editPeople || kind === "forward"
    readonly property real bodyHeight: isNew ? 0 : !open ? Theme.px(46)
        : Math.max(Theme.px(120), Math.min(Theme.px(380), bodyFlick.contentHeight + Theme.px(12)))
    implicitHeight: isNew ? 0 : top.height + (top.height ? Theme.s2 : 0) + aiRow.height + (aiRow.height ? Theme.s2 : 0) + bodyHeight
                    + (open ? chips.height + foot.height + Theme.s2 : 0)

    function who(p) { return p ? (p.name ? p.name : p.addr) : "" }
    // whom a reply to m goes to: the sender, or for your own message whom it went to
    function replyName(m) {
        if (!m) return "";
        const me = (app.acctOf(m.acct).email || "").toLowerCase();
        const mine = m.from.length && m.from[0].addr.toLowerCase() === me;
        return who(mine ? m.to[0] : (m.replyTo.length ? m.replyTo : m.from)[0]);
    }
    function addr(p) { return p.name ? p.name + " <" + p.addr + ">" : p.addr }
    function short(a) { return a.replace(/\s*<.*>$/, "").replace(/^"|"$/g, "") || a }
    function defaultAcct(o) {
        return o.acct && o.acct !== "*" ? o.acct : (app.acct !== "*" && app.acct.length ? app.acct : (app.accounts[0] ? app.accounts[0].id : ""));
    }

    // a new message: {acct, to, cc, subject, body, draftUid}
    function start(o) {
        o = o || {};
        cp.acct = defaultAcct(o);
        cp.to = o.to || []; cp.cc = o.cc || []; cp.bcc = [];
        cp.showCc = cp.cc.length > 0; cp.showBcc = false;
        subject.text = o.subject || "";
        body.text = o.body || "";
        cp.files = []; cp.quote = "";
        cp.extra = { inReplyTo: o.inReplyTo || "", references: o.references || "", replyTo: o.replyTo || null };
        cp.draftUid = o.draftUid || null;
        Qt.callLater(() => { if (!cp.to.length) toField.input.forceActiveFocus(); else subject.text.length ? body.forceActiveFocus() : subject.forceActiveFocus() });
    }
    // reply mode: answer m (reply · all · forward), keeping what's written
    function answer(m, k) {
        if (!m) return;
        cp.source = m;
        cp.kind = k;
        cp.acct = m.acct;
        const me = (app.acctOf(m.acct).email || "").toLowerCase();
        const date = Qt.formatDateTime(new Date(m.date), "ddd d MMM yyyy, HH:mm");
        if (k === "forward") {
            cp.to = []; cp.cc = []; cp.bcc = [];
            subject.text = /^fwd?:/i.test(m.subject) ? m.subject : "Fwd: " + m.subject;
            cp.quote = "\n\n---------- Forwarded message ----------\nFrom: " + m.from.map(addr).join(", ")
                     + "\nDate: " + date + "\nSubject: " + m.subject + "\nTo: " + m.to.map(p => p.addr).join(", ") + "\n\n" + m.text;
            cp.extra = { inReplyTo: "", references: "", replyTo: null };
            cp.files = [];
            for (const a of m.attachments)
                Mail.call("attachment", { acct: m.acct, folder: m.folder, uid: m.uid, index: a.index },
                          (ok, d) => { if (ok && cp.source === m) cp.files = cp.files.concat([d.path]) });
        } else {
            const mine = m.from.length && m.from[0].addr.toLowerCase() === me;
            // answering your own message goes to whom it went to
            const base = mine ? m.to : (m.replyTo.length ? m.replyTo : m.from);
            cp.to = base.map(addr);
            cp.cc = k === "all" ? m.to.concat(m.cc).filter(p => p.addr.toLowerCase() !== me && !base.some(b => b.addr === p.addr)).map(addr) : [];
            subject.text = /^re:/i.test(m.subject) ? m.subject : "Re: " + m.subject;
            cp.quote = "\n\n" + date + ", " + who(m.from[0]) + " wrote:\n" + m.text.split("\n").map(l => "> " + l).join("\n");
            cp.extra = { inReplyTo: m.messageId, references: m.references, replyTo: { folder: m.folder, uid: m.uid } };
            if (cp.files.length && kindWas === "forward") cp.files = [];
        }
        kindWas = k;
        cp.showCc = cp.cc.length > 0;
        cp.bcc = [];
    }
    property string kindWas: ""
    // reply mode, from a key or a button: open, aimed at m, the caret in the text
    function begin(m, k) {
        answer(m, k);
        pinned = true;
        Qt.callLater(() => k === "forward" ? toField.input.forceActiveFocus() : body.forceActiveFocus());
    }
    function reset() {
        body.text = ""; subject.text = ""; cp.ghost = "";
        cp.files = []; cp.quote = ""; cp.draftUid = null;
        cp.pinned = false; cp.editPeople = false; cp.showBcc = false;
        cp.to = []; cp.cc = []; cp.bcc = [];
        cp.kindWas = "";
    }
    function fields() {
        commitTyped();
        const text = body.text + quote;
        return Object.assign({ acct: acct, to: to, cc: cc, bcc: bcc, subject: subject.text, text: text, html: htmlOf(text),
                               attachments: cp.files, fromName: app.fromName, draftUid: draftUid }, extra);
    }
    function send(at) {
        if (!isNew && !cp.to.length && kind !== "forward") answer(app.message, kind);
        const f = fields();
        if (!f.to.length && !f.cc.length && !f.bcc.length) { if (!isNew) editPeople = true; Qt.callLater(() => toField.input.forceActiveFocus()); return; }
        const bad = f.to.concat(f.cc, f.bcc).filter(a => !/[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+/.test(a));
        if (bad.length) { app.notify("not an address: " + bad.join(", ")); toField.input.forceActiveFocus(); return; }
        sending = true;
        const done = (msg) => {
            cp.sending = false;
            app.notify(msg, "done");
            reset();
            body.focus = false;
            cp.closed();
        };
        if (at) {
            Mail.call("sendLater", Object.assign({ at: at.toISOString() }, f), (ok, d) => {
                if (!ok) { cp.sending = false; app.notify(d); return; }
                done("will be sent " + Qt.formatDateTime(at, "ddd d MMM, HH:mm") + " (while the organizer runs)");
            });
            return;
        }
        Mail.call("send", f, (ok, d) => {
            if (!ok) { cp.sending = false; app.notify("not sent: " + d); return; }
            done("sent" + (f.subject ? ": " + f.subject : ""));
            app.sentFrom(f);
        });
    }
    // leaving it: something written goes to drafts
    function keep() {
        if (body.text.trim().length || (isNew && subject.text.trim().length)) {
            const f = fields();
            Mail.call("draft", f, (ok, d) => app.notify(ok ? "kept in drafts" : "not kept: " + d, ok ? "done" : "warn"));
        }
        reset();
    }
    function discard() { reset(); body.focus = false; closed() }

    // **bold**, _italic_, [text](url), - lists, > quotes → HTML; none of these: plain text only
    function htmlOf(t) {
        if (!/\*\*[^*]+\*\*|(^|\s)_[^_\n]+_(\s|$)|\[[^\]]+\]\([^)]+\)|^\s*[-*] /m.test(t)) return "";
        const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        const inline = s => esc(s).replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>").replace(/(^|\s)_([^_]+)_(?=\s|$|[.,;:!?])/g, "$1<i>$2</i>")
                                  .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, "<a href=\"$2\">$1</a>");
        let out = "", list = false, quoted = false;
        for (const line of t.split("\n")) {
            const li = line.match(/^\s*[-*] (.*)$/), q = line.match(/^> ?(.*)$/);
            if (!li && list) { out += "</ul>"; list = false; }
            if (!q && quoted) { out += "</blockquote>"; quoted = false; }
            if (li) { if (!list) { out += "<ul>"; list = true; } out += "<li>" + inline(li[1]) + "</li>"; }
            else if (q) { if (!quoted) { out += "<blockquote style=\"margin:0 0 0 .6em;padding-left:.6em;border-left:2px solid #999;color:#555\">"; quoted = true; } out += inline(q[1]) + "<br>"; }
            else out += (line.trim().length ? inline(line) : "") + "<br>";
        }
        if (list) out += "</ul>";
        if (quoted) out += "</blockquote>";
        return "<div style=\"font-family:sans-serif\">" + out + "</div>";
    }
    function wrap(a, b) {
        const s = body.selectionStart, e = body.selectionEnd;
        const sel = body.text.slice(s, e) || "text";
        body.remove(s, e);
        body.insert(s, a + sel + b);
        body.select(s + a.length, s + a.length + sel.length);
        body.forceActiveFocus();
    }
    function prefixLines(p) {
        const s = body.text.lastIndexOf("\n", body.selectionStart - 1) + 1;
        body.insert(s, p);
        body.forceActiveFocus();
    }
    function attach() {
        Os.run(["shade-files", "--choose", "open", "--multiple", "--title", "attach", "--accept", "attach"], function (code, out) {
            let r = {};
            try { r = JSON.parse(out); } catch (e) { return; }
            if (r.paths) cp.files = cp.files.concat(r.paths);
        }, "", 0);
    }
    // what's typed in an address field becomes an address when it's left
    function commitTyped() {
        for (const f of [[toField, "to"], [ccField, "cc"], [bccField, "bcc"]]) {
            const t = f[0].text.trim().replace(/[,;]$/, "");
            if (t.indexOf("@") > 0) { cp[f[1]] = cp[f[1]].concat([t]); f[0].text = ""; }
        }
    }

    Keys.onPressed: (e) => {
        if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { cp.send(); e.accepted = true }
        else if (e.key === Qt.Key_Escape && cp.ghost.length) { cp.ghost = ""; e.accepted = true }
        else if (e.key === Qt.Key_Escape && cp.drafting) { cp.stopDrafts(); e.accepted = true }
        else if (e.key === Qt.Key_Escape) {
            e.accepted = true;
            if (isNew) { keep(); closed() }
            else if (!written) discard();
            else body.focus = false;
        }
    }

    // ── on top: the heading (new), who it goes to, the subject
    Column {
        id: top
        width: parent.width
        spacing: Theme.s2
        height: cp.open ? implicitHeight : 0
        visible: cp.open

        Item {
            visible: cp.isNew
            width: parent.width
            height: Theme.px(36)
            Txt {
                anchors.verticalCenter: parent.verticalCenter
                text: subject.text.trim().length ? subject.text : "New message"
                width: parent.width - closeRow.width - Theme.s3
                elide: Text.ElideRight
                font.pixelSize: Theme.fsTitle + Theme.px(2); font.weight: Theme.wHeavy
            }
            Row {
                id: closeRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                IconButton { compact: true; icon: "trash"; tip: "discard"; onClicked: cp.discard() }
                IconButton { compact: true; icon: "x"; tip: "close (Esc) · kept in drafts"; onClicked: { cp.keep(); cp.closed() } }
            }
        }

        // reply: how it answers, and to whom in a line (a click on it edits the addresses)
        Item {
            visible: !cp.isNew
            width: parent.width
            height: Theme.px(30)
            Seg {
                id: kinds
                height: Theme.controlSm
                anchors.verticalCenter: parent.verticalCenter
                iconsOnly: cp.width < Theme.px(520)
                model: [{ text: "reply", icon: "arrow-bend-up-left" }, { text: "all", icon: "arrow-bend-double-up-left" }, { text: "forward", icon: "arrow-bend-up-right" }]
                currentIndex: ["reply", "all", "forward"].indexOf(cp.kind)
                onActivated: (i) => cp.answer(cp.source || cp.app.message, ["reply", "all", "forward"][i])
            }
            Txt {
                visible: !cp.fullRows
                anchors.left: kinds.right; anchors.leftMargin: Theme.s3
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "to " + (cp.to.map(cp.short).join(", ") || "…") + (cp.cc.length ? "  ·  cc " + cp.cc.map(cp.short).join(", ") : "")
                color: peopleM.containsMouse ? Theme.textPrimary : Theme.textMuted
                font.pixelSize: Theme.fsSmall
                MouseArea { id: peopleM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cp.editPeople = true }
            }
        }

        Item {
            visible: cp.isNew && cp.app.accounts.length > 1
            width: parent.width
            height: Theme.px(34)
            Txt { id: fromL; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(64); text: "from"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            Drop {
                anchors.left: fromL.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(Theme.px(320), parent.width - fromL.width)
                options: cp.app.accounts.map(a => ({ text: a.email || a.name, value: a.id }))
                current: (cp.app.acctOf(cp.acct).email || cp.app.acctOf(cp.acct).name || "")
                onPicked: (i, v) => cp.acct = v
            }
        }
        AddressRow {
            id: toField; visible: cp.fullRows; label: "to"; list: cp.to; onListEdited: (l) => cp.to = l
            Txt { visible: !cp.showCc; text: "Cc"; color: ccM.containsMouse ? Theme.primary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; topPadding: Theme.px(6)
                MouseArea { id: ccM; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { cp.showCc = true; ccField.input.forceActiveFocus() } } }
            Txt { visible: !cp.showBcc; text: "Bcc"; color: bccM.containsMouse ? Theme.primary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; topPadding: Theme.px(6)
                MouseArea { id: bccM; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { cp.showBcc = true; bccField.input.forceActiveFocus() } } }
        }
        AddressRow { id: ccField; visible: cp.fullRows && cp.showCc; label: "cc"; list: cp.cc; onListEdited: (l) => cp.cc = l }
        AddressRow { id: bccField; visible: cp.fullRows && cp.showBcc; label: "bcc"; list: cp.bcc; onListEdited: (l) => cp.bcc = l }
        Rectangle {
            visible: cp.isNew || cp.kind === "forward" || cp.editPeople
            width: parent.width; height: Theme.px(36); radius: Theme.rControl; color: Theme.inner
            border.width: subject.activeFocus ? Theme.px(2) : 0; border.color: Theme.primary
            Txt { id: sl; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(64); text: "subject"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            TextInput {
                id: subject
                anchors.left: sl.right; anchors.right: parent.right; anchors.rightMargin: Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.textPrimary; font.family: Theme.font; font.styleName: ""; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody
                selectionColor: Theme.soft(Theme.primary, 0.4); selectedTextColor: Theme.textPrimary; clip: true
                KeyNavigation.tab: body
            }
        }
    }

    // ── replies the model drafted: pick one, it waits in the field as ghost text
    Item {
        id: aiRow
        readonly property bool shown: !cp.isNew && (cp.drafts.length > 0 || cp.drafting || cp.canDraft) && !cp.written && cp.kind !== "forward"
        anchors.top: top.bottom
        anchors.topMargin: shown && top.height ? Theme.s2 : 0
        width: parent.width
        height: shown ? aiFlow.implicitHeight : 0
        visible: shown
        Flow {
            id: aiFlow
            width: parent.width - (aiNote.visible ? aiNote.implicitWidth + Theme.s3 : 0)
            spacing: Theme.px(6)
            AiChip { visible: cp.canDraft && !cp.drafting; icon: "note-pencil"; text: "draft replies"; compact: true; onAccepted: cp.wantsDrafts() }
            // being written: the three replies to come, as chips still empty
            AiPending { visible: cp.drafting; width: parent.width; esc: true; onStop: cp.stopDrafts() }
            Repeater {
                model: aiRow.shown && !cp.drafting ? cp.drafts : []
                AiChip { required property var modelData; icon: "sparkle"; text: modelData.label; compact: true; onAccepted: cp.useDraft(modelData) }
            }
            // none of them right: three others
            IconButton { visible: !cp.drafting && cp.drafts.length > 0; compact: true; icon: "arrows-clockwise"
                         onClicked: { cp.ghost = ""; cp.redoDrafts() } }
        }
        Row {
            id: aiNote
            anchors.right: parent.right
            y: Theme.px(6)
            spacing: Theme.px(4)
            visible: parent.width > Theme.px(520)
            Icon { name: "lock-simple"; size: Theme.px(11); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: cp.drafting ? "drafting replies on this machine" : "drafts stay here until you send"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // ── the text
    Rectangle {
        id: field
        anchors.top: aiRow.bottom
        anchors.topMargin: top.height || aiRow.height ? Theme.s2 : 0
        anchors.bottom: cp.isNew ? chips.top : undefined
        anchors.bottomMargin: cp.isNew ? Theme.s2 : 0
        height: cp.isNew ? undefined : cp.bodyHeight
        width: parent.width
        radius: Theme.rControl
        color: cp.open ? Qt.rgba(0, 0, 0, 0.15) : fieldM.containsMouse ? Theme.hoverBg : Theme.inner
        border.width: body.activeFocus ? Theme.px(2) : 1
        border.color: body.activeFocus ? Theme.primary : Theme.hair
        Behavior on color { ColorAnimation { duration: Theme.motionMs } }
        MouseArea { id: fieldM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.IBeamCursor; onClicked: body.forceActiveFocus() }
        Icon {
            visible: !cp.open
            x: Theme.s3; anchors.verticalCenter: parent.verticalCenter
            name: "arrow-bend-up-left"; size: Theme.px(15); color: Theme.textFaint
        }
        Flickable {
            id: bodyFlick
            anchors.fill: parent
            anchors.leftMargin: cp.open ? Theme.px(4) : Theme.px(30)
            anchors.rightMargin: Theme.px(4)
            anchors.topMargin: Theme.px(2)
            anchors.bottomMargin: Theme.px(2)
            // a drafted reply waiting in the field is a whole mail: room for it, not only for what's typed
            contentHeight: Math.max(body.implicitHeight, ghostCol.visible ? ghostCol.implicitHeight + body.topPadding + body.bottomPadding : 0)
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            C.TextArea.flickable: C.TextArea {
                id: body
                wrapMode: TextEdit.Wrap
                color: Theme.textPrimary
                selectionColor: Theme.soft(Theme.primary, 0.4)
                selectedTextColor: Theme.textPrimary
                font.family: Theme.font
                font.styleName: ""
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody + Theme.px(1)
                topPadding: cp.open ? Theme.s2 : Theme.px(12)
                placeholderText: cp.ghost.length ? "" : cp.isNew ? "Message"
                    : cp.kind === "forward" && cp.open ? "add a note…"
                    : "reply to " + (cp.replyName(cp.app.message) || "…") + (cp.open ? "" : "…")
                placeholderTextColor: Theme.textFaint
                background: null
                onActiveFocusChanged: if (activeFocus && !cp.isNew && !cp.kindWas.length) cp.answer(cp.app.message, "reply")
                onTextChanged: if (text.length && cp.ghost.length) cp.ghost = ""
                Keys.onTabPressed: (e) => { if (cp.ghost.length && !body.text.length) { cp.takeGhost(); e.accepted = true } else e.accepted = false }
                // the drafted reply, in the AI colour, where the text would start
                Column {
                    id: ghostCol
                    visible: cp.ghost.length > 0 && !body.text.length
                    x: body.leftPadding; y: body.topPadding
                    width: body.width - body.leftPadding - body.rightPadding
                    spacing: Theme.px(6)
                    Txt { width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: cp.ghost; color: Theme.ai
                          font.pixelSize: Theme.fsBody + Theme.px(1) }
                    Row { spacing: Theme.px(6)
                        KeyCaps { keys: ["tab"] }
                        Txt { text: "accept"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter } }
                }
            }
        }
    }

    Flow {
        id: chips
        visible: cp.open
        anchors.top: cp.isNew ? undefined : field.bottom
        anchors.topMargin: cp.files.length && !cp.isNew ? Theme.s2 : 0
        anchors.bottom: cp.isNew ? foot.top : undefined
        anchors.bottomMargin: cp.files.length && cp.isNew ? Theme.s2 : 0
        height: cp.files.length ? implicitHeight : 0
        width: parent.width
        spacing: Theme.px(6)
        Repeater {
            model: cp.files
            delegate: Rectangle {
                required property string modelData
                required property int index
                width: fl.implicitWidth + Theme.px(44); height: Theme.px(26); radius: Theme.px(13)
                color: Theme.inner; border.width: 1; border.color: Theme.hair
                Icon { id: fi; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: "paperclip"; size: Theme.px(12); color: Theme.textMuted }
                Txt { id: fl; anchors.left: fi.right; anchors.leftMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter
                    text: modelData.split("/").pop(); font.pixelSize: Theme.fsSmall }
                Icon { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: "x"; size: Theme.px(11); color: Theme.textFaint
                    MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(4); cursorShape: Qt.PointingHandCursor
                        onClicked: { const f = cp.files.slice(); f.splice(index, 1); cp.files = f } } }
            }
        }
    }

    // ── formatting, files, sending
    Item {
        id: foot
        visible: cp.open
        anchors.top: cp.isNew ? undefined : chips.bottom
        anchors.topMargin: cp.isNew ? 0 : Theme.s2
        anchors.bottom: cp.isNew ? parent.bottom : undefined
        width: parent.width
        height: Theme.control
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            IconButton { compact: true; icon: "text-b"; tip: "bold: **text**"; onClicked: cp.wrap("**", "**") }
            IconButton { compact: true; icon: "text-italic"; tip: "italic: _text_"; onClicked: cp.wrap("_", "_") }
            IconButton { compact: true; icon: "link"; tip: "link: [text](https://…)"; onClicked: cp.wrap("[", "](https://)") }
            IconButton { compact: true; icon: "list-bullets"; tip: "list: - item"; onClicked: cp.prefixLines("- ") }
            IconButton { compact: true; icon: "quotes"; tip: "quote: > line"; onClicked: cp.prefixLines("> ") }
            Item { width: Theme.s2; height: 1 }
            IconButton { compact: true; icon: "paperclip"; tip: "attach files"; onClicked: cp.attach() }
            // the quoted message, out of the way until wanted
            Rectangle {
                visible: cp.quote.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(30); height: Theme.px(16); radius: height / 2
                color: qm.containsMouse ? Theme.hoverBg : Theme.inner
                border.width: 1; border.color: Theme.hair
                Txt { anchors.centerIn: parent; text: "•••"; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy }
                MouseArea { id: qm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { body.text = body.text.replace(/\s+$/, "") + cp.quote; cp.quote = ""; body.forceActiveFocus() } }
                Tip { target: qm; text: cp.kind === "forward" ? "show the forwarded message" : "show the quoted text" }
            }
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            IconButton { visible: !cp.isNew; compact: true; icon: "trash"; tip: "discard"; onClicked: cp.discard() }
            Button { id: laterB; compact: true; kind: "outline"; icon: "clock"; text: cp.width > Theme.px(560) ? "later" : ""; tip: "send later"; enabled: !cp.sending; onClicked: later.open() }
            Button { compact: true; kind: "primary"; icon: "paper-plane-tilt"; text: cp.sending ? "sending…" : "send"; enabled: !cp.sending; tip: "Ctrl+Enter"; onClicked: cp.send() }
        }
        Popup {
            id: later
            x: laterB.x + laterB.parent.x - Theme.px(80)
            y: -height - Theme.s2
            width: Theme.px(250)
            readonly property var choices: {
                const n = new Date();
                const at = (d, h, m) => new Date(d.getFullYear(), d.getMonth(), d.getDate(), h, m || 0);
                const tomorrow = new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1);
                const monday = new Date(n.getFullYear(), n.getMonth(), n.getDate() + ((8 - n.getDay()) % 7 || 7));
                return [["in an hour", new Date(n.getTime() + 3600000)], ["this evening, 18:00", at(n, 18)], ["tomorrow, 8:00", at(tomorrow, 8)],
                        ["Monday, 8:00", at(monday, 8)]].filter(c => c[1] > n);
            }
            contentItem: Column {
                spacing: Theme.px(2)
                Repeater {
                    model: later.choices
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width; height: Theme.px(30); radius: Theme.rControl
                        color: lm.containsMouse ? Theme.hoverBg : "transparent"
                        Txt { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; font.weight: Theme.wStrong }
                        Txt { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatDateTime(modelData[1], "ddd HH:mm"); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                        MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { later.close(); cp.send(modelData[1]) } }
                    }
                }
                Field {
                    width: parent.width
                    icon: "calendar-blank"
                    placeholder: "2026-12-24 09:30"
                    onAccepted: {
                        const m = text.match(/^(\d{4})-(\d\d)-(\d\d)[ T](\d{1,2}):(\d\d)$/);
                        if (!m) return;
                        later.close();
                        cp.send(new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]));
                    }
                }
            }
        }
    }

    // a line of addresses: chips for those given, a field for the next one, suggestions under it
    // (over it at the foot of a conversation, where under is off the pane)
    component AddressRow: Rectangle {
        id: ar
        property string label
        property var list: []
        property alias text: input.text
        property alias input: input
        default property alias extras: tail.data
        signal listEdited(var list)
        property var hints: []
        readonly property bool hintsUp: !cp.isNew
        z: hints.length ? 5 : 0
        width: parent ? parent.width : 0
        height: Math.max(Theme.px(36), flow.implicitHeight + Theme.px(8))
        radius: Theme.rControl
        color: Theme.inner
        border.width: input.activeFocus ? Theme.px(2) : 0
        border.color: Theme.primary
        function add(a) {
            a = a.trim().replace(/[,;]$/, "");
            if (!a.length) return;
            if (a.indexOf("@") < 0) { input.text = a; return; }        // not an address yet: keep typing
            listEdited(list.concat([a]));
            input.text = "";
            hints = [];
        }
        function hint(h) { return h.name ? h.name + " <" + h.addr + ">" : h.addr }
        Txt { id: lab; x: Theme.s3; y: Theme.px(10); width: Theme.px(64); text: ar.label; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Flow {
            id: flow
            anchors.left: lab.right; anchors.right: tail.left; anchors.rightMargin: Theme.s2
            y: Theme.px(4)
            spacing: Theme.px(4)
            Repeater {
                model: ar.list
                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    width: Math.min(cl.implicitWidth + Theme.px(30), flow.width); height: Theme.px(28); radius: Theme.px(14)
                    color: Theme.soft(Theme.primary, 0.16); border.width: 1; border.color: Theme.soft(Theme.primary, 0.4)
                    Txt { id: cl; x: Theme.s2; width: Math.min(implicitWidth, flow.width - Theme.px(30)); anchors.verticalCenter: parent.verticalCenter
                        text: cp.short(modelData); elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                    Tip { target: chipM; text: modelData }
                    MouseArea { id: chipM; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; name: "x"; size: Theme.px(10); color: Theme.textMuted
                        MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(4); cursorShape: Qt.PointingHandCursor
                            onClicked: { const l = ar.list.slice(); l.splice(index, 1); ar.listEdited(l) } } }
                }
            }
            TextInput {
                id: input
                width: ar.list.length ? Math.min(Theme.px(220), flow.width) : flow.width - Theme.px(10)
                height: Theme.px(28)
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.textPrimary; font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody
                selectionColor: Theme.soft(Theme.primary, 0.4); selectedTextColor: Theme.textPrimary
                clip: true
                onTextChanged: {
                    if (/[,;]$/.test(text)) { ar.add(text); return; }
                    if (text.trim().length < 2) { ar.hints = []; return; }
                    const q = text.trim();
                    Mail.call("contacts", { q: q }, (ok, d) => { if (ok && input.text.trim() === q) ar.hints = d });
                }
                Keys.onReturnPressed: ar.add(ar.hints.length ? ar.hint(ar.hints[0]) : text)
                Keys.onTabPressed: (e) => { if (text.trim().length) { ar.add(ar.hints.length ? ar.hint(ar.hints[0]) : text); e.accepted = true } else e.accepted = false }
                Keys.onPressed: (e) => { if (e.key === Qt.Key_Backspace && !text.length && ar.list.length) { ar.listEdited(ar.list.slice(0, -1)); e.accepted = true } }
                onActiveFocusChanged: if (!activeFocus) hintsHide.restart()
                Timer { id: hintsHide; interval: 200; onTriggered: { ar.hints = []; if (input.text.indexOf("@") > 0) ar.add(input.text) } }
                Txt { visible: !input.text.length && !ar.list.length; anchors.verticalCenter: parent.verticalCenter; text: "add people…"; color: Theme.textFaint }
            }
        }
        Row { id: tail; anchors.right: parent.right; anchors.rightMargin: Theme.s3; y: Theme.px(4); spacing: Theme.s3 }
        // the addresses that fit: a popup (frosted like every popup) that leaves the focus in the field
        Popup {
            visible: ar.hints.length > 0
            focus: false
            closePolicy: C.Popup.NoAutoClose
            padding: 0
            x: lab.x + lab.width
            y: ar.hintsUp ? -height - Theme.px(2) : ar.height + Theme.px(2)
            width: Math.min(Theme.px(380), ar.width - x)
            height: hcol.implicitHeight + Theme.px(8)
            Column {
                id: hcol
                x: Theme.px(4); y: Theme.px(4)
                width: parent.width - Theme.px(8)
                Repeater {
                    model: ar.hints
                    delegate: Rectangle {
                        required property var modelData
                        width: hcol.width; height: Theme.px(30); radius: Theme.px(3)
                        color: hm.containsMouse ? Theme.hoverBg : "transparent"
                        Txt { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: parent.width - Theme.s4
                            text: (modelData.name ? modelData.name + "  " : "") + "‹" + modelData.addr + "›"; elide: Text.ElideRight; textFormat: Text.PlainText
                            font.pixelSize: Theme.fsSmall }
                        MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ar.add(ar.hint(modelData)) }
                    }
                }
            }
        }
    }
}
