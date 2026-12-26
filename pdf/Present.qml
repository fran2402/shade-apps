import QtQuick
import Shade

// The document as slides: one page at a time on black, over the whole screen. ← → Space, a click or
// the wheel turn it, Esc ends it; the mouse hides after two seconds.
Rectangle {
    id: show
    property var doc
    property int page: 0
    signal ended(int page)
    visible: false
    color: "#000000"
    function start(p) { page = p; visible = true; forceActiveFocus(); idle.restart() }
    function step(d) { page = Math.max(0, Math.min(doc.pageCount - 1, page + d)) }
    function end() { visible = false; ended(page) }
    component Slide_: Image {
        required property int number
        readonly property real k: visible_ ? Math.min(show.width / show.doc.pageWidth(number), show.height / show.doc.pageHeight(number)) : 1
        readonly property bool visible_: show.visible && !!show.doc && number >= 0 && number < show.doc.pageCount
        anchors.centerIn: parent
        width: visible_ ? show.doc.pageWidth(number) * k : 0
        height: visible_ ? show.doc.pageHeight(number) * k : 0
        asynchronous: true
        source: visible_ ? "image://page/" + show.doc.key + "/" + number + "/" + Math.round(k * Screen.devicePixelRatio * 1000) + "/" + show.doc.revision(number) : ""
    }
    Slide_ { number: show.page + 1; opacity: 0 }        // the next one, ready
    Slide_ { id: now; number: show.page; retainWhileLoading: true }
    Keys.onPressed: (e) => {
        if ([Qt.Key_Right, Qt.Key_Down, Qt.Key_PageDown, Qt.Key_Space, Qt.Key_Return].includes(e.key)) step(1);
        else if ([Qt.Key_Left, Qt.Key_Up, Qt.Key_PageUp, Qt.Key_Backspace].includes(e.key)) step(-1);
        else if (e.key === Qt.Key_Home) page = 0;
        else if (e.key === Qt.Key_End) page = doc.pageCount - 1;
        else return;
        e.accepted = true;
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: idle.running ? Qt.ArrowCursor : Qt.BlankCursor
        onPositionChanged: idle.restart()
        onClicked: (m) => show.step(m.x < width * 0.25 ? -1 : 1)
        onWheel: (w) => { turned += w.angleDelta.y; if (Math.abs(turned) >= 120) { show.step(turned < 0 ? 1 : -1); turned = 0 } }
        property real turned: 0
        Timer { id: idle; interval: 2000 }
    }
    Txt {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.s4
        visible: idle.running
        text: show.doc ? (show.page + 1) + " / " + show.doc.pageCount : ""
        color: "#aaaaaa"
    }
}
