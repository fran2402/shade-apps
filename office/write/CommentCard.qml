import QtQuick
import Shade
import ShadeOffice

// A comment and its answers. `fresh`: one that is still being written.
Rectangle {
    id: c
    required property var app
    property var thread: ({ author: "", date: "", text: "", replies: [], id: -1 })
    property bool fresh: false
    property bool open: fresh
    signal done()
    height: col.height + Theme.px(20)
    radius: Theme.rControl
    color: Theme.soft(Theme.solidRaised, 0.42)
    border.width: 1
    border.color: open ? Theme.soft(Theme.primary, 0.6) : Theme.hair
    function begin() { open = true; words.text = ""; words.forceActiveFocus() }
    function when(d) { const t = new Date(d); if (isNaN(t)) return ""; return t.toDateString() === new Date().toDateString() ? Qt.formatTime(t, "HH:mm") : (Date.now() - t < 6 * 864e5 ? Qt.formatDateTime(t, "ddd HH:mm") : Qt.formatDate(t, "d MMM yyyy")) }
    function send() {
        const t = words.text.trim();
        if (!t.length) { close(); return }
        app.run(fresh ? "review.newComment" : "review.reply", fresh ? { text: t } : { id: thread.id, text: t }, () => { words.text = ""; c.close() });
    }
    function close() { if (!fresh) open = false; done() }
    MouseArea { anchors.fill: parent; enabled: !c.fresh; cursorShape: Qt.PointingHandCursor; onClicked: c.app.goTo(c.thread.anchor) }
    Column {
        id: col
        x: Theme.px(10); y: Theme.px(10)
        width: parent.width - 2 * x
        spacing: Theme.px(8)
        Repeater {
            model: c.fresh ? [] : [c.thread].concat(c.thread.replies)
            delegate: Column {
                id: one
                required property var modelData
                required property int index
                width: col.width
                spacing: Theme.px(3)
                Item {
                    width: parent.width; height: who.height
                    Txt { id: who; text: one.modelData.author || "Someone"; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy; width: Math.min(implicitWidth, parent.width - Theme.px(90)); elide: Text.ElideRight }
                    Txt { anchors.left: who.right; anchors.leftMargin: Theme.px(6); anchors.baseline: who.baseline; text: c.when(one.modelData.date); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                    SmallButton { visible: one.index === 0; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "check"; tip: "resolve"; onClicked: c.app.run("review.resolveComment", { id: c.thread.id, value: true }) }
                }
                Txt { width: parent.width; wrapMode: Text.Wrap; text: one.modelData.text; textFormat: Text.PlainText; color: Theme.textBody; font.pixelSize: Theme.fsSmall; lineHeight: 1.2 }
            }
        }
        Txt { visible: !c.open; text: "Reply"; color: replyArea.containsMouse ? Qt.lighter(Theme.primary, 1.15) : Theme.primary; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
              MouseArea { id: replyArea; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.begin() } }
        Rectangle {
            visible: c.open
            width: parent.width
            height: words.height + Theme.px(12)
            radius: Theme.rControl
            color: Qt.rgba(0, 0, 0, 0.22)
            border.width: 1; border.color: words.activeFocus ? Theme.primary : Theme.line
            TextEdit {
                id: words
                x: Theme.px(7); y: Theme.px(6)
                width: parent.width - 2 * x
                height: Math.max(Theme.px(32), implicitHeight)
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: Theme.textPrimary
                selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
                font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall
                Accessible.name: c.fresh ? "Comment" : "Reply"
                Keys.onPressed: (e) => { if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { e.accepted = true; c.send() } else if (e.key === Qt.Key_Escape) { e.accepted = true; c.close(); c.app.back() } }
                Txt { visible: !words.length; text: c.fresh ? "Add a comment" : "Reply"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            }
        }
        Row {
            visible: c.open
            spacing: Theme.px(6)
            Button { compact: true; kind: "primary"; text: c.fresh ? "comment" : "reply"; tip: "Ctrl+Enter"; onClicked: c.send() }
            Button { compact: true; text: "cancel"; onClicked: { c.close(); c.app.back() } }
        }
    }
}
