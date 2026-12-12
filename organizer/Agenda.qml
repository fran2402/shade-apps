import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOrganizer

// The next seven days, then the tasks: add one in words ("fri", "18 dec", "tomorrow" set the
// due date, "#list" the list), tick them off, the ones that came from mail say so.
Item {
    id: ag
    required property var app
    required property var cal
    signal openEvent(var ev)
    function focusTask() { taskField.input.forceActiveFocus() }

    readonly property string q: app.query.toLowerCase()
    readonly property var days: {
        const out = [];
        const t = app.today;
        for (let i = 0; i < 7; i++) {
            const d = new Date(t.getFullYear(), t.getMonth(), t.getDate() + i);
            const evs = cal.events.length >= 0 ? cal.eventsOn(d).filter(e => !q.length || (e.title + " " + e.location).toLowerCase().indexOf(q) >= 0) : [];
            if (evs.length || i === 0) out.push({ day: d, events: evs });
        }
        return out;
    }
    readonly property var tasks: cal.todos.filter(t => (!app.taskList.length || cal.calOf(t.cal).name === app.taskList)
                                                    && (!q.length || t.title.toLowerCase().indexOf(q) >= 0))

    function dayLabel(d) {
        const t = app.today;
        const n = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 86400000);
        return (n === 0 ? "TODAY · " + Qt.formatDate(d, "ddd d") : n === 1 ? "TOMORROW · " + Qt.formatDate(d, "ddd d") : Qt.formatDate(d, "ddd d MMM")).toUpperCase();
    }
    function dueLabel(s) {
        if (!s) return "";
        const m = s.match(/^(\d{4})-(\d\d)-(\d\d)/);
        const d = new Date(+m[1], +m[2] - 1, +m[3]), t = app.today;
        const n = Math.round((d - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 86400000);
        return n < 0 ? (n === -1 ? "yesterday" : -n + " days late") : n === 0 ? "today" : n === 1 ? "tomorrow" : n < 7 ? Qt.formatDate(d, "ddd") : Qt.formatDate(d, "d MMM");
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}

        Column {
            id: col
            width: flick.width - Theme.px(6)
            spacing: Theme.px(4)

            Section { width: parent.width; icon: "calendar-dots"; text: "agenda"; context: "next 7 days" }
            Text {
                visible: !ag.cal.available
                width: parent.width; wrapMode: Text.WordWrap
                text: "The calendar and tasks come from chroncal; it isn't installed."
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
            Repeater {
                model: ag.days
                delegate: Column {
                    required property var modelData
                    required property int index
                    width: col.width
                    spacing: Theme.px(3)
                    Item {
                        width: parent.width; height: Theme.px(26)
                        Text { id: dl; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(4); text: ag.dayLabel(modelData.day)
                            color: index === 0 ? Theme.primary : Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsCaption
                            font.weight: index === 0 ? Theme.wHeavy : Theme.wStrong; font.letterSpacing: 1 }
                        Rectangle { anchors.left: dl.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.verticalCenter: dl.verticalCenter; height: 1; color: Theme.hair }
                    }
                    Repeater {
                        model: modelData.events
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool past: modelData.end < ag.app.today && !modelData.allDay
                            width: col.width
                            height: Theme.px(40)
                            radius: Theme.rControl
                            color: em.containsMouse ? Theme.hoverBg : Theme.inner
                            opacity: past ? 0.5 : 1
                            Rectangle { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(3); height: parent.height - Theme.px(14); radius: 2; color: modelData.color }
                            Column {
                                x: Theme.px(20); anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - Theme.px(28)
                                Text { width: parent.width; elide: Text.ElideRight; text: modelData.title
                                    color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                                Text { width: parent.width; elide: Text.ElideRight
                                    text: (modelData.allDay ? "all day" : ag.app.hm(modelData.start) + " – " + ag.app.hm(modelData.end)) + (modelData.location ? " · " + modelData.location : "")
                                    color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
                            }
                            MouseArea { id: em; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ag.openEvent(modelData) }
                        }
                    }
                    // today: what's left of it
                    Row {
                        visible: index === 0
                        spacing: Theme.s2
                        readonly property var rest: modelData.events.filter(e => e.end > ag.app.today || e.allDay)
                        Rectangle { width: Theme.px(7); height: width; radius: width / 2; color: Theme.red; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: "now " + ag.app.hm(ag.app.today) + (parent.rest.length ? " · " + parent.rest.length + " more today" : " · nothing else today")
                            color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall
                        }
                    }
                }
            }

            Item { width: 1; height: Theme.s3 }
            Section {
                width: parent.width
                icon: "check-square"; text: "tasks"
                context: (ag.app.taskList.length ? ag.app.taskList + " · " : "") + ag.tasks.filter(t => !t.done).length + " open"
            }
            Field {
                id: taskField
                width: parent.width
                icon: "plus"
                placeholder: "add a task · “fri”, “18 dec” set a due date"
                enabled: ag.cal.available
                onAccepted: {
                    const t = text;
                    text = "";
                    ag.cal.addTask(t, { calendar: ag.app.taskList }, (ok) => { if (!ok) ag.app.notify(ag.cal.error) });
                }
                onEscaped: { text = ""; focus = false }
            }
            Text {
                visible: taskField.text.trim().length > 0
                width: parent.width
                readonly property var p: ag.cal.parseTask(taskField.text)
                text: "→ " + (p.title || "…") + (p.due ? " · due " + p.due : "") + (p.list ? " · in " + p.list : "")
                elide: Text.ElideRight
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption
            }
            Repeater {
                model: ag.tasks
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool late: !modelData.done && modelData.due && modelData.due < Qt.formatDate(ag.app.today, "yyyy-MM-dd")
                    readonly property string src: modelData.description.indexOf("from mail:") === 0 ? modelData.description.slice(10).split(" · ")[0].trim() : ""
                    width: col.width
                    height: Theme.px(src.length ? 46 : 36)
                    radius: Theme.rControl
                    color: tm.containsMouse ? Theme.hoverBg : "transparent"
                    Rectangle {
                        id: tick
                        x: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(16); height: width; radius: Theme.px(4)
                        color: modelData.done ? Theme.primary : "transparent"
                        border.width: Theme.px(2); border.color: modelData.done ? Theme.primary : Theme.tick
                        Icon { anchors.centerIn: parent; visible: modelData.done; name: "check"; size: Theme.px(11); color: Theme.primaryInk }
                        MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(6); cursorShape: Qt.PointingHandCursor; onClicked: ag.cal.setDone(modelData, !modelData.done) }
                    }
                    Column {
                        anchors.left: tick.right; anchors.leftMargin: Theme.s2
                        anchors.right: due.left; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(2)
                        Text { width: parent.width; elide: Text.ElideRight; text: modelData.title
                            font.strikeout: modelData.done
                            color: modelData.done ? Theme.textFaint : Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                        Row {
                            visible: parent.parent.src.length > 0
                            spacing: Theme.px(4)
                            Icon { name: "envelope-simple"; size: Theme.px(11); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                            Text { width: Math.min(implicitWidth, col.width - Theme.px(110)); elide: Text.ElideRight; text: parent.parent.parent.src
                                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
                        }
                    }
                    Text {
                        id: due
                        visible: !tdel.visible
                        anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        text: ag.dueLabel(modelData.due)
                        color: parent.late ? Theme.red : modelData.due === Qt.formatDate(ag.app.today, "yyyy-MM-dd") ? Theme.primary : Theme.textFaint
                        font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                    }
                    IconButton {
                        id: tdel
                        visible: tm.containsMouse || hovered
                        anchors.right: parent.right; anchors.rightMargin: Theme.px(2); anchors.verticalCenter: parent.verticalCenter
                        compact: true; implicitHeight: Theme.px(24); icon: "x"; tip: "delete the task"
                        onClicked: ag.cal.deleteTask(modelData)
                    }
                    MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton; z: -1 }
                }
            }
            Text {
                visible: ag.cal.available && !ag.tasks.length
                width: parent.width
                text: ag.q.length ? "no tasks match" : "nothing to do"
                color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
        }
    }
}
