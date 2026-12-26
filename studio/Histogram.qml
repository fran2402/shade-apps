import QtQuick
import Shade
import ShadeOffice

// How much of the picture is how light: dark at the left, light at the right, a curve per color.
Item {
    id: h
    required property var app
    property var got: []
    width: parent ? parent.width : 0
    height: Theme.px(84)
    Accessible.role: Accessible.Graphic
    Accessible.name: "Distribution of tones from shadows to highlights"
    readonly property string now: app.doc.step + ":" + (app.layer ? app.layer.id : "")
    onNowChanged: later.restart()
    Timer { id: later; interval: 250; onTriggered: h.look() }
    Component.onCompleted: look()
    function look() { app.engine.ask("histogram", {}, (v, e) => { if (!e.length) { got = v; plot.requestPaint() } }) }
    Rectangle { anchors.fill: parent; radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.22); border.width: 1; border.color: Theme.hair }
    Canvas {
        id: plot
        anchors.fill: parent; anchors.margins: Theme.px(4)
        onWidthChanged: requestPaint()
        onPaint: {
            const c = getContext("2d");
            c.reset();
            if (h.got.length < 4) return;
            [[3, Theme.soft(Theme.textPrimary, 0.28), true], [0, Theme.red], [1, Theme.green], [2, "#61afef"]].forEach(k => {
                const l = h.got[k[0]];
                c.beginPath();
                l.forEach((v, i) => { const x = i / (l.length - 1) * width, y = height - v * (height - 1); if (i) c.lineTo(x, y); else c.moveTo(x, y) });
                if (k[2]) { c.lineTo(width, height); c.lineTo(0, height); c.closePath(); c.fillStyle = k[1]; c.fill() } else { c.strokeStyle = k[1]; c.lineWidth = 1.25; c.stroke() }
            });
        }
    }
}
