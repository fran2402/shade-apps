import QtQuick
import Shade
import ShadeSettings

// The gray checkerboard behind see-through colors.
Rectangle {
    id: ck
    radius: Theme.rControl
    clip: true
    color: "#2c313a"
    Canvas {
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"), n = Math.max(4, Theme.px(6));
            c.fillStyle = "#4b5263";
            for (let y = 0; y < height; y += n) for (let x = (y / n) % 2 ? n : 0; x < width; x += 2 * n) c.fillRect(x, y, n, n);
        }
    }
}
