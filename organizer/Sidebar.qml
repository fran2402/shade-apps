import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// The month (days with events dotted; a click shows that week), the mail folders of the account
// (or all inboxes), the calendars to show and the task lists.
Item {
    id: sb
    required property var app
    required property var cal
    property date month: new Date(app.today.getFullYear(), app.today.getMonth(), 1)

    readonly property var roleIcons: ({ inbox: "tray", starred: "star", drafts: "note-pencil", sent: "paper-plane-tilt",
                                         archive: "archive", all: "envelope-simple-open", junk: "warning-octagon", trash: "trash" })

    Flickable {
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}

        Column {
            id: col
            width: parent.width - Theme.px(6)
            spacing: Theme.px(4)

            // ── the month
            Item {
                width: parent.width
                height: Theme.px(26)
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Qt.formatDate(sb.month, "MMMM").toUpperCase()
                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; font.letterSpacing: 1
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Txt { anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.s1; text: sb.month.getFullYear()
                        color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                    IconButton { compact: true; icon: "caret-left"; implicitHeight: Theme.px(22); onClicked: sb.month = new Date(sb.month.getFullYear(), sb.month.getMonth() - 1, 1) }
                    IconButton { compact: true; icon: "caret-right"; implicitHeight: Theme.px(22); onClicked: sb.month = new Date(sb.month.getFullYear(), sb.month.getMonth() + 1, 1) }
                }
            }
            Grid {
                id: grid
                columns: 7
                width: parent.width
                readonly property real cell: width / 7
                readonly property date first: { const d = new Date(sb.month); d.setDate(1 - (d.getDay() + 6) % 7); return d }
                Repeater {
                    model: ["M", "T", "W", "T", "F", "S", "S"]
                    delegate: Txt {
                        required property string modelData
                        width: grid.cell; height: Theme.px(20)
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: modelData; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                    }
                }
                Repeater {
                    model: 42
                    delegate: Rectangle {
                        required property int index
                        readonly property date day: new Date(grid.first.getFullYear(), grid.first.getMonth(), grid.first.getDate() + index)
                        readonly property bool inMonth: day.getMonth() === sb.month.getMonth()
                        readonly property bool isToday: sb.app.sameDay(day, sb.app.today)
                        readonly property bool inWeek: sb.app.view === "calendar" && (sb.app.calMode === "week" ? day >= sb.app.weekStart && day < new Date(sb.app.weekStart.getTime() + 7 * 86400000)
                                                                     : sb.app.calMode === "day" && sb.app.sameDay(day, sb.app.selected))
                        readonly property bool busy: sb.cal.events.length >= 0 && sb.cal.eventsOn(day).length > 0
                        visible: index < 35 || new Date(grid.first.getFullYear(), grid.first.getMonth(), grid.first.getDate() + 35).getMonth() === sb.month.getMonth()
                        width: grid.cell
                        height: Theme.px(26)
                        radius: Theme.px(3)
                        color: isToday ? Theme.primary : inWeek ? Theme.selBg : dm.containsMouse ? Theme.hoverBg : "transparent"
                        Txt {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -Theme.px(1)
                            text: parent.day.getDate()
                            color: parent.isToday ? Theme.primaryInk : !parent.inMonth ? Theme.tick : (parent.day.getDay() % 6 === 0 ? Theme.secondary : Theme.textPrimary)
                            font.family: Theme.font; font.pixelSize: Theme.fsSmall
                            font.weight: parent.isToday ? Theme.wHeavy : Theme.wBody
                        }
                        Rectangle {
                            visible: parent.busy && !parent.isToday
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(2)
                            width: Theme.px(3); height: width; radius: width / 2
                            color: Theme.tertiary
                        }
                        MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { sb.app.showDay(parent.day); sb.app.setCalMode(sb.app.calMode === "day" ? "day" : "week") } }
                    }
                }
            }

            Item { width: 1; height: Theme.s2 }
            Divider { width: parent.width }
            Item { width: 1; height: Theme.s1 }

            // ── mail
            Section {
                width: parent.width
                icon: "envelope-simple"; text: "mail"
                context: sb.app.accounts.length > 1 ? "" : (sb.app.mailError.length ? "not set up" : "")
            }
            Drop {
                visible: sb.app.accounts.length > 1
                width: parent.width
                options: [{ text: "All inboxes", value: "*" }].concat(sb.app.accounts.map(a => ({ text: a.email || a.name, value: a.id })))
                current: sb.app.acct === "*" ? "All inboxes" : sb.app.acctInfo ? (sb.app.acctInfo.email || sb.app.acctInfo.name) : ""
                onPicked: (i, v) => sb.app.pick(v, "INBOX")
            }
            Txt {
                visible: sb.app.mailError.length > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: sb.app.mailError + ". The organizer uses Herald's accounts (~/.herald/conf.yaml)."
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
            Repeater {
                model: sb.app.acct === "*" ? [{ path: "INBOX", name: "Inbox", role: "inbox", unread: Object.values(sb.app.unread).reduce((a, b) => a + b, 0) }]
                     : (sb.app.folders[sb.app.acct] || []).filter(f => f.role && f.role !== "all" || sb.showAll)
                delegate: Folder { required property var modelData; info: modelData }
            }
            // the rest of the folders, folded
            Rectangle {
                visible: sb.app.acct !== "*" && (sb.app.folders[sb.app.acct] || []).some(f => !f.role || f.role === "all")
                width: parent.width; height: Theme.px(26); radius: Theme.rControl
                color: mf.containsMouse ? Theme.hoverBg : "transparent"
                Row {
                    x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2
                    Icon { name: sb.showAll ? "caret-up" : "caret-down"; size: Theme.px(12); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: sb.showAll ? "Fewer folders" : "All folders"; font.weight: Theme.wStrong; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall }
                }
                MouseArea { id: mf; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sb.showAll = !sb.showAll }
            }
            // the mail coming down to this computer, the first time
            Txt {
                readonly property var m: sb.app.mirror[sb.app.acct === "*" ? (sb.app.accounts[0] || {}).id : sb.app.acct] || null
                visible: !!m && m.total > 0 && m.done < m.total
                x: Theme.s2
                width: parent.width - Theme.s2 * 2
                elide: Text.ElideRight
                text: m ? "downloading mail · " + Math.floor(100 * m.done / m.total) + "% · " + Math.round(m.left / 1048576) + " MB to go" : ""
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
            }

            Item { width: 1; height: Theme.s2 }
            Divider { width: parent.width }
            Item { width: 1; height: Theme.s1 }

            // ── calendars
            Section {
                width: parent.width
                icon: "calendar-blank"; text: "calendars"
                context: !sb.cal.available ? "needs chroncal" : ""
                IconButton { visible: sb.cal.available; compact: true; implicitHeight: Theme.px(22); icon: "arrows-clockwise"
                    enabled: !sb.cal.syncing; tip: sb.cal.syncing ? "syncing…" : "sync with the server"; onClicked: sb.cal.sync() }
            }
            Repeater {
                model: sb.cal.calendars
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: sb.cal.shown(modelData.id) && sb.cal.hidden.length >= 0
                    width: col.width; height: Theme.px(28); radius: Theme.rControl
                    color: cm.containsMouse ? Theme.hoverBg : "transparent"
                    Rectangle {
                        id: box
                        x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(14); height: width; radius: Theme.px(3)
                        color: parent.on ? modelData.color : "transparent"
                        border.width: Theme.px(2); border.color: modelData.color
                        Icon { anchors.centerIn: parent; visible: parent.parent.on; name: "check"; size: Theme.px(10); color: Theme.base }
                    }
                    Txt {
                        anchors.left: box.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.name; elide: Text.ElideRight
                        color: parent.on ? Theme.textPrimary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody
                    }
                    MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sb.cal.toggle(modelData.id) }
                }
            }

            Item { width: 1; height: Theme.s2 }
            Divider { width: parent.width }
            Item { width: 1; height: Theme.s1 }

            // ── task lists: the calendars that hold tasks
            Section { width: parent.width; icon: "list-checks"; text: "task lists" }
            Repeater {
                model: {
                    const by = {};
                    for (const t of sb.cal.todos) if (!t.done) by[t.cal] = (by[t.cal] || 0) + 1;
                    return sb.cal.calendars.filter(c => by[c.id] !== undefined || sb.cal.todos.some(t => t.cal === c.id)).map(c => ({ c: c, open: by[c.id] || 0 }));
                }
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: sb.app.taskList === modelData.c.name
                    width: col.width; height: Theme.px(30); radius: Theme.rControl
                    color: on ? Theme.selBg : lm.containsMouse ? Theme.hoverBg : "transparent"
                    Icon { id: li; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: "list-bullets"; size: Theme.px(14); color: modelData.c.color }
                    Txt { anchors.left: li.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        text: modelData.c.name; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: parent.on ? Theme.wStrong : Theme.wBody }
                    Txt { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        text: modelData.open + " open"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
                    MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: sb.app.taskList = parent.on ? "" : modelData.c.name }
                }
            }
        }
    }
    property bool showAll: false

    component Folder: Rectangle {
        id: fr
        property var info
        readonly property bool on: sb.app.view === "mail" && (sb.app.acct === "*" ? info.role === "inbox" : sb.app.folder === info.path)
        readonly property int count: info.role === "inbox" ? (sb.app.acct === "*" ? info.unread : (sb.app.unread[sb.app.acct] !== undefined ? sb.app.unread[sb.app.acct] : info.unread || 0))
                                                           : info.role === "drafts" ? (info.total || 0) : (info.unread || 0)
        width: col.width
        height: Theme.px(30)
        radius: Theme.rControl
        color: on ? Theme.selBg : fm.containsMouse ? Theme.hoverBg : "transparent"
        Icon { id: fi; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: sb.roleIcons[fr.info.role] || "folder-simple"; size: Theme.px(15); color: fr.on ? Theme.primary : Theme.textMuted }
        Txt {
            anchors.left: fi.right; anchors.leftMargin: Theme.s2; anchors.right: cnt.left; anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            text: fr.info.role ? fr.info.role === "all" ? "All mail" : Theme.cap(fr.info.role) : fr.info.name
            elide: Text.ElideRight
            color: fr.on ? Theme.textPrimary : Theme.textBody; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: fr.on ? Theme.wStrong : Theme.wBody
        }
        Txt {
            id: cnt
            anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
            text: fr.count > 0 ? fr.count : ""
            color: fr.on ? Theme.primary : Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: fr.on ? Theme.wStrong : Theme.wBody
        }
        MouseArea {
            id: fm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: sb.app.acct === "*" ? sb.app.pick("*", "INBOX") : sb.app.pick(sb.app.acct, fr.info.path)
        }
    }
}
