import QtQuick

// A color scheme as a Material You phone shows one: a disc whose colors flow smoothly around it
// (primary → secondary → tertiary → back), ringed when it's the one in use.
// `colors`: { primary, secondary, tertiary }.
Item {
    id: sw
    property var colors: ({})
    property bool on: false
    property string tip
    signal clicked()
    width: Theme.px(40)
    height: width

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: sw.on ? Math.max(2, Theme.px(2)) : ma.containsMouse ? 1 : 0
        border.color: sw.on ? Theme.textPrimary : Theme.textFaint
    }
    Canvas {
        id: cv
        anchors.fill: parent
        anchors.margins: Theme.px(4)
        onPaint: {
            const c = getContext("2d");
            c.reset();
            const r = width / 2;
            const g = c.createConicalGradient(r, r, Math.PI / 2);
            const p = String(sw.colors.primary || "#808080"), s = String(sw.colors.secondary || p), t = String(sw.colors.tertiary || s);
            g.addColorStop(0, p);
            g.addColorStop(1 / 3, s);
            g.addColorStop(2 / 3, t);
            g.addColorStop(1, p);
            c.beginPath();
            c.arc(r, r, r, 0, 2 * Math.PI);
            c.fillStyle = g;
            c.fill();
        }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sw.clicked() }
    Tip { target: ma; text: sw.tip }
    onColorsChanged: cv.requestPaint()
}
