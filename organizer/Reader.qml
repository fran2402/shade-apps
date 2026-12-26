import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// The conversation open, as Gmail lays one out: what to do with it on top; the subject; its
// messages oldest first, the newest (and any unread) open, the others a line each that opens on a
// click, a long middle folded into "n earlier"; under them, a field to reply in. Writing a new
// message takes the whole pane (Composer, "new").
Item {
    id: rd
    required property var app
    required property var cal
    readonly property var item: app.openItem
    readonly property var thread: app.thread
    readonly property bool shown: !!item && !app.drafting
    readonly property bool wideBody: width > Theme.px(720)
    property bool plain: Store.flag("organizer/plain", false)
    property bool showAll: false
    property string hoveredLink: ""
    property var lastView: null              // the message text last pointed at (Ctrl+C copies from it)
    readonly property alias replyBox: replyBox
    readonly property alias newDraft: newDraft
    // what the local model made of this conversation (MailAi): a summary, dates, tasks, replies
    readonly property var ins: openKey && app.mailAi.insights[openKey] || null
    function fresh(kind, title) { return !app.mailAi.isDismissed(openKey + "|" + kind + "|" + title) }
    readonly property var found: ins && !ins.actionsBusy && Ai.can["mail.events"]
        ? (ins.events || []).filter(e => fresh("event", e.title)).map(e => ({ kind: "event", e: e }))
              .concat((ins.tasks || []).filter(t => fresh("task", t.title)).map(t => ({ kind: "task", t: t }))) : []
    function whenFound(e) {
        const d = new Date(e.date + "T12:00:00");
        return Qt.formatDate(d, "ddd d MMM") + (e.start ? " · " + e.start + (e.end ? " – " + e.end : "") : "") + (e.location ? " · " + e.location : "");
    }

    // another conversation: what was written in the reply is kept in drafts
    property string openKey: item ? item.acct + "/" + (item.thread || item.uid) : ""
    onOpenKeyChanged: { flick.contentY = 0; scroller.stop(); showAll = false; if (replyBox.written) replyBox.keep(); else replyBox.reset() }

    function who(p) { return p ? (p.name ? p.name : p.addr) : "" }
    function people(list) { return list.map(p => p.name || p.addr).join(", ") }
    function whenInvite(inv) {
        if (!inv || !inv.start) return "";
        const s = new Date(inv.start);
        if (inv.allday) return Qt.formatDate(s, "ddd d MMM") + " · all day";
        const e = inv.end ? new Date(inv.end) : null;
        return Qt.formatDate(s, "ddd d MMM") + " · " + Qt.formatTime(s, "HH:mm") + (e ? " – " + Qt.formatTime(e, "HH:mm") : "");
    }
    function when(iso) {
        const d = new Date(iso), t = app.today;
        if (app.sameDay(d, t)) return Qt.formatTime(d, "HH:mm");
        return Qt.formatDateTime(d, d.getFullYear() === t.getFullYear() ? "ddd d MMM · HH:mm" : "d MMM yyyy");
    }
    // the message as a file, for the browser
    function openInBrowser(m) {
        const f = Os.cacheDir("shade-organizer") + "/view.html";
        Os.write(f, "<!DOCTYPE html><meta charset='utf-8'><title>" + m.subject.replace(/</g, "&lt;") + "</title>" + m.html);
        Os.openUrl(f);
    }
    // index → "" (shown) · "hide" · "more:n" (the line standing in for a closed run)
    readonly property var fold: {
        const t = thread, out = [];
        const keep = i => showAll || t.length <= 4 || i === 0 || i >= t.length - 2 || !!app.expanded[app.keyOf(t[i])];
        let run = [];
        const flush = () => {
            if (run.length >= 2) run.forEach((j, n) => out[j] = n === 0 ? "more:" + run.length : "hide");
            run = [];
        };
        for (let i = 0; i < t.length; i++) {
            out[i] = "";
            if (keep(i)) flush(); else run.push(i);
        }
        flush();
        return out;
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.rounding
        color: Qt.rgba(1, 1, 1, 0.025)
        border.width: 1
        border.color: Theme.hair
    }

    Column {
        visible: !rd.item && !rd.app.drafting
        anchors.centerIn: parent
        spacing: Theme.s3
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "envelope-simple-open"; weight: "duotone"; size: Theme.px(40); color: Theme.textFaint }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "no conversation open"; color: Theme.textMuted }
        Button { anchors.horizontalCenter: parent.horizontalCenter; compact: true; icon: "pencil-simple"; text: "write a message"; tip: "Ctrl+N"
            enabled: rd.app.accounts.length > 0; onClicked: rd.app.compose() }
    }

    // ── writing a new message: the pane is the message
    Composer {
        id: newDraft
        visible: rd.app.drafting
        app: rd.app
        mode: "new"
        anchors.fill: parent
        anchors.margins: Theme.s4
        onClosed: rd.app.drafting = false
    }

    // ── what to do with the conversation
    Flow {
        id: acts
        visible: rd.shown
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.s3
        spacing: Theme.px(4)
        IconButton { compact: true; icon: "arrow-left"; visible: rd.parent.width < Theme.px(640); tip: "back to the list"; onClicked: rd.app.closeThread() }
        Button { compact: true; icon: "archive"; text: rd.width > Theme.px(520) ? "archive" : ""; tip: "archive (E)"; visible: rd.app.folderInfo.role !== "archive"; onClicked: rd.app.act("archive") }
        IconButton { compact: true; icon: "trash"; tip: "to the trash (Del)"; onClicked: rd.app.act("delete") }
        IconButton { compact: true; icon: "warning-octagon"; tip: "junk"; visible: rd.app.folderInfo.role !== "junk"; onClicked: rd.app.act("junk") }
        IconButton { compact: true; icon: "tray-arrow-up"; tip: "back to the inbox"; visible: ["archive", "junk", "trash", "all"].indexOf(rd.app.folderInfo.role) >= 0; onClicked: rd.app.act("inbox") }
        Rectangle { width: 1; height: Theme.px(20); color: Theme.hair; y: Theme.px(4) }
        IconButton { compact: true; icon: "star"; checked: !!rd.item && !!rd.item.flagged; tip: "star (S)"; onClicked: rd.app.act("flagged") }
        IconButton { compact: true; icon: "envelope-simple"; tip: "mark unread (U)"; onClicked: rd.app.act("seen") }
        IconButton { compact: true; icon: "check-square"; tip: "make it a task"; enabled: !!rd.app.message; onClicked: rd.app.taskFromMail() }
        IconButton { compact: true; icon: rd.plain ? "text-aa" : "text-t"; checked: rd.plain; tip: rd.plain ? "formatted" : "plain text"
            onClicked: { rd.plain = !rd.plain; Store.setValue("organizer/plain", rd.plain) } }
    }

    Flickable {
        id: flick
        visible: rd.shown
        anchors.top: acts.bottom
        anchors.topMargin: Theme.s3
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s2
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s3
        contentHeight: art.implicitHeight + Theme.s4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { id: scroller; flickable: flick }
        // the reply growing at the foot keeps its caret on screen
        function reveal(y, h) { if (y + h > contentY + height) contentY = Math.min(contentHeight - height, y + h - height + Theme.s3) }

        Column {
            id: art
            width: flick.width - Theme.px(8)
            spacing: 0

            Txt {
                width: parent.width
                text: rd.item ? (rd.thread.length ? rd.thread[rd.thread.length - 1].subject : rd.item.subject) || "" : ""
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                font.pixelSize: Theme.fsTitle + Theme.px(2); font.weight: Theme.wHeavy
            }
            Txt {
                visible: rd.thread.length > 1
                topPadding: Theme.px(4)
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: rd.thread.length + " messages · " + rd.app.threadPeople(rd.thread).join(", ")
                color: Theme.textFaint; font.pixelSize: Theme.fsSmall
            }
            Item { width: 1; height: Theme.s3 }

            // dates and tasks in it, in their own orchid card once asked for (the chip beside
            // "summarize"): the search while it runs, then what was found (one click each, gone when
            // taken or dismissed) or that there's nothing
            AiCard {
                id: evCard
                readonly property bool asking: !!rd.ins && !!rd.ins.actionsBusy
                readonly property bool find: rd.app.mailAi.canFind(rd.openKey)
                readonly property bool none: !!rd.ins && !asking && rd.ins.events !== undefined && !(rd.ins.events || []).length && !(rd.ins.tasks || []).length
                visible: Ai.can["mail.events"] && (asking || none || rd.found.length > 0)
                width: parent.width
                title: "events and tasks"
                icon: "calendar-check"
                busy: asking
                busyText: "looking for dates and tasks"
                model: find ? "" : Ai.label(Ai.model("quick"))
                seconds: !find && !asking && rd.ins && rd.ins.actionsSeconds !== undefined ? rd.ins.actionsSeconds : -1
                collapsible: rd.found.length > 0
                onStop: rd.app.mailAi.stopFinding(rd.openKey)
                Column {
                    width: parent.width
                    spacing: Theme.s2
                    // asked, and nothing in it
                    Row {
                        visible: evCard.none && !evCard.find
                        spacing: Theme.s2
                        Icon { name: "check"; size: Theme.px(13); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                        Txt { text: "Nothing to add: no dates or tasks in this conversation."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall
                              anchors.verticalCenter: parent.verticalCenter }
                    }
                    Repeater {
                        model: rd.found
                        delegate: Found { width: parent.width }
                    }
                }
            }
            Item { width: 1; height: Theme.s3; visible: evCard.visible }

            // the summary, and the dates and tasks, only when asked: a chip each
            Flow {
                readonly property bool offer: !!rd.ins && !rd.ins.busy && !rd.ins.summary && !rd.ins.error
                                              && rd.app.mailAi.ctx[rd.openKey] !== undefined && rd.app.mailAi.canSummarize(rd.openKey)
                visible: offer || evCard.find
                width: parent.width
                spacing: Theme.s2
                bottomPadding: Theme.s3
                AiChip { visible: evCard.find; icon: "calendar-check"; text: "events and tasks"; compact: true
                         onAccepted: rd.app.mailAi.findActions(rd.openKey) }
                AiChip { visible: parent.offer; icon: "text-align-left"; text: "summarize"; compact: true
                         sub: rd.thread.length > 1 ? rd.thread.length + " messages" : ""
                         onAccepted: rd.app.mailAi.summarize(rd.openKey) }
            }
            // what it is about, in a few lines, each fact pointing to its message
            AiCard {
                visible: !!rd.ins && Ai.can["mail.summary"] && rd.fresh("summary", "") && (!!rd.ins.busy || !!rd.ins.summary || !!rd.ins.error)
                width: parent.width
                title: "summary"
                icon: "text-align-left"
                collapsible: !!rd.ins && !!rd.ins.summary
                busy: !!rd.ins && !!rd.ins.busy
                busyText: "reading " + rd.thread.length + (rd.thread.length === 1 ? " message" : " messages")
                text: rd.ins && rd.ins.summary || ""
                error: rd.ins && rd.ins.error || ""
                model: rd.ins && rd.ins.model || Ai.label(Ai.model("text"))
                seconds: rd.ins && rd.ins.seconds !== undefined ? rd.ins.seconds : -1
                sources: rd.thread.length > 1 && rd.ins ? rd.ins.sources || [] : []
                closable: !!rd.ins && !rd.ins.busy
                onStop: rd.app.mailAi.stop(rd.openKey)
                onClosed: rd.app.mailAi.dismiss(rd.openKey + "|summary|")
                onSourceClicked: (n) => { const t = rd.thread[n - 1]; if (t && !rd.app.expanded[rd.app.keyOf(t)]) rd.app.toggle(t) }
            }
            Item { width: 1; height: Theme.s3; visible: !!rd.ins && !!rd.ins.summary }

            Repeater {
                model: rd.thread
                delegate: Message {}
            }

            Item { width: 1; height: Theme.s3 }
            Composer {
                id: replyBox
                visible: rd.shown && !!rd.app.message
                width: parent.width
                app: rd.app
                mode: "reply"
                drafts: rd.ins && Ai.can["mail.replies"] ? rd.ins.replies || [] : []
                drafting: !!rd.ins && !!rd.ins.drafting
                canDraft: !!rd.ins && Ai.can["mail.replies"] && !rd.ins.drafting && !(rd.ins.replies || []).length
                onWantsDrafts: rd.app.mailAi.draftReplies(rd.openKey)
                onRedoDrafts: rd.app.mailAi.draftReplies(rd.openKey, true)
                onStopDrafts: rd.app.mailAi.stopDrafts(rd.openKey)
                onImplicitHeightChanged: if (open) Qt.callLater(() => flick.reveal(y, implicitHeight))
                onClosed: rd.app.refreshThread()
            }
        }
    }

    // where a pointed-at link goes, on the same glass as every floating thing
    Frost {
        source: flick
        visible: rd.hoveredLink.length > 0 && rd.shown
        anchors.left: parent.left; anchors.leftMargin: Theme.s3
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s3
        width: Math.min(linkT.implicitWidth + Theme.s3 * 2, parent.width - Theme.s3 * 2)
        height: Theme.px(24)
        radius: Theme.rControl
        z: 2
        Txt { id: linkT; anchors.fill: parent; anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3; verticalAlignment: Text.AlignVCenter
            text: rd.hoveredLink; elide: Text.ElideMiddle; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
    }
    Shortcut { sequences: Keymap.copy; enabled: rd.shown && !!rd.lastView && !replyBox.open; onActivated: rd.lastView.copy() }

    // ── a date or a task the model found: what, when, where it came from, and the one action
    component Found: Rectangle {
        id: fc
        required property var modelData
        readonly property bool isEvent: modelData.kind === "event"
        height: Theme.px(52)
        radius: Theme.rControl
        color: Theme.inner
        border.width: 1
        border.color: Theme.aiCardEdge
        // what it is: a day on the calendar, or a thing to do
        Rectangle {
            id: fm
            x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(34); height: Theme.px(34); radius: Theme.rControl
            color: Theme.aiChip
            Icon { anchors.centerIn: parent; name: fc.isEvent ? "calendar-blank" : "check-square"; size: Theme.px(16); color: Theme.ai }
        }
        Column {
            anchors.left: fm.right; anchors.leftMargin: Theme.s3
            anchors.right: fCal.visible ? fCal.left : fBtn.left; anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Txt { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; font.weight: Theme.wStrong
                  text: fc.isEvent ? fc.modelData.e.title : fc.modelData.t.title }
            Txt { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsSmall
                  text: (fc.isEvent ? rd.whenFound(fc.modelData.e) : fc.modelData.t.due ? "due " + Qt.formatDate(new Date(fc.modelData.t.due + "T12:00:00"), "ddd d MMM") : "a task")
}
        }
        // into which calendar (remembered for the next one)
        Drop {
            id: fCal
            visible: fc.isEvent && rd.cal.calendars.length > 1
            anchors.right: fBtn.left; anchors.rightMargin: Theme.s2
            width: Theme.px(150); implicitHeight: Theme.controlSm
            options: rd.cal.calendars.map(c => c.name)
            current: rd.app.mailAi.calNow
            onPicked: (i, v) => rd.app.mailAi.pickCal(v)
        }
        Rectangle {
            id: fBtn
            anchors.right: fX.left; anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            width: fbr.implicitWidth + Theme.px(20); height: Theme.controlSm; radius: Theme.rControl
            color: fbm.containsMouse ? Qt.lighter(Theme.ai, 1.08) : Theme.ai
            Row { id: fbr; anchors.centerIn: parent; spacing: Theme.px(6)
                Icon { name: fc.isEvent ? "calendar-plus" : "check-square"; size: Theme.px(13); color: Theme.aiInk; anchors.verticalCenter: parent.verticalCenter }
                Txt { text: fc.isEvent ? "Add to calendar" : "Make it a task"; color: Theme.aiInk; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
            MouseArea { id: fbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: rd.cal.available
                onClicked: fc.isEvent ? rd.app.mailAi.addEvent(fc.modelData.e, rd.openKey) : rd.app.mailAi.addTask(fc.modelData.t, rd.openKey) }
        }
        Item {
            id: fX
            anchors.right: parent.right; anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(22); height: Theme.px(22)
            Icon { anchors.centerIn: parent; name: "x"; size: Theme.px(12); color: fxm.containsMouse ? Theme.textPrimary : Theme.textFaint }
            MouseArea { id: fxm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: rd.app.mailAi.dismiss(rd.openKey + "|" + fc.modelData.kind + "|" + (fc.isEvent ? fc.modelData.e.title : fc.modelData.t.title)) }
            Tip { target: fxm; text: "Dismiss suggestion" }
        }
    }

    // ── one message of the conversation: a line (who, the start of it, when) or open in full
    component Message: Column {
        id: msg
        required property var modelData
        required property int index
        // the row the list gave (all a message has before its conversation is known) filled out
        readonly property var row: Object.assign({ from: "", fromAddr: "", snippet: "", date: "", to: [], seen: true, attach: false, flagged: false, mine: false }, modelData)
        readonly property string key: rd.app.keyOf(modelData)
        readonly property string folded: rd.fold[index] || ""
        readonly property bool isOpen: !!rd.app.expanded[key]
        readonly property var m: rd.app.bodies[key] || null
        readonly property bool hasHtml: !!m && m.html.length > 0
        readonly property bool last: index === rd.thread.length - 1
        readonly property real indent: rd.wideBody ? Theme.px(36) + Theme.s3 : 0
        readonly property string name: row.mine ? "me" : row.from
        width: art.width
        visible: folded !== "hide"

        Rectangle { visible: msg.index > 0 && msg.folded === ""; width: parent.width; height: 1; color: Theme.hair }

        // the closed run in the middle: one line that opens it
        Item {
            visible: msg.folded.startsWith("more:")
            width: parent.width
            height: Theme.px(40)
            Rectangle { y: parent.height / 2 - Theme.px(3); width: parent.width; height: 1; color: Theme.hair }
            Rectangle { y: parent.height / 2 + Theme.px(2); width: parent.width; height: 1; color: Theme.hair }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: moreT.implicitWidth + Theme.s3 * 2
                height: Theme.px(26)
                radius: height / 2
                color: moreM.containsMouse ? Theme.solidRaised : Theme.panelSolid
                border.width: 1; border.color: moreM.containsMouse ? Theme.primary : Theme.border
                Txt { id: moreT; anchors.centerIn: parent; text: msg.folded.slice(5) + " earlier messages"
                    color: moreM.containsMouse ? Theme.textPrimary : Theme.textMuted; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            }
            MouseArea { id: moreM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rd.showAll = true }
        }

        // closed: a line
        Item {
            visible: msg.folded === "" && !msg.isOpen
            width: parent.width
            height: Theme.px(52)
            Rectangle { anchors.fill: parent; anchors.leftMargin: -Theme.s2; anchors.rightMargin: -Theme.s2; radius: Theme.rControl
                color: lineM.containsMouse ? Theme.hoverBg : "transparent" }
            Avatar { id: lav; anchors.verticalCenter: parent.verticalCenter; name: msg.row.from; key: msg.row.fromAddr; size: Theme.px(30) }
            Txt {
                id: lname
                anchors.left: lav.right; anchors.leftMargin: Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width * 0.32)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: msg.name
                font.weight: msg.row.seen ? Theme.wStrong : Theme.wHeavy
            }
            Txt {
                anchors.left: lname.right; anchors.leftMargin: Theme.s3
                anchors.right: licons.left; anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: msg.row.snippet
                color: Theme.textFaint; font.pixelSize: Theme.fsSmall
            }
            Row {
                id: licons
                anchors.right: ldate.left; anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Icon { visible: msg.row.attach; name: "paperclip"; size: Theme.px(12); color: Theme.textMuted }
                Icon { visible: msg.row.flagged; name: "star"; weight: "fill"; size: Theme.px(12); color: Theme.yellow }
            }
            Txt { id: ldate; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: rd.when(msg.row.date); color: msg.row.seen ? Theme.textFaint : Theme.primary; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
            MouseArea { id: lineM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rd.app.toggle(msg.row) }
        }

        // open: who wrote to whom and when, then the text
        Column {
            visible: msg.folded === "" && msg.isOpen
            width: parent.width
            spacing: Theme.s3
            topPadding: Theme.s3
            bottomPadding: Theme.s4

            Item {
                width: parent.width
                height: Math.max(oav.height, ohdr.implicitHeight)
                MouseArea { anchors.fill: parent; hoverEnabled: true; id: headM; cursorShape: rd.thread.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (rd.thread.length > 1) rd.app.toggle(msg.row) }
                Avatar { id: oav; name: msg.row.from; key: msg.row.fromAddr; size: Theme.px(36) }
                Column {
                    id: ohdr
                    anchors.left: oav.right; anchors.leftMargin: Theme.s3
                    anchors.right: oright.left; anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Row {
                        width: parent.width
                        spacing: Theme.s2
                        Txt {
                            id: oname
                            width: Math.min(implicitWidth, parent.width)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: msg.m && msg.m.from[0] ? (msg.row.mine ? "me" : rd.who(msg.m.from[0])) : msg.name
                            font.weight: Theme.wStrong
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: rd.app.compose({ to: [msg.m && msg.m.from[0] ? msg.m.from[0].addr : msg.row.fromAddr] }) }
                        }
                        Txt {
                            width: Math.max(0, parent.width - oname.width - Theme.s2)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            visible: !msg.row.mine && msg.row.fromAddr !== oname.text
                            text: msg.row.fromAddr
                            color: Theme.textFaint; font.pixelSize: Theme.fsSmall
                            anchors.baseline: oname.baseline
                        }
                    }
                    Txt {
                        width: parent.width; elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: msg.m ? "to " + rd.people(msg.m.to) + (msg.m.cc.length ? " · cc " + rd.people(msg.m.cc) : "")
                                    : msg.row.to && msg.row.to.length ? "to " + msg.row.to.join(", ") : ""
                        color: Theme.textFaint; font.pixelSize: Theme.fsSmall
                    }
                }
                Row {
                    id: oright
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Txt { anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.s2
                        text: rd.when(msg.row.date); color: Theme.textMuted; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                    IconButton { compact: true; icon: "arrow-bend-up-left"; tip: "reply"; enabled: !!msg.m; onClicked: rd.replyBox.begin(msg.m, "reply") }
                    IconButton { compact: true; icon: "arrow-bend-up-right"; tip: "forward"; enabled: !!msg.m; onClicked: rd.replyBox.begin(msg.m, "forward") }
                    IconButton { compact: true; icon: "browser"; visible: msg.hasHtml && rd.width > Theme.px(560); tip: "open in the browser"; onClicked: rd.openInBrowser(msg.m) }
                }
            }

            Column {
                x: msg.indent
                width: parent.width - msg.indent
                spacing: Theme.s3

                // an invitation
                Rectangle {
                    visible: !!msg.m && !!msg.m.invite && !!msg.m.invite.title
                    width: parent.width
                    height: Theme.px(56)
                    radius: Theme.rControl
                    color: Theme.soft(Theme.tertiary, 0.12)
                    border.width: 1
                    border.color: Theme.soft(Theme.tertiary, 0.45)
                    readonly property bool added: !!msg.m && !!msg.m.invite && !!rd.app.addedEvents[msg.m.invite.uid || msg.m.invite.title]
                    Icon { id: ii; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "calendar-plus"; size: Theme.px(20); color: Theme.tertiary }
                    Column {
                        anchors.left: ii.right; anchors.leftMargin: Theme.s3
                        anchors.right: addB.left; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(2)
                        Txt { width: parent.width; elide: Text.ElideRight; text: msg.m && msg.m.invite ? msg.m.invite.title : ""; font.weight: Theme.wStrong }
                        Txt { width: parent.width; elide: Text.ElideRight
                            text: msg.m && msg.m.invite ? rd.whenInvite(msg.m.invite) + (msg.m.invite.location ? " · " + msg.m.invite.location : "") : ""
                            color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    }
                    Button {
                        id: addB
                        anchors.right: parent.right; anchors.rightMargin: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        kind: parent.added ? "plain" : "primary"
                        icon: parent.added ? "check" : "plus"
                        text: parent.added ? "in the calendar" : "add to calendar"
                        enabled: !parent.added && rd.cal.available
                        onClicked: rd.app.addInvite(msg.m)
                    }
                }

                // pictures from the web are held back
                Rectangle {
                    visible: !!msg.m && msg.m.remoteBlocked > 0 && !(rd.plain && msg.hasHtml)
                    width: parent.width
                    height: Theme.px(34)
                    radius: Theme.rControl
                    color: Theme.inner
                    Icon { id: pi; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "image-broken"; size: Theme.px(14); color: Theme.textMuted }
                    Txt { anchors.left: pi.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        anchors.right: allowB.left; anchors.rightMargin: Theme.s2; elide: Text.ElideRight
                        text: msg.m ? (msg.m.remoteBlocked === 1 ? "1 picture from the web held back" : msg.m.remoteBlocked + " pictures from the web held back") : ""
                        color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    Button { id: allowB; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; compact: true
                        text: "show for this sender"; onClicked: rd.app.allowRemote(msg.m.from[0] ? msg.m.from[0].addr : "") }
                }

                // not in English: a chip to translate it, the translation in a card above the original
                Item {
                    readonly property var tr: rd.app.mailAi.translations[msg.key] || rd.app.mailAi.translation(msg.key)
                    readonly property bool offer: !!msg.m && Ai.can["mail.translate"] && (!tr || !!tr.hidden) && rd.app.mailAi.foreign(msg.m.text)
                    readonly property bool shown: !!tr && !tr.hidden
                    visible: offer || shown
                    width: parent.width
                    height: shown ? trCard.implicitHeight : offer ? trChip.implicitHeight : 0
                    AiChip { id: trChip; visible: parent.offer && !parent.shown; icon: "translate"; text: "translate"; sub: "into English"; compact: true
                             onAccepted: rd.app.mailAi.translate(msg.key, msg.m.text) }
                    AiCard {
                        id: trCard
                        visible: parent.shown
                        width: parent.width
                        title: "in English"
                        icon: "translate"
                        collapsible: !!parent.tr && !parent.tr.busy && !!parent.tr.text
                        busy: !!parent.tr && !!parent.tr.busy && !parent.tr.text
                        busyText: "translating"
                        text: parent.tr && parent.tr.text || ""
                        error: parent.tr && parent.tr.error || ""
                        model: parent.tr && parent.tr.model || Ai.label(Ai.model("translate"))
                        seconds: parent.tr && parent.tr.seconds !== undefined ? parent.tr.seconds : -1
                        closable: true
                        onStop: rd.app.mailAi.untranslate(msg.key)
                        onClosed: rd.app.mailAi.untranslate(msg.key)
                    }
                }

                // still on its way: the start of it, quietly, where the text will be
                Txt {
                    visible: !msg.m || !body.measured
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: msg.row.snippet || "opening…"
                    color: Theme.textFaint
                }
                Item {
                    width: parent.width
                    height: msg.m ? body.implicitHeight : 0
                    visible: !!msg.m
                    MailView {
                        id: body
                        width: parent.width
                        body: !msg.m ? "" : msg.hasHtml && !rd.plain ? msg.m.html : msg.m.textHtml
                        // a newsletter or receipt keeps its white page; HTML that's just text takes the theme
                        paper: msg.hasHtml && !rd.plain && msg.m.designed
                        themed: msg.hasHtml && !rd.plain && !msg.m.designed
                        remote: !!msg.m && rd.app.remoteFor(msg.m.from[0] ? msg.m.from[0].addr : "")
                        base: msg.m ? msg.m.base : ""
                        onHoveredLinkChanged: { rd.hoveredLink = hoveredLink; if (hoveredLink.length) rd.lastView = body }
                        onLinkClicked: (url) => url.startsWith("mailto:") ? rd.app.compose({ to: [decodeURIComponent(url.slice(7).split("?")[0])] }) : Os.openUrl(url)
                    }
                    // the wheel scrolls the reader, not the page (which is as tall as it is)
                    Item { anchors.fill: body; SmoothScroll { flickable: flick }
                        HoverHandler { onHoveredChanged: if (hovered) rd.lastView = body } }
                }

                Attachments {
                    visible: !!msg.m && msg.m.attachments.length > 0
                    width: parent.width
                    app: rd.app
                    message: msg.m
                }
                Txt {
                    visible: !!msg.m && !!msg.m.unsubscribe && msg.last
                    text: "<a href=\"" + (msg.m ? msg.m.unsubscribe : "") + "\">unsubscribe</a>"
                    textFormat: Text.StyledText
                    linkColor: Theme.textFaint
                    color: Theme.textFaint; font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption
                    onLinkActivated: (l) => Os.openUrl(l)
                }
            }
        }
    }
}
