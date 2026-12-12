import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// Writing: from (an account), to / cc / bcc with the addresses you write to most suggested,
// subject, the text (**bold**, _italic_, [links](…), - lists, > quotes become formatting),
// attachments, then send now or later. Closed with something written: kept as a draft.
Popup {
    id: cp
    required property var app
    signal sent(string message)
    signal failed(string message)

    property string acct: ""
    property var to: []
    property var cc: []
    property var bcc: []
    property bool showCc: false
    property var files: []
    property var extra: ({})              // inReplyTo, references, replyTo
    property var draftUid: null
    property bool sending: false
    property bool laterOpen: false

    width: Math.min(parent ? parent.width - Theme.s4 * 2 : 800, Theme.px(760))
    height: Math.min(parent ? parent.height - Theme.s4 * 2 : 700, Theme.px(640))
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? Math.max(Theme.s3, (parent.height - height) / 3) : 0
    closePolicy: C.Popup.NoAutoClose
    modal: true
    padding: Theme.s4
    // solid: the compositor's blur doesn't reach a card inside the window
    background: Rectangle {
        radius: Theme.rounding
        color: Theme.solidRaised
        border.width: Theme.borderWidth
        border.color: Theme.border
    }

    function start(o) {
        cp.acct = o.acct && o.acct !== "*" ? o.acct : (app.acct !== "*" && app.acct.length ? app.acct : (app.accounts[0] ? app.accounts[0].id : ""));
        cp.to = o.to || []; cp.cc = o.cc || []; cp.bcc = []; cp.showCc = cp.cc.length > 0;
        subject.text = o.subject || "";
        body.text = o.body || "";
        cp.files = [];
        cp.extra = { inReplyTo: o.inReplyTo || "", references: o.references || "", replyTo: o.replyTo || null };
        cp.draftUid = o.draftUid || null;
        open();
        if (!cp.to.length) toField.input.forceActiveFocus(); else { body.forceActiveFocus(); body.cursorPosition = 0 }
        // forwarding: the original's attachments come along
        if (o.forwardFrom)
            for (const a of o.forwardFrom.attachments)
                Mail.call("attachment", { acct: o.forwardFrom.acct, folder: o.forwardFrom.folder, uid: o.forwardFrom.uid, index: a.index },
                          (ok, d) => { if (ok) cp.files = cp.files.concat([d.path]) });
    }
    function insertTop(t) { body.text = t + body.text; body.cursorPosition = t.length }
    function fields() {
        commitTyped();
        const html = htmlOf(body.text);
        return Object.assign({ acct: acct, to: to, cc: cc, bcc: bcc, subject: subject.text, text: body.text, html: html,
                               attachments: cp.files, fromName: app.fromName, draftUid: draftUid }, extra);
    }
    function sendDirect(o) {
        // a quick reply: straight out, no window
        const req = Object.assign({ fromName: app.fromName, text: o.body, html: htmlOf(o.body) }, o);
        Mail.call("send", req, (ok, d) => ok ? cp.sent("sent to " + o.to.join(", ")) : cp.failed("not sent: " + d));
    }
    function send(at) {
        const f = fields();
        if (!f.to.length && !f.cc.length && !f.bcc.length) { toField.input.forceActiveFocus(); return; }
        const bad = f.to.concat(f.cc, f.bcc).filter(a => !/[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+/.test(a));
        if (bad.length) { cp.failed("not an address: " + bad.join(", ")); toField.input.forceActiveFocus(); return; }
        sending = true;
        if (at) {
            Mail.call("sendLater", Object.assign({ at: at.toISOString() }, f), (ok, d) => {
                cp.sending = false;
                if (!ok) { cp.failed(d); return; }
                cp.close();
                cp.sent("will be sent " + Qt.formatDateTime(at, "ddd d MMM, HH:mm") + " (while the organizer runs)");
            });
            return;
        }
        Mail.call("send", f, (ok, d) => {
            cp.sending = false;
            if (!ok) { cp.failed("not sent: " + d); return; }
            cp.close();
            cp.sent("sent" + (f.subject ? ": " + f.subject : ""));
            if (cp.app.folderInfo.role === "sent" || cp.app.folderInfo.role === "drafts") cp.app.loadList();
        });
    }
    function discardOrKeep() {
        const f = fields();
        if (body.text.trim().length || subject.text.trim().length) {
            Mail.call("draft", f, (ok, d) => cp.sent(ok ? "kept in drafts" : "not kept: " + d));
        }
        close();
    }
    // **bold**, _italic_, [text](url), - lists, > quotes → HTML; none of these: plain text only
    function htmlOf(t) {
        if (!/\*\*[^*]+\*\*|(^|\s)_[^_\n]+_(\s|$)|\[[^\]]+\]\([^)]+\)|^\s*[-*] /m.test(t)) return "";
        const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        const inline = s => esc(s).replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>").replace(/(^|\s)_([^_]+)_(?=\s|$|[.,;:!?])/g, "$1<i>$2</i>")
                                  .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, "<a href=\"$2\">$1</a>");
        let out = "", list = false, quote = false;
        for (const line of t.split("\n")) {
            const li = line.match(/^\s*[-*] (.*)$/), q = line.match(/^> ?(.*)$/);
            if (!li && list) { out += "</ul>"; list = false; }
            if (!q && quote) { out += "</blockquote>"; quote = false; }
            if (li) { if (!list) { out += "<ul>"; list = true; } out += "<li>" + inline(li[1]) + "</li>"; }
            else if (q) { if (!quote) { out += "<blockquote style=\"margin:0 0 0 .6em;padding-left:.6em;border-left:2px solid #999;color:#555\">"; quote = true; } out += inline(q[1]) + "<br>"; }
            else out += (line.trim().length ? inline(line) : "") + "<br>";
        }
        if (list) out += "</ul>";
        if (quote) out += "</blockquote>";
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

    contentItem: Item {
        Keys.onPressed: (e) => {
            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { cp.send(); e.accepted = true }
            else if (e.key === Qt.Key_Escape) { cp.discardOrKeep(); e.accepted = true }
        }
        Column {
            id: top
            width: parent.width
            spacing: Theme.s2
            Item {
                width: parent.width
                height: Theme.px(28)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: cp.extra.inReplyTo ? "REPLY" : "NEW MESSAGE"
                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy; font.letterSpacing: 1
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s2
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "from"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
                    Drop {
                        width: Theme.px(240)
                        options: cp.app.accounts.map(a => ({ text: a.email || a.name, value: a.id }))
                        current: (cp.app.acctOf(cp.acct).email || cp.app.acctOf(cp.acct).name || "")
                        onPicked: (i, v) => cp.acct = v
                    }
                    IconButton { compact: true; icon: "x"; tip: "close (kept as a draft)"; onClicked: cp.discardOrKeep() }
                }
            }
            AddressRow { id: toField; label: "TO"; icon: "user"; list: cp.to; onListEdited: (l) => cp.to = l
                Button { compact: true; text: cp.showCc ? "–cc" : "cc / bcc"; onClicked: cp.showCc = !cp.showCc } }
            AddressRow { id: ccField; visible: cp.showCc; label: "CC"; list: cp.cc; onListEdited: (l) => cp.cc = l }
            AddressRow { id: bccField; visible: cp.showCc; label: "BCC"; list: cp.bcc; onListEdited: (l) => cp.bcc = l }
            Rectangle {
                width: parent.width; height: Theme.px(34); radius: Theme.rControl; color: Theme.inner
                Text { id: sl; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(64); text: "SUBJECT"
                    color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 0.5 }
                TextInput {
                    id: subject
                    anchors.left: sl.right; anchors.right: parent.right; anchors.rightMargin: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
                    selectionColor: Theme.soft(Theme.primary, 0.4); clip: true
                    KeyNavigation.tab: body
                }
            }
        }
        Rectangle {
            anchors.top: top.bottom; anchors.topMargin: Theme.s2
            anchors.bottom: fileChips.top; anchors.bottomMargin: Theme.s2
            width: parent.width
            radius: Theme.rControl
            color: Qt.rgba(0, 0, 0, 0.15)
            border.width: body.activeFocus ? Theme.px(2) : 1
            border.color: body.activeFocus ? Theme.primary : Theme.hair
            C.ScrollView {
                anchors.fill: parent
                anchors.margins: Theme.px(4)
                C.TextArea {
                    id: body
                    wrapMode: TextEdit.Wrap
                    color: Theme.textPrimary
                    selectionColor: Theme.soft(Theme.primary, 0.4)
                    font.family: Theme.font
                    font.pixelSize: Theme.fsBody + Theme.px(1)
                    placeholderText: "write your message…"
                    placeholderTextColor: Theme.textFaint
                    background: null
                }
            }
        }
        Flow {
            id: fileChips
            anchors.bottom: foot.top; anchors.bottomMargin: cp.files.length ? Theme.s2 : 0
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
                    Text { id: fl; anchors.left: fi.right; anchors.leftMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter
                        text: modelData.split("/").pop(); color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
                    Icon { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: "x"; size: Theme.px(11); color: Theme.textFaint
                        MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(4); cursorShape: Qt.PointingHandCursor
                            onClicked: { const f = cp.files.slice(); f.splice(index, 1); cp.files = f } } }
                }
            }
        }
        Item {
            id: foot
            anchors.bottom: parent.bottom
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
                Button { compact: true; icon: "paperclip"; text: "attach"; onClicked: cp.attach() }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Button { id: laterB; compact: true; kind: "outline"; icon: "clock"; text: "send later"; enabled: !cp.sending; onClicked: later.open() }
                Button { compact: true; kind: "primary"; icon: "paper-plane-tilt"; text: cp.sending ? "sending…" : "send"; enabled: !cp.sending; tip: "Ctrl+Enter"; onClicked: cp.send() }
            }
            Popup {
                id: later
                x: laterB.x + laterB.parent.x - Theme.px(40)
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
                            Text { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                            Text { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                                text: Qt.formatDateTime(modelData[1], "ddd HH:mm"); color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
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
    }

    // a line of addresses: chips for those given, a field for the next one, suggestions under it
    component AddressRow: Rectangle {
        id: ar
        property string label
        property string icon
        property var list: []
        property alias text: input.text
        property alias input: input
        default property alias extras: tail.data
        signal listEdited(var list)
        property var hints: []
        z: hints.length ? 5 : 0
        width: parent ? parent.width : 0
        height: Math.max(Theme.px(34), flow.implicitHeight + Theme.px(8))
        radius: Theme.rControl
        color: Theme.inner
        function add(a) {
            a = a.trim().replace(/[,;]$/, "");
            if (!a.length) return;
            if (a.indexOf("@") < 0) { input.text = a; return; }        // not an address yet: keep typing
            listEdited(list.concat([a]));
            input.text = "";
            hints = [];
        }
        Text { id: lab; x: Theme.s3; y: Theme.px(10); width: Theme.px(64); text: ar.label
            color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 0.5 }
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
                    width: cl.implicitWidth + Theme.px(30); height: Theme.px(26); radius: Theme.px(13)
                    color: Theme.soft(Theme.primary, 0.16); border.width: 1; border.color: Theme.soft(Theme.primary, 0.4)
                    Text { id: cl; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: modelData.replace(/\s*<.*>$/, "") || modelData
                        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                    Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; name: "x"; size: Theme.px(10); color: Theme.textMuted
                        MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(4); cursorShape: Qt.PointingHandCursor
                            onClicked: { const l = ar.list.slice(); l.splice(index, 1); ar.listEdited(l) } } }
                }
            }
            TextInput {
                id: input
                width: ar.list.length ? Theme.px(220) : flow.width - Theme.px(10)
                height: Theme.px(26)
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody
                selectionColor: Theme.soft(Theme.primary, 0.4)
                clip: true
                onTextChanged: {
                    if (/[,;]$/.test(text)) { ar.add(text); return; }
                    if (text.trim().length < 2) { ar.hints = []; return; }
                    const q = text.trim();
                    Mail.call("contacts", { q: q }, (ok, d) => { if (ok && input.text.trim() === q) ar.hints = d });
                }
                Keys.onReturnPressed: ar.add(ar.hints.length ? (ar.hints[0].name ? ar.hints[0].name + " <" + ar.hints[0].addr + ">" : ar.hints[0].addr) : text)
                Keys.onTabPressed: (e) => { if (text.trim().length) { ar.add(ar.hints.length ? (ar.hints[0].name ? ar.hints[0].name + " <" + ar.hints[0].addr + ">" : ar.hints[0].addr) : text); e.accepted = true } else e.accepted = false }
                Keys.onPressed: (e) => { if (e.key === Qt.Key_Backspace && !text.length && ar.list.length) { ar.listEdited(ar.list.slice(0, -1)); e.accepted = true } }
                onActiveFocusChanged: if (!activeFocus) hintsHide.restart()
                Timer { id: hintsHide; interval: 200; onTriggered: ar.hints = [] }
                Text { visible: !input.text.length && !ar.list.length; anchors.verticalCenter: parent.verticalCenter; text: "add people…"; color: Theme.textFaint; font: input.font }
            }
        }
        Row { id: tail; anchors.right: parent.right; anchors.rightMargin: Theme.px(4); y: Theme.px(3); spacing: Theme.px(4) }
        Rectangle {
            visible: ar.hints.length > 0
            z: 10
            x: lab.x + lab.width
            y: ar.height + Theme.px(2)
            width: Theme.px(360)
            height: hcol.implicitHeight + Theme.px(8)
            radius: Theme.rControl
            color: Theme.panelSolid
            border.width: 1; border.color: Theme.border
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
                        Text { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: parent.width - Theme.s4
                            text: (modelData.name ? modelData.name + "  " : "") + "‹" + modelData.addr + "›"; elide: Text.ElideRight
                            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
                        MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: ar.add(modelData.name ? modelData.name + " <" + modelData.addr + ">" : modelData.addr) }
                    }
                }
            }
        }
    }
}
