import QtQuick
import Shade

// A compass rose with the wind: the arrow comes from where the wind blows from, the speed inside.
Canvas {
    id: dial
    property real from: 0             // degrees, where the wind comes from
    property string speed
    property string unit
    onFromChanged: requestPaint()
    onWidthChanged: requestPaint()
    Connections { target: Theme; function onPrimaryChanged() { dial.requestPaint() } }
    onPaint: {
        const c = getContext("2d");
        c.reset();
        const r = Math.min(width, height) / 2 - 2, x = width / 2, y = height / 2;
        // ticks every 10°, longer on the quarters
        for (let a = 0; a < 360; a += 10) {
            const q = a % 90 === 0, rad = a * Math.PI / 180, l = q ? 9 : a % 30 === 0 ? 6 : 3;
            c.strokeStyle = q ? Theme.textMuted : Theme.tick;
            c.lineWidth = q ? 2 : 1;
            c.beginPath();
            c.moveTo(x + Math.sin(rad) * r, y - Math.cos(rad) * r);
            c.lineTo(x + Math.sin(rad) * (r - l), y - Math.cos(rad) * (r - l));
            c.stroke();
        }
        c.fillStyle = Theme.textFaint;
        c.font = "700 " + Theme.fsMicro + "px '" + Theme.font + "'";
        c.textAlign = "center"; c.textBaseline = "middle";
        const lr = r - 18;
        c.fillText("N", x, y - lr); c.fillText("S", x, y + lr); c.fillText("E", x + lr, y); c.fillText("W", x - lr, y);
        // the arrow: tail at the rim it comes from, head across, pointing downwind
        const a = from * Math.PI / 180, sx = Math.sin(a), sy = -Math.cos(a);
        c.strokeStyle = Theme.primary;
        c.fillStyle = Theme.primary;
        c.lineWidth = 3;
        c.lineCap = "round";
        const tail = r - 4, head = r - 4;
        c.beginPath(); c.moveTo(x + sx * tail, y + sy * tail); c.lineTo(x + sx * (r * 0.42), y + sy * (r * 0.42)); c.stroke();
        c.beginPath(); c.moveTo(x - sx * (r * 0.42), y - sy * (r * 0.42)); c.lineTo(x - sx * (head - 12), y - sy * (head - 12)); c.stroke();
        // head
        const hx = x - sx * head, hy = y - sy * head, px = -sy, py = sx;
        c.beginPath();
        c.moveTo(hx, hy);
        c.lineTo(hx + sx * 13 + px * 7, hy + sy * 13 + py * 7);
        c.lineTo(hx + sx * 13 - px * 7, hy + sy * 13 - py * 7);
        c.closePath();
        c.fill();
        // the tail's dot
        c.beginPath(); c.arc(x + sx * tail, y + sy * tail, 4, 0, 2 * Math.PI); c.fill();
    }
    Column {
        anchors.centerIn: parent
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: dial.speed; font.pixelSize: Theme.fs(20); font.weight: Theme.wHeavy }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: dial.unit; color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
    }
}
