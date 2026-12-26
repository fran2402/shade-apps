import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Under the canvas, as in Photoshop and Illustrator: zoom, artboards, the document's facts, and
// while the pointer is on it what the tool in hand does.
Item {
    id: s
    required property var app
    required property var board
    readonly property var doc: app.doc
    readonly property var boards: doc.boards || []
    // (from the left, then downwards, however they lie in the stack)
    readonly property var order: boards.slice().sort((a, b) => a.box[1] - b.box[1] || a.box[0] - b.box[0])
    readonly property int now: order.findIndex(b => b.id === doc.board)
    function step(by) { if (order.length) s.app.goBoard(order[(Math.max(0, now) + by + order.length) % order.length]) }
    height: Theme.px(28)
    Rectangle { width: parent.width; height: 1; color: Theme.line }
    component Gap: Rectangle { width: 1; height: Theme.px(14); anchors.verticalCenter: parent.verticalCenter; color: Theme.line }
    Row {
        id: left
        x: Theme.px(6)
        height: parent.height
        spacing: Theme.px(4)
        SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "minus"; tip: "Zoom Out (Ctrl+-)"; onClicked: s.board.zoomTo(s.board.zoom / 1.25) }
        ValueBox { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(58); color: "transparent"; size: Theme.fsSmall; name: "Zoom level"; text: s.app.percent(s.board.zoom); onTyped: (n) => { if (n.length && n[0] > 0) s.board.zoomTo(n[0] / 100) } }
        SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "plus"; tip: "Zoom In (Ctrl+=)"; onClicked: s.board.zoomTo(s.board.zoom * 1.25) }
        SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "corners-out"; tip: s.boards.length ? "Fit Artboard in Window (Ctrl+0)" : "Fit on Screen (Ctrl+0)"; on: s.board.fitted; onClicked: s.board.fit(true) }
        Gap {}
        Row {
            visible: s.boards.length > 0
            height: parent.height
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "caret-left"; tip: "Previous Artboard"; enabled: s.boards.length > 1; onClicked: s.step(-1) }
            Item {
                width: Math.min(Theme.px(150), nm.implicitWidth + Theme.px(12)); height: parent.height
                Txt { id: nm; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - Theme.px(8)); elide: Text.ElideRight; textFormat: Text.PlainText; text: s.now < 0 ? s.boards.length + " Artboards" : s.order[s.now].name; font.pixelSize: Theme.fsSmall }
                MouseArea { id: na; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.app.offerBoards(nm, s.order) }
                KeyTarget { onGo: s.app.offerBoards(nm, s.order) }
                Tip { target: na; text: "Artboard Navigation" }
            }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "caret-right"; tip: "Next Artboard"; enabled: s.boards.length > 1; onClicked: s.step(1) }
        }
        Gap { visible: s.boards.length > 0 }
        Txt { id: facts; visible: s.width > Theme.px(480); anchors.verticalCenter: parent.verticalCenter; readonly property var b: s.now < 0 ? [0, 0, s.doc.w, s.doc.h] : s.order[s.now].box; text: s.app.said(b[2]) + " × " + s.app.said(b[3]) + " " + s.app.unit + "  (" + Math.round(s.doc.dpi || 72) + " ppi)"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Txt {
        anchors.left: left.right; anchors.leftMargin: Theme.s3
        anchors.right: aids.left; anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        text: s.app.busy ? "Working…" : (Tools.all[s.app.tool] || {}).says || ""
        color: Theme.textMuted
        font.pixelSize: Theme.fsSmall
        opacity: s.app.busy || over.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
    HoverHandler { id: over }
    Row {
        id: aids
        anchors.right: eye.left; anchors.verticalCenter: parent.verticalCenter
        SmallButton { icon: "ruler"; tip: s.app.rulers ? "Hide Rulers (Ctrl+R)" : "Show Rulers (Ctrl+R)"; on: s.app.rulers; onClicked: s.app.rulers = !s.app.rulers }
        SmallButton { icon: "magnet"; tip: s.app.smart ? "Turn Off Smart Guides" : "Turn On Smart Guides"; on: s.app.smart; onClicked: s.app.smart = !s.app.smart }
    }
    SmallButton {
        id: eye
        anchors.right: parent.right; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter
        icon: "eye"; tip: card.visible ? "" : "View Options"
        on: s.board.turned || s.board.before || s.app.outline || s.app.solo || card.visible
        onClicked: card.open()
        ViewCard { id: card; app: s.app; board: s.board; x: eye.width - width; y: -height - Theme.s2; onClosed: s.app.back(true) }
    }
}
