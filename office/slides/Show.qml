import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The show: the slide and nothing else, over the whole screen. The engine keeps where it is and what
// is moving; here it is told when time passes and what was pressed.
Rectangle {
    id: w
    required property var app
    readonly property var at: app.show
    property bool dark: false
    color: "black"
    function tell(what, more) { if (dark) { dark = false; if (what !== "end") return } office.ask("show", Object.assign({ "do": what }, more || {})) }
    readonly property real r: app.deck.size[0] / app.deck.size[1]
    readonly property var engine: office
    Shot {
        id: shown
        anchors.centerIn: parent
        visible: !w.dark && w.at.ended !== true
        width: Math.min(parent.width, parent.height * w.r); height: width / w.r
        office: w.engine
        key: "show"
        arg: ({ what: "show", w: Math.round(width * Screen.devicePixelRatio), h: Math.round(height * Screen.devicePixelRatio) })
    }
    FrameAnimation { running: w.at.moving === true; onTriggered: office.ask("show", { "do": "tick" }) }
    Timer { running: w.at.timed === true && !w.at.moving; interval: 100; repeat: true; onTriggered: office.ask("show", { "do": "tick" }) }
    Txt { anchors.centerIn: parent; visible: w.at.ended === true && !w.dark; text: "End of slide show. Press Esc to exit."; color: "#a0a0a0" }

    Item {
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Accessible.name: "Slide show"
        property string typedNumber: ""
        Keys.onPressed: (e) => {
            e.accepted = true;
            const k = e.key;
            if (k >= Qt.Key_0 && k <= Qt.Key_9) { typedNumber += String.fromCharCode(k); return }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter) && typedNumber.length) { const n = Number(typedNumber); typedNumber = ""; if (n > 0 && n <= w.app.slides.length) w.tell("go", { slide: n - 1 }); return }
            typedNumber = "";
            if ([Qt.Key_Right, Qt.Key_Down, Qt.Key_PageDown, Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter, Qt.Key_N].indexOf(k) >= 0) w.at.ended ? w.tell("end") : w.tell("next");
            else if ([Qt.Key_Left, Qt.Key_Up, Qt.Key_PageUp, Qt.Key_Backspace, Qt.Key_P].indexOf(k) >= 0) w.tell("back");
            else if (k === Qt.Key_Home) w.tell("go", { slide: 0 });
            else if (k === Qt.Key_End) w.tell("go", { slide: w.app.slides.length - 1 });
            else if (k === Qt.Key_B || k === Qt.Key_Period) w.dark = !w.dark;
            else if (k === Qt.Key_Escape) w.tell("end");
            else e.accepted = false;
        }
    }
    MouseArea {
        id: m
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool still: true
        property bool link: false
        cursorShape: still ? Qt.BlankCursor : link ? Qt.PointingHandCursor : Qt.ArrowCursor
        // where on the slide, in its own points
        function at(e) { const k = w.app.deck.size[0] / shown.width; return { x: (e.x - shown.x) * k, y: (e.y - shown.y) * k } }
        onPositionChanged: (e) => { still = false; rest.restart(); office.ask("show", Object.assign({ "do": "over" }, at(e)), (v) => link = v === true) }
        Timer { id: rest; interval: 1800; onTriggered: m.still = true }
        onClicked: (e) => e.button === Qt.RightButton ? w.tell("back") : w.at.ended ? w.tell("end") : w.dark ? w.tell("next") : office.ask("show", Object.assign({ "do": "click" }, at(e)), (url) => { if (url) Os.openUrl(url) })
    }
}
