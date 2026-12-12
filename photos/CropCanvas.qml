import QtQuick
import Shade
import ShadePhotos

// The picture as it's being edited (turned, flipped, adjusted), with the crop on top: drag the
// corners or the edges, or the middle to move it. With a shape chosen the corners keep it.
Item {
    id: cv
    required property var editor
    required property var app

    readonly property var c: editor.edit.crop || { x: 0, y: 0, w: 1, h: 1 }
    readonly property bool turned: (editor.edit.rotate || 0) % 180 !== 0
    readonly property real srcW: turned ? editor.sourceHeight : editor.sourceWidth
    readonly property real srcH: turned ? editor.sourceWidth : editor.sourceHeight
    // where the picture is drawn
    readonly property real k: srcW > 0 ? Math.min(width / srcW, height / srcH) : 1
    readonly property real iw: srcW * k
    readonly property real ih: srcH * k
    readonly property real ix: (width - iw) / 2
    readonly property real iy: (height - ih) / 2
    // the crop, in this item's pixels
    readonly property real cx: ix + c.x * iw
    readonly property real cy: iy + c.y * ih
    readonly property real cw: c.w * iw
    readonly property real ch: c.h * ih
    property bool dragging: false
    readonly property real ratio: app.aspectRatio()      // width / height in pixels; 0: free

    Image {
        x: cv.ix; y: cv.iy; width: cv.iw; height: cv.ih
        source: cv.editor.preview
        cache: false
        smooth: true
        mipmap: true
        fillMode: Image.Stretch
    }

    // outside the crop: dimmed
    Rectangle { color: Qt.rgba(0, 0, 0, 0.55); x: cv.ix; y: cv.iy; width: cv.iw; height: cv.cy - cv.iy }
    Rectangle { color: Qt.rgba(0, 0, 0, 0.55); x: cv.ix; y: cv.cy + cv.ch; width: cv.iw; height: cv.iy + cv.ih - cv.cy - cv.ch }
    Rectangle { color: Qt.rgba(0, 0, 0, 0.55); x: cv.ix; y: cv.cy; width: cv.cx - cv.ix; height: cv.ch }
    Rectangle { color: Qt.rgba(0, 0, 0, 0.55); x: cv.cx + cv.cw; y: cv.cy; width: cv.ix + cv.iw - cv.cx - cv.cw; height: cv.ch }

    Rectangle {
        id: frame
        x: cv.cx; y: cv.cy; width: cv.cw; height: cv.ch
        color: "transparent"
        border.width: Theme.px(2)
        border.color: Theme.primary
        // thirds while moving
        Repeater {
            model: cv.dragging ? 2 : 0
            delegate: Item {
                required property int index
                anchors.fill: parent
                Rectangle { x: frame.width * (index + 1) / 3; width: 1; height: frame.height; color: Qt.rgba(1, 1, 1, 0.45) }
                Rectangle { y: frame.height * (index + 1) / 3; height: 1; width: frame.width; color: Qt.rgba(1, 1, 1, 0.45) }
            }
        }
        // moving the whole crop
        MouseArea {
            anchors.fill: parent
            anchors.margins: Theme.px(14)
            cursorShape: Qt.SizeAllCursor
            property point start
            property var c0
            onPressed: (m) => { start = mapToItem(cv, m.x, m.y); c0 = cv.c; cv.dragging = true; cv.app.change("crop", cv.c) }
            onPositionChanged: (m) => {
                if (!pressed) return;
                const p = mapToItem(cv, m.x, m.y);
                const nx = Math.max(0, Math.min(1 - c0.w, c0.x + (p.x - start.x) / cv.iw));
                const ny = Math.max(0, Math.min(1 - c0.h, c0.y + (p.y - start.y) / cv.ih));
                cv.app.change("crop", { x: nx, y: ny, w: c0.w, h: c0.h }, true);
            }
            onReleased: cv.dragging = false
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s2
            visible: frame.width > Theme.px(140)
            width: cl.implicitWidth + Theme.s3; height: Theme.px(22); radius: Theme.px(3)
            color: Qt.rgba(0.04, 0.05, 0.04, 0.72)
            Text {
                id: cl
                anchors.centerIn: parent
                text: Math.round(cv.c.w * cv.srcW) + " × " + Math.round(cv.c.h * cv.srcH)
                color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
            }
        }
    }

    // corners (sx, sy: which sides move) and edges
    Repeater {
        model: [[0, 0], [1, 0], [0, 1], [1, 1], [0.5, 0], [0.5, 1], [0, 0.5], [1, 0.5]]
        delegate: Item {
            required property var modelData
            required property int index
            readonly property bool corner: index < 4
            visible: corner || cv.ratio === 0
            width: Theme.px(28); height: width
            x: cv.cx + modelData[0] * cv.cw - width / 2
            y: cv.cy + modelData[1] * cv.ch - height / 2
            Rectangle {
                anchors.centerIn: parent
                width: parent.corner ? Theme.px(14) : (modelData[1] === 0.5 ? Theme.px(6) : Theme.px(18))
                height: parent.corner ? Theme.px(14) : (modelData[1] === 0.5 ? Theme.px(18) : Theme.px(6))
                radius: Theme.px(2)
                color: Theme.textPrimary
                border.width: Theme.px(2); border.color: Theme.primary
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: modelData[0] === 0.5 ? Qt.SizeVerCursor : modelData[1] === 0.5 ? Qt.SizeHorCursor
                           : (modelData[0] === modelData[1] ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor)
                property var c0
                onPressed: { c0 = cv.c; cv.dragging = true; cv.app.change("crop", cv.c) }
                onReleased: cv.dragging = false
                onPositionChanged: (m) => {
                    if (!pressed) return;
                    const p = mapToItem(cv, m.x, m.y);
                    const px = Math.max(0, Math.min(1, (p.x - cv.ix) / cv.iw)), py = Math.max(0, Math.min(1, (p.y - cv.iy) / cv.ih));
                    const min = 0.04;
                    let x0 = c0.x, y0 = c0.y, x1 = c0.x + c0.w, y1 = c0.y + c0.h;
                    const sx = modelData[0], sy = modelData[1];
                    if (sx === 0) x0 = Math.min(px, x1 - min);
                    if (sx === 1) x1 = Math.max(px, x0 + min);
                    if (sy === 0) y0 = Math.min(py, y1 - min);
                    if (sy === 1) y1 = Math.max(py, y0 + min);
                    if (cv.ratio > 0) {
                        // keep the shape: the width leads, the height follows from the opposite corner
                        const rn = cv.ratio * cv.srcH / cv.srcW;      // w / h in 0…1 units
                        let w = x1 - x0, h = w / rn;
                        const maxH = sy === 0 ? y1 : 1 - y0;
                        if (h > maxH) { h = maxH; w = h * rn; }
                        if (sx === 0) x0 = x1 - w; else x1 = x0 + w;
                        if (sy === 0) y0 = y1 - h; else y1 = y0 + h;
                    }
                    cv.app.change("crop", { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }, true);
                }
            }
        }
    }
}
