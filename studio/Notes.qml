import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Notes pinned to places of the picture: kept in the file, never in an exported copy.
Item {
    id: n
    required property var app
    required property var board
    readonly property var list: app.doc.notes || []
    function open(i) { const p = pins.itemAt(i); if (p) card.show(p, i) }
    Repeater {
        id: pins
        model: n.list.length
        delegate: Rectangle {
            id: pin
            required property int index
            readonly property var m: n.list[index] || ({ at: [0, 0], text: "" })
            property var moved: null
            readonly property var p: moved || m.at
            x: (p[0] - n.board.origin.x) * n.board.zoom - width / 2
            y: (p[1] - n.board.origin.y) * n.board.zoom - height / 2
            width: Theme.px(26); height: width; radius: width / 2
            color: Theme.panelSolid
            border.width: Theme.px(2); border.color: Theme.primary
            Accessible.role: Accessible.Button
            Accessible.name: "Note: " + m.text
            Icon { anchors.centerIn: parent; name: "note"; size: Theme.px(14); color: Theme.textPrimary }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                property point from
                onPressed: (e) => from = Qt.point(e.x, e.y)
                onPositionChanged: (e) => { if (!pressed || (!pin.moved && Math.hypot(e.x - from.x, e.y - from.y) < Theme.px(5))) return; const q = mapToItem(n, e.x, e.y), c = n.board.toCanvas(q.x, q.y); pin.moved = [Math.round(c.x), Math.round(c.y)] }
                onReleased: { if (pin.moved) n.app.run("notes.set", { index: pin.index, x: pin.moved[0], y: pin.moved[1] }, () => pin.moved = null) }
                onClicked: if (!pin.moved) card.show(pin, pin.index)
            }
            KeyTarget { onGo: card.show(pin, pin.index) }
            Tip { target: area; text: pin.m.text.length ? pin.m.text.slice(0, 120) : "Empty note" }
        }
    }
    Popup {
        id: card
        property int index: -1
        property string was
        function show(item, i) { index = i; was = n.list[i].text; words.text = was; const p = item.mapToItem(parent, item.width, 0); x = p.x + Theme.s2; y = p.y; open(); words.forceActiveFocus() }
        width: Theme.px(260)
        padding: Theme.s3
        onClosed: { if (index >= 0 && words.text !== was) n.app.run("notes.set", { index: index, text: words.text }); index = -1; n.app.back(true) }
        contentItem: Column {
            spacing: Theme.s2
            Rectangle {
                width: parent.width; height: Math.max(Theme.px(80), Math.min(Theme.px(220), words.implicitHeight))
                radius: Theme.rControl; color: Theme.inner; border.width: 1; border.color: words.activeFocus ? Theme.primary : Theme.line
                C.ScrollView { anchors.fill: parent; C.TextArea { id: words; property bool keyTarget: true; wrapMode: TextEdit.Wrap; color: Theme.textPrimary; selectionColor: Theme.selBg; selectedTextColor: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; background: null; Accessible.name: "Note"; Keys.onEscapePressed: card.close() } }
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.s2
                Button { compact: true; icon: "trash"; text: "delete"; onClicked: { const i = card.index; card.index = -1; card.close(); n.app.run("notes.delete", { index: i }) } }
                Button { compact: true; kind: "primary"; icon: "check"; text: "Done"; onClicked: card.close() }
            }
        }
    }
}
