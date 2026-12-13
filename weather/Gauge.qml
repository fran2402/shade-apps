import QtQuick
import Shade

// A 240° gauge: the track, the value's arc from the low end, ticks at the steps, a needle.
Canvas {
    id: g
    property real value: 0
    property real lo: 0
    property real hi: 1
    property real step: 0
    property color tint: Theme.primary
    property string text
    property string sub
    onValueChanged: requestPaint()
    onWidthChanged: requestPaint()
    onTintChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        const r = Math.min(width, height * 1.15) / 2 - 6, x = width / 2, y = height * 0.56;
        const a0 = Math.PI * 5 / 6, a1 = Math.PI * 13 / 6;
        const f = Math.max(0, Math.min(1, (value - lo) / (hi - lo))), av = a0 + (a1 - a0) * f;
        c.lineCap = "round";
        c.lineWidth = 6;
        c.strokeStyle = Theme.line;
        c.beginPath(); c.arc(x, y, r, a0, a1, false); c.stroke();
        c.strokeStyle = tint;
        c.beginPath(); c.arc(x, y, r, a0, av, false); c.stroke();
        if (step > 0) {
            c.strokeStyle = Theme.tick;
            c.lineWidth = 1;
            for (let v = Math.ceil(lo / step) * step; v <= hi; v += step) {
                const a = a0 + (a1 - a0) * (v - lo) / (hi - lo);
                c.beginPath();
                c.moveTo(x + Math.cos(a) * (r - 8), y + Math.sin(a) * (r - 8));
                c.lineTo(x + Math.cos(a) * (r - 13), y + Math.sin(a) * (r - 13));
                c.stroke();
            }
        }
        c.fillStyle = Theme.textPrimary;
        c.beginPath(); c.arc(x + Math.cos(av) * r, y + Math.sin(av) * r, 5, 0, 2 * Math.PI); c.fill();
    }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.56 - height / 2
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: g.text; font.pixelSize: Theme.fs(20); font.weight: Theme.wHeavy }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: g.sub; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
    }
}
