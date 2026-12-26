import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer
import "attach.js" as Attach

// The messages of a folder, newest first, under day headings: who, when, the subject and a line
// of it, the files it carries as chips; unread ones marked. Chips filter (unread, starred, with an invitation); scrolling to the
// end loads more.
Item {
    id: ml
    required property var app

    function step(d) {
        const items = app.items;
        if (!items.length) return;
        const i = app.openItem ? items.findIndex(x => app.isOpen(x)) : -1;
        const j = Math.max(0, Math.min(items.length - 1, i + d));
        app.read(items[j]);
        list.positionViewAtIndex(j, ListView.Contain);
    }
    function dayHead(iso) {
        const d = new Date(iso), t = app.today;
        const d0 = new Date(d.getFullYear(), d.getMonth(), d.getDate()), t0 = new Date(t.getFullYear(), t.getMonth(), t.getDate());
        const days = Math.round((t0 - d0) / 86400000);
        return days <= 0 ? "TODAY" : days === 1 ? "YESTERDAY" : days < 7 ? "THIS WEEK" : days < 31 ? "THIS MONTH" : "EARLIER";
    }
    function when(iso) {
        const d = new Date(iso), t = app.today;
        if (app.sameDay(d, t)) return Qt.formatTime(d, "HH:mm");
        if (t - d < 6 * 86400000) return Qt.formatDate(d, "ddd");
        return Qt.formatDate(d, d.getFullYear() === t.getFullYear() ? "d MMM" : "d MMM yy");
    }

    Row {
        id: chips
        width: parent.width
        spacing: Theme.px(6)
        Repeater {
            model: [["all", "all"], ["unread", "unread"], ["starred", "starred"], ["invite", "has event"]]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: ml.app.chip === modelData[0]
                width: cl.implicitWidth + Theme.s3 * 2
                height: Theme.px(26)
                radius: Theme.px(13)
                color: on ? Theme.selBg : chm.containsMouse ? Theme.hoverBg : Theme.inner
                border.width: on ? Theme.px(2) : 0
                border.color: Theme.primary
                Txt { id: cl; anchors.centerIn: parent; text: Theme.cap(modelData[1]); color: parent.on ? Theme.textPrimary : Theme.textMuted
                    font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                MouseArea { id: chm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { ml.app.chip = modelData[0]; ml.app.closeThread(); ml.app.loadList() } }
            }
        }
    }
    Txt {
        visible: ml.app.query.length > 0
        anchors.top: chips.bottom; anchors.topMargin: Theme.s2
        width: parent.width
        elide: Text.ElideRight
        text: "searching “" + ml.app.query + "” in " + ml.app.folderName + " · " + ml.app.total + " found"
        color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
    }

    // ── since this morning (local AI): today's inbox as up to three lines, each opening its message
    readonly property var dg: ml.app.mailAi.digest
    readonly property bool showDigest: Ai.can["mail.digest"] && !!dg && (dg.offer || dg.busy || (dg.items || []).length > 0) && ml.app.chip === "all" && !ml.app.query.length
                                       && (ml.app.acct === "*" || ml.app.folderInfo.role === "inbox")
    Rectangle {
        id: digest
        visible: ml.showDigest
        anchors.top: chips.bottom
        anchors.topMargin: Theme.s2
        width: parent.width - Theme.px(6)
        height: visible ? dcol.implicitHeight + Theme.px(18) : 0
        radius: Theme.rounding
        color: Theme.aiFill
        border.width: 1
        border.color: Theme.aiCardEdge
        Column {
            id: dcol
            x: Theme.px(10); y: Theme.px(9)
            width: parent.width - Theme.px(20)
            spacing: Theme.px(6)
            Item {
                width: parent.width; height: Theme.px(16)
                Row { spacing: Theme.px(6); anchors.verticalCenter: parent.verticalCenter
                    AiMark { size: Theme.px(12); anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: "SINCE THIS MORNING"; color: Theme.ai; font.pixelSize: Theme.fs(10); font.weight: Theme.wStrong; font.letterSpacing: Theme.fs(10) * 0.14; anchors.verticalCenter: parent.verticalCenter } }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(4)
                    Icon { name: "lock-simple"; size: Theme.px(10); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: ml.dg ? ml.dg.count + (ml.dg.count === 1 ? " message" : " messages") + (ml.dg.seconds ? " · " + ml.dg.seconds.toFixed(1) + " s" : "") : ""
                          color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
                    // read it again: the model's pick of today's mail, made anew
                    Item {
                        visible: !!ml.dg && !ml.dg.busy && !ml.dg.offer
                        width: Theme.px(18); height: Theme.px(18); anchors.verticalCenter: parent.verticalCenter
                        Icon { anchors.centerIn: parent; name: "arrows-clockwise"; size: Theme.px(12); color: rgm.containsMouse ? Theme.ai : Theme.textFaint }
                        MouseArea { id: rgm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: ml.app.mailAi.requestDigest(ml.app.items, true, true) }
                        Tip { target: rgm; text: "read today's mail again" }
                    } }
            }
            AiChip { visible: !!ml.dg && !!ml.dg.offer; icon: "list-magnifying-glass"; text: "read today's mail"; compact: true
                     onAccepted: ml.app.mailAi.requestDigest(ml.app.items, true) }
            AiThinking { visible: !!ml.dg && !!ml.dg.busy; width: parent.width; text: "reading today's mail"; onStop: ml.app.mailAi.stopDigest() }
            Repeater {
                model: ml.dg && !ml.dg.busy && !ml.dg.offer ? ml.dg.items || [] : []
                delegate: Item {
                    id: dl
                    required property var modelData
                    width: dcol.width; height: Theme.px(26)
                    readonly property string word: modelData.kind === "reply" ? "needs a reply" : modelData.kind === "event" ? "event" : "to know"
                    Rectangle { anchors.fill: parent; anchors.margins: -Theme.px(3); radius: Theme.rControl; color: dlm.containsMouse ? Theme.hoverBg : "transparent" }
                    Icon { id: di; anchors.verticalCenter: parent.verticalCenter; size: Theme.px(13); color: Theme.textMuted
                           name: dl.modelData.kind === "reply" ? "chat-circle-text" : dl.modelData.kind === "event" ? "calendar-blank" : "eye" }
                    Txt { id: dw; anchors.left: di.right; anchors.leftMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
                          text: dl.word; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall }
                    Txt { anchors.left: dw.right; anchors.leftMargin: Theme.px(6); anchors.right: dact.left; anchors.rightMargin: Theme.px(6)
                          anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText
                          text: "· " + dl.modelData.text; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
                    MouseArea { id: dlm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ml.app.read(dl.modelData.item, true) }
                    AiChip {
                        id: dact
                        visible: dl.modelData.kind !== "know"
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true; implicitHeight: Theme.px(22)
                        icon: dl.modelData.kind === "reply" ? "pencil-simple" : "calendar-plus"
                        text: dl.modelData.kind === "reply" ? "draft" : "add"
                        onAccepted: {
                            if (dl.modelData.kind === "reply") { ml.app.read(dl.modelData.item, true); Qt.callLater(() => ml.app.reply(false)) }
                            else ml.app.mailAi.addEvent({ title: dl.modelData.title || dl.modelData.text, date: dl.modelData.date || Qt.formatDate(new Date(), "yyyy-MM-dd"),
                                                          start: dl.modelData.start || "" }, "digest")
                        }
                    }
                }
            }
        }
    }

    // a quiet refresh keeps the place in the list
    property real keepY: -1
    Connections {
        target: ml.app
        function onRefreshing() { ml.keepY = list.contentY }
        function onItemsChanged() { if (ml.keepY >= 0) { const y = ml.keepY; ml.keepY = -1; Qt.callLater(() => list.contentY = y) } }
    }

    ListView {
        id: list
        anchors.top: digest.visible ? digest.bottom : chips.bottom
        anchors.topMargin: ml.app.query.length ? Theme.px(30) : Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        spacing: Theme.px(2)
        model: ml.app.items
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        reuseItems: true
        onAtYEndChanged: if (atYEnd && count > 0 && count < ml.app.total && !ml.app.listing) ml.app.loadList(true)

        delegate: Column {
            id: row
            required property var modelData
            required property int index
            readonly property string head: ml.dayHead(modelData.date)
            readonly property bool showHead: index === 0 || ml.dayHead(ml.app.items[index - 1] ? ml.app.items[index - 1].date : "") !== head
            readonly property bool on: ml.app.isOpen(modelData)
            readonly property int count: modelData.count || 1
            width: list.width - Theme.px(6)
            Txt {
                visible: row.showHead
                height: visible ? Theme.px(26) : 0
                verticalAlignment: Text.AlignBottom
                bottomPadding: Theme.px(5)
                leftPadding: Theme.s1
                text: row.head
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 1
            }
            Rectangle {
                id: card
                readonly property var files: row.modelData.files || []
                width: parent.width
                height: Theme.px(74) + (files.length ? Theme.px(30) : 0)
                radius: Theme.rControl
                color: row.on ? Theme.selBg : rm.containsMouse ? Theme.hoverBg : "transparent"
                Avatar {
                    id: av
                    x: Theme.s2; y: Theme.s2
                    name: row.modelData.from
                    key: row.modelData.fromAddr
                }
                Column {
                    anchors.left: av.right; anchors.leftMargin: Theme.s2
                    anchors.right: parent.right; anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(3)
                    Item {
                        width: parent.width; height: fromT.implicitHeight
                        Txt {
                            id: fromT
                            width: Math.min(implicitWidth, parent.width - whenT.width - dot.width - countT.width - Theme.s2 * 3)
                            // a conversation: who's in it (Gmail's "Pertti, me"), how many after it
                            text: ml.app.folderInfo.role === "sent" || ml.app.folderInfo.role === "drafts" ? "to " + (row.modelData.to[0] || "")
                                : row.count > 1 && row.modelData.people && row.modelData.people.length ? row.modelData.people.join(", ") : row.modelData.from
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody
                            font.weight: row.modelData.seen ? Theme.wStrong : Theme.wHeavy
                        }
                        Txt { id: countT; anchors.left: fromT.right; anchors.leftMargin: row.count > 1 ? Theme.px(6) : 0; anchors.baseline: fromT.baseline
                            text: row.count > 1 ? row.count : ""; color: Theme.textFaint
                            font.family: Theme.font; font.styleName: ""; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                        Rectangle { id: dot; visible: !row.modelData.seen; anchors.left: countT.right; anchors.leftMargin: Theme.s1; anchors.verticalCenter: fromT.verticalCenter
                            width: Theme.px(7); height: width; radius: width / 2; color: Theme.primary }
                        Txt { id: whenT; anchors.right: parent.right; anchors.verticalCenter: fromT.verticalCenter
                            text: ml.when(row.modelData.date); color: row.modelData.seen ? Theme.textFaint : Theme.primary
                            font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                    }
                    Txt {
                        width: parent.width
                        text: row.modelData.subject
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.modelData.seen ? Theme.textBody : Theme.textPrimary
                        font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: row.modelData.seen ? Theme.wBody : Theme.wStrong
                    }
                    Row {
                        width: parent.width
                        spacing: Theme.px(5)
                        Txt {
                            width: parent.width - icons.width - Theme.px(5)
                            text: row.modelData.snippet
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
                        }
                        Row {
                            id: icons
                            spacing: Theme.px(4)
                            Icon { visible: row.modelData.invite; name: "calendar-plus"; size: Theme.px(12); color: Theme.tertiary }
                            Icon { visible: row.modelData.attach && !card.files.length; name: "paperclip"; size: Theme.px(12); color: Theme.textMuted }
                            Icon { visible: row.modelData.answered; name: "arrow-bend-up-left"; size: Theme.px(12); color: Theme.textMuted }
                            Icon { visible: row.modelData.flagged; name: "star"; weight: "fill"; size: Theme.px(12); color: Theme.yellow }
                        }
                    }
                    // the files, as Gmail's chips: the first two by name, then how many more
                    Row {
                        id: chipRow
                        visible: card.files.length > 0
                        topPadding: Theme.px(4)
                        spacing: Theme.px(5)
                        readonly property var files: card.files
                        readonly property int shown: files.length > 2 ? 2 : files.length
                        Repeater {
                            model: chipRow.files.slice(0, chipRow.shown)
                            delegate: Rectangle {
                                required property string modelData
                                width: Math.min(chipT.implicitWidth + chipI.width + Theme.px(22), (chipRow.parent.width - (chipRow.files.length > 2 ? Theme.px(40) : 0)) / chipRow.shown - Theme.px(5))
                                height: Theme.px(22)
                                radius: height / 2
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.hair
                                Icon { id: chipI; x: Theme.px(7); anchors.verticalCenter: parent.verticalCenter; name: Attach.icon(parent.modelData, ""); weight: "fill"; size: Theme.px(12); color: Attach.tint(parent.modelData, "") }
                                Txt { id: chipT; anchors.left: chipI.right; anchors.leftMargin: Theme.px(4); anchors.right: parent.right; anchors.rightMargin: Theme.px(8)
                                    anchors.verticalCenter: parent.verticalCenter; text: parent.modelData; elide: Text.ElideMiddle
                                    color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                            }
                        }
                        Rectangle {
                            visible: chipRow.files.length > 2
                            width: moreT.implicitWidth + Theme.px(14); height: Theme.px(22); radius: height / 2
                            color: Theme.inner
                            Txt { id: moreT; anchors.centerIn: parent; text: "+" + (chipRow.files.length - 2)
                                color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                        }
                    }
                }
                MouseArea {
                    id: rm
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => m.button === Qt.MiddleButton ? ml.app.act("seen", row.modelData) : ml.app.read(row.modelData)
                }
            }
        }

        footer: Item {
            width: list.width
            height: ml.app.listing || (list.count > 0 && list.count < ml.app.total) ? Theme.px(40) : Theme.px(8)
            Txt {
                anchors.centerIn: parent
                visible: ml.app.listing
                text: "loading…"
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
        }
    }

    Column {
        visible: !ml.app.items.length && !ml.app.listing
        anchors.centerIn: list
        spacing: Theme.s2
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: ml.app.mailError.length ? "envelope-simple" : "tray"; weight: "duotone"; size: Theme.px(40); color: Theme.textFaint }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(ml.width - Theme.s4 * 2, Theme.px(260))
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: ml.app.mailError.length ? ml.app.mailError : ml.app.query.length ? "No results" : ml.app.chip !== "all" ? "No " + ml.app.chip + " messages" : "No messages"
            color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsBody
        }
    }
}
