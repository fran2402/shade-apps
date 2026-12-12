import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// The message open: what to do with it on top; the subject, who wrote to whom and when; an
// invitation (add it to the calendar); the text as Gmail shows it (MailView), formatted or plain;
// the attachments as cards that preview; a quick reply at the foot. The heading shows from the
// list's row at once, while the message itself is still on its way.
Item {
    id: rd
    required property var app
    required property var cal
    readonly property var m: app.message
    readonly property var item: app.openItem
    // the message answered for is the one open (not the one before, still on screen)
    readonly property bool fresh: !!m && !!item && m.uid === item.uid && m.acct === item.acct
    readonly property bool shown: fresh || !!item
    property bool plain: Store.flag("organizer/plain", false)
    readonly property bool hasHtml: fresh && m.html.length > 0
    onItemChanged: { flick.contentY = 0; scroller.stop() }

    function who(p) { return p ? (p.name ? p.name : p.addr) : "" }
    function people(list) { return list.map(p => p.name || p.addr).join(", ") }
    function bytes(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MB" : n > 1024 ? Math.round(n / 1024) + " KB" : n + " B" }
    function whenInvite(inv) {
        if (!inv || !inv.start) return "";
        const s = new Date(inv.start);
        if (inv.allday) return Qt.formatDate(s, "ddd d MMM") + " · all day";
        const e = inv.end ? new Date(inv.end) : null;
        return Qt.formatDate(s, "ddd d MMM") + " · " + Qt.formatTime(s, "HH:mm") + (e ? " – " + Qt.formatTime(e, "HH:mm") : "");
    }
    // the message as a file, for the browser
    function openInBrowser() {
        const f = Os.cacheDir("shade-organizer") + "/view.html";
        Os.write(f, "<!DOCTYPE html><meta charset='utf-8'><title>" + m.subject.replace(/</g, "&lt;") + "</title>" + m.html);
        Os.openUrl(f);
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.rounding
        color: Qt.rgba(1, 1, 1, 0.025)
        border.width: 1
        border.color: Theme.hair
    }

    Column {
        visible: !rd.shown
        anchors.centerIn: parent
        spacing: Theme.s2
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "envelope-simple-open"; weight: "duotone"; size: Theme.px(40); color: Theme.textFaint }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "no message open"; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsBody }
    }

    // ── what to do with it
    Flow {
        id: acts
        visible: rd.shown
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.s3
        spacing: Theme.px(4)
        IconButton { compact: true; icon: "arrow-left"; visible: rd.parent.width < Theme.px(640); tip: "back to the list"; onClicked: { rd.app.message = null; rd.app.openItem = null } }
        Button { compact: true; icon: "arrow-bend-up-left"; text: "reply"; tip: "reply (R)"; onClicked: rd.app.reply(false) }
        Button { compact: true; icon: "arrow-bend-double-up-left"; text: rd.width > Theme.px(620) ? "all" : ""; tip: "reply to all (Shift+R)"; onClicked: rd.app.reply(true) }
        Button { compact: true; icon: "arrow-bend-up-right"; text: rd.width > Theme.px(620) ? "forward" : ""; tip: "forward (F)"; onClicked: rd.app.forward() }
        Rectangle { width: 1; height: Theme.px(20); color: Theme.hair; y: Theme.px(4) }
        Button { compact: true; icon: "archive"; text: rd.width > Theme.px(520) ? "archive" : ""; tip: "archive (E)"; visible: rd.app.folderInfo.role !== "archive"; onClicked: rd.app.act("archive") }
        IconButton { compact: true; icon: "trash"; tip: "to the trash (Del)"; onClicked: rd.app.act("delete") }
        IconButton { compact: true; icon: "warning-octagon"; tip: "junk"; visible: rd.app.folderInfo.role !== "junk"; onClicked: rd.app.act("junk") }
        IconButton { compact: true; icon: "tray-arrow-up"; tip: "back to the inbox"; visible: ["archive", "junk", "trash", "all"].indexOf(rd.app.folderInfo.role) >= 0; onClicked: rd.app.act("inbox") }
        Rectangle { width: 1; height: Theme.px(20); color: Theme.hair; y: Theme.px(4) }
        IconButton { compact: true; icon: "star"; checked: !!rd.item && !!rd.item.flagged; tip: "star (S)"; onClicked: rd.app.act("flagged") }
        IconButton { compact: true; icon: "envelope-simple"; tip: "mark unread (U)"; onClicked: { rd.app.act("seen"); } }
        IconButton { compact: true; icon: "check-square"; tip: "make it a task"; onClicked: rd.app.taskFromMail() }
        IconButton { compact: true; icon: "browser"; visible: rd.hasHtml; tip: "open in the browser"; onClicked: rd.openInBrowser() }
        IconButton { compact: true; icon: rd.plain ? "text-aa" : "text-t"; visible: rd.hasHtml; checked: rd.plain; tip: rd.plain ? "formatted" : "plain text"
            onClicked: { rd.plain = !rd.plain; Store.setValue("organizer/plain", rd.plain) } }
    }

    Flickable {
        id: flick
        visible: rd.shown
        anchors.top: acts.bottom
        anchors.topMargin: Theme.s3
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: quick.top
        anchors.bottomMargin: Theme.s2
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s3
        contentHeight: art.implicitHeight + Theme.s3
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { id: scroller; flickable: flick }

        Column {
            id: art
            width: flick.width - Theme.px(8)
            spacing: Theme.s3

            Text {
                width: parent.width
                text: rd.fresh ? rd.m.subject : rd.item ? rd.item.subject || "" : ""
                wrapMode: Text.Wrap
                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsTitle + Theme.px(2); font.weight: Theme.wHeavy
            }
            Item {
                width: parent.width
                height: Math.max(av.height, hdr.implicitHeight)
                Avatar { id: av; name: rd.fresh ? (rd.m.from[0] ? rd.who(rd.m.from[0]) : "") : rd.item ? rd.item.from || "" : ""
                         key: rd.fresh ? (rd.m.from[0] ? rd.m.from[0].addr : "") : rd.item ? rd.item.fromAddr || "" : ""; size: Theme.px(38) }
                Column {
                    id: hdr
                    anchors.left: av.right; anchors.leftMargin: Theme.s3
                    anchors.right: dateT.left; anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: rd.fresh ? (rd.m.from[0] ? rd.who(rd.m.from[0]) + (rd.m.from[0].name ? "  ‹" + rd.m.from[0].addr + "›" : "") : "")
                            : rd.item && rd.item.from ? rd.item.from + (rd.item.fromAddr && rd.item.fromAddr !== rd.item.from ? "  ‹" + rd.item.fromAddr + "›" : "") : ""
                        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wHeavy
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: rd.app.compose({ to: [rd.fresh ? rd.m.from[0].addr : rd.item.fromAddr] }) }
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: rd.fresh ? "to " + rd.people(rd.m.to) + (rd.m.cc.length ? " · cc " + rd.people(rd.m.cc) : "") : rd.item && rd.item.to ? "to " + rd.item.to.join(", ") : ""
                        color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
                    }
                }
                Text {
                    id: dateT
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: rd.shown ? Qt.formatDateTime(new Date(rd.fresh ? rd.m.date : rd.item.date || ""), "ddd d MMM · HH:mm") : ""
                    color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
                }
            }

            // an invitation
            Rectangle {
                visible: rd.fresh && !!rd.m.invite && !!rd.m.invite.title
                width: parent.width
                height: Theme.px(56)
                radius: Theme.rControl
                color: Theme.soft(Theme.tertiary, 0.12)
                border.width: 1
                border.color: Theme.soft(Theme.tertiary, 0.45)
                readonly property bool added: !!rd.m && !!rd.m.invite && !!rd.app.addedEvents[rd.m.invite.uid || rd.m.invite.title]
                Icon { id: ii; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "calendar-plus"; size: Theme.px(20); color: Theme.tertiary }
                Column {
                    anchors.left: ii.right; anchors.leftMargin: Theme.s3
                    anchors.right: addB.left; anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Text { width: parent.width; elide: Text.ElideRight; text: rd.m && rd.m.invite ? rd.m.invite.title : ""
                        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wHeavy }
                    Text { width: parent.width; elide: Text.ElideRight
                        text: rd.m && rd.m.invite ? rd.whenInvite(rd.m.invite) + (rd.m.invite.location ? " · " + rd.m.invite.location : "") : ""
                        color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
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
                    onClicked: rd.app.addInvite()
                }
            }

            // pictures from the web are held back
            Rectangle {
                visible: rd.fresh && rd.m.remoteBlocked > 0 && !(rd.plain && rd.hasHtml)
                width: parent.width
                height: Theme.px(34)
                radius: Theme.rControl
                color: Theme.inner
                Icon { id: pi; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "image-broken"; size: Theme.px(14); color: Theme.textMuted }
                Text { anchors.left: pi.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                    text: rd.m ? rd.m.remoteBlocked + " pictures from the web held back" : ""; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
                Button { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; compact: true
                    text: "show for this sender"; onClicked: rd.app.allowRemote(rd.m.from[0] ? rd.m.from[0].addr : "") }
            }

            // still on its way: a quiet line where the text will be
            Text {
                visible: !rd.fresh || !body.measured
                text: "opening…"
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsBody
            }
            Item {
                width: parent.width
                height: body.implicitHeight
                visible: rd.fresh
                MailView {
                    id: body
                    width: parent.width
                    body: !rd.fresh ? "" : rd.hasHtml && !rd.plain ? rd.m.html : rd.m.textHtml
                    // a newsletter or receipt keeps its white page; HTML that's just text takes the theme
                    paper: rd.hasHtml && !rd.plain && rd.m.designed
                    themed: rd.hasHtml && !rd.plain && !rd.m.designed
                    remote: rd.fresh && rd.app.remoteFor(rd.m.from[0] ? rd.m.from[0].addr : "")
                    base: rd.fresh ? rd.m.base : ""
                    onLinkClicked: (url) => url.startsWith("mailto:") ? rd.app.compose({ to: [decodeURIComponent(url.slice(7).split("?")[0])] }) : Os.openUrl(url)
                }
                // the wheel scrolls the reader, not the page (which is as tall as it is)
                Item { anchors.fill: body; SmoothScroll { flickable: flick } }
            }

            Attachments {
                visible: rd.fresh && rd.m.attachments.length > 0
                width: parent.width
                app: rd.app
                message: rd.fresh ? rd.m : null
            }
            Text {
                visible: rd.fresh && !!rd.m.unsubscribe
                text: "<a href=\"" + (rd.m ? rd.m.unsubscribe : "") + "\">unsubscribe</a>"
                textFormat: Text.StyledText
                linkColor: Theme.textFaint
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
                onLinkActivated: (l) => Os.openUrl(l)
            }
        }
    }

    Rectangle {
        visible: body.hoveredLink.length > 0
        anchors.left: parent.left; anchors.leftMargin: Theme.s3
        anchors.bottom: quick.top; anchors.bottomMargin: Theme.px(4)
        width: Math.min(linkT.implicitWidth + Theme.s3 * 2, parent.width - Theme.s3 * 2)
        height: Theme.px(24)
        radius: Theme.rControl
        color: Theme.solidRaised
        border.width: 1; border.color: Theme.hair
        z: 2
        Text { id: linkT; anchors.fill: parent; anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3; verticalAlignment: Text.AlignVCenter
            text: body.hoveredLink; elide: Text.ElideMiddle; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
    }
    Shortcut { sequences: [StandardKey.Copy]; enabled: rd.fresh && !box.activeFocus; onActivated: body.copy() }

    // ── a quick reply
    Rectangle {
        id: quick
        visible: rd.fresh
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.s3
        height: visible ? box.implicitHeight + Theme.px(42) : 0
        radius: Theme.rControl
        color: Theme.inner
        border.width: box.activeFocus ? Theme.px(2) : 1
        border.color: box.activeFocus ? Theme.primary : Theme.hair
        TextEdit {
            id: box
            x: Theme.s3; y: Theme.s2
            width: parent.width - Theme.s3 * 2
            height: Math.max(Theme.px(44), Math.min(Theme.px(160), implicitHeight))
            wrapMode: TextEdit.Wrap
            color: Theme.textPrimary
            selectionColor: Theme.soft(Theme.primary, 0.4)
            font.family: Theme.font
            font.pixelSize: Theme.fsBody
            clip: true
            Text {
                visible: !box.text.length
                text: rd.m && rd.m.from[0] ? "reply to " + rd.who(rd.m.from[0]) + "…" : ""
                color: Theme.textFaint; font: box.font
            }
            Keys.onPressed: (e) => { if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { send.clicked(); e.accepted = true } }
        }
        Row {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.px(6)
            spacing: Theme.px(4)
            IconButton { compact: true; icon: "arrows-out-simple"; tip: "a full reply"; onClicked: { rd.app.reply(false); rd.app.composerText(box.text); box.text = "" } }
            IconButton { compact: true; icon: "arrow-bend-double-up-left"; tip: "reply to all"; onClicked: { rd.app.reply(true, box.text); box.text = "" } }
            Button { id: send; compact: true; kind: "primary"; icon: "paper-plane-tilt"; text: "send"; enabled: box.text.trim().length > 0
                tip: "Ctrl+Enter"; onClicked: { rd.app.reply(false, box.text); box.text = "" } }
        }
    }
}
