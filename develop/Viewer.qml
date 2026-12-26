import QtQuick
import Shade
import ShadeDevelop

// The developed photo, fitted, with the current tool's own handles over it. Scroll or pinch to zoom
// where the pointer is (two fingers on a touchpad move around); drag to move, with a tool out the
// middle button; double click: actual pixels there (again: fit). The engine draws it at the size it
// is shown.
Flickable {
    id: view
    required property var app
    required property var develop
    readonly property bool cropping: app.tool === "crop"
    readonly property bool busyTool: cropping || app.tool === "heal" || app.tool === "mask" || app.pick.length > 0

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: zoomed && !busyTool
    contentWidth: Math.max(width, photo.width)
    contentHeight: Math.max(height, photo.height)

    readonly property real dpr: Screen.devicePixelRatio
    // the picture's own size in the window's units: its shape is the drawn one's (it may be turned or cropped)
    readonly property real natW: Math.max(1, develop.sourceWidth, develop.sourceHeight) / dpr / Math.max(0.01, develop.perLong)
    readonly property real natH: natW / photo.aspect
    readonly property real edge: cropping ? Theme.px(44) : app.full ? 0 : Theme.s4
    readonly property real fit: Math.min(1, Math.min((width - edge * 2) / natW, (height - edge * 2) / natH))
    property real zoom: fit
    readonly property bool zoomed: zoom > fit + 0.001
    readonly property Item picture: contentItem
    // what of the photo is in sight, 0 … 1; and both from outside
    readonly property rect seen: {
        const w = Math.min(1, width / photo.width), h = Math.min(1, height / photo.height);
        return Qt.rect(Math.max(0, Math.min(1 - w, (contentX - photo.x) / photo.width)), Math.max(0, Math.min(1 - h, (contentY - photo.y) / photo.height)), w, h);
    }
    function centre(fx, fy) { pan(photo.x + fx * photo.width - width / 2, photo.y + fy * photo.height - height / 2) }
    function setZoom(z) { zoomAt(z > 0 ? z : fit, width / 2, height / 2) }
    function whole() { zoom = Qt.binding(() => fit) }
    onCroppingChanged: whole()
    Connections { target: view.develop; function onSourceChanged() { view.whole() } }

    function zoomAt(z, px, py) {
        if (cropping) return;
        z = Math.max(fit, Math.min(8, z));
        const fx = (contentX + px - photo.x) / photo.width, fy = (contentY + py - photo.y) / photo.height;
        zoom = z;
        pan(photo.x + fx * natW * z - px, photo.y + fy * natH * z - py);
        if (Math.abs(z - fit) < 0.001) whole();
    }
    function pan(x, y) {
        contentX = Math.max(0, Math.min(contentWidth - width, x));
        contentY = Math.max(0, Math.min(contentHeight - height, y));
    }
    function toggle(px, py) { zoomAt(zoomed ? fit : 1, px === undefined ? width / 2 : px, py === undefined ? height / 2 : py) }

    // what to draw: fitted, the photo at the size on screen; zoomed in, only the part that shows
    readonly property real fullW: Math.round(photo.width * dpr)
    readonly property real fullH: Math.round(photo.height * dpr)
    onFullWChanged: ask.restart()
    onFullHChanged: ask.restart()
    onContentXChanged: if (zoomed) ask.restart()
    onContentYChanged: if (zoomed) ask.restart()
    onWidthChanged: ask.restart()
    onHeightChanged: ask.restart()
    Timer {
        id: ask
        interval: 60
        onTriggered: {
            if (!photo.ready || view.fullW < 1) return;
            const x = Math.max(0, (view.contentX - photo.x) / photo.width), y = Math.max(0, (view.contentY - photo.y) / photo.height);
            view.develop.view(view.fullW, view.fullH, view.zoomed
                              ? Qt.rect(x, y, Math.min(1 - x, view.width / photo.width), Math.min(1 - y, view.height / photo.height)) : Qt.rect(0, 0, 0, 0));
        }
    }
    Connections { target: view.develop; function onLoadingChanged() { if (!view.develop.loading) ask.restart() } }

    MouseArea {
        width: view.contentWidth
        height: view.contentHeight
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: view.zoomed ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
        onDoubleClicked: (m) => { if (m.button === Qt.LeftButton) view.toggle(m.x - view.contentX, m.y - view.contentY) }
        onWheel: (w) => {
            const px = w.x - view.contentX, py = w.y - view.contentY;
            if (view.zoomed && !(w.modifiers & Qt.ControlModifier) && (w.pixelDelta.x || w.pixelDelta.y)) view.pan(view.contentX - w.pixelDelta.x, view.contentY - w.pixelDelta.y);
            else if (w.angleDelta.y) view.zoomAt(view.zoom * Math.pow(1.15, w.angleDelta.y / 120), px, py);
        }
        // moving around while a tool has the left button
        property point grab
        preventStealing: pressedButtons & Qt.MiddleButton
        onPressed: (m) => grab = Qt.point(m.x - view.contentX, m.y - view.contentY)
        onPositionChanged: (m) => {
            if (!(pressedButtons & Qt.MiddleButton) && !view.busyTool) return;
            const x = m.x - view.contentX, y = m.y - view.contentY;
            view.pan(view.contentX - x + grab.x, view.contentY - y + grab.y);
            grab = Qt.point(x, y);
        }
    }
    PhotoItem {
        id: photo
        develop: view.develop
        width: view.natW * view.zoom
        height: view.natH * view.zoom
        x: Math.max(0, (view.contentWidth - width) / 2)
        y: Math.max(0, (view.contentHeight - height) / 2)
        // in the crop tool the engine draws the photo whole and level; it turns here
        rotation: view.cropping ? view.develop.crop.angle || 0 : 0
        antialiasing: rotation !== 0
        split: view.app.compare && !view.cropping ? view.app.split : 0
        visible: ready && view.develop.error.length === 0
        opacity: view.develop.loading ? 0.35 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
    PinchHandler {
        target: null
        onScaleChanged: (delta) => view.zoomAt(view.zoom * delta, centroid.position.x, centroid.position.y)
    }

    // ── the tool's handles, in the photo's place
    Item {
        id: over
        x: photo.x; y: photo.y; width: photo.width; height: photo.height
        visible: photo.visible && !view.develop.loading && !view.develop.before
        Loader {
            anchors.fill: parent
            active: view.app.tool === "crop" || view.app.tool === "heal" || view.app.tool === "mask"
            sourceComponent: view.app.tool === "crop" ? cropTool : view.app.tool === "heal" ? healTool : maskTool
        }
        Component { id: cropTool; CropOverlay { app: view.app; develop: view.develop } }
        Component { id: healTool; HealOverlay { app: view.app; develop: view.develop } }
        Component { id: maskTool; MaskOverlay { app: view.app; develop: view.develop } }
        // a colour or a tone picked from the photo: a click, or for the targeted ones a drag up or down
        MouseArea {
            anchors.fill: parent
            visible: view.app.pick.length > 0
            preventStealing: true
            readonly property bool drags: ["curve", "hue", "sat", "lum"].indexOf(view.app.pick) >= 0
            cursorShape: drags && pressed ? Qt.SizeVerCursor : Qt.CrossCursor
            property point at
            property real last
            onPressed: (m) => { at = Qt.point(m.x / width, m.y / height); last = m.y; if (drags) view.develop.begin(view.app.pick === "curve" ? "Tone curve" : "Color mixer") }
            onPositionChanged: (m) => {
                const d = Math.round((last - m.y) / 2);
                if (!drags || !d) return;
                last -= d * 2;
                view.develop.run("develop.targeted", { target: view.app.pick, x: at.x, y: at.y, delta: d });
            }
            onReleased: (m) => { if (drags) view.develop.end(); else view.app.picked(at.x, at.y, !!(m.modifiers & Qt.ShiftModifier)) }
        }
        // before on the left of the line, after on the right
        Item {
            visible: photo.split > 0
            x: photo.split * parent.width
            width: 1; height: parent.height
            Rectangle { x: -1; width: Theme.px(2); height: parent.height; color: Theme.textPrimary }
            Rectangle {
                anchors.centerIn: parent
                width: Theme.px(26); height: width; radius: width / 2
                color: Theme.textPrimary
                Icon { anchors.centerIn: parent; name: "arrows-horizontal"; size: Theme.px(16); color: Theme.base }
            }
            MouseArea {
                x: -Theme.px(14); width: Theme.px(28); height: parent.height
                preventStealing: true
                cursorShape: Qt.SizeHorCursor
                onPositionChanged: (m) => view.app.split = Math.max(0.02, Math.min(0.98, mapToItem(over, m.x, 0).x / over.width))
            }
        }
    }

    Column {
        visible: view.develop.error.length > 0
        parent: view
        anchors.centerIn: parent
        spacing: Theme.s2
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "Can't open this photo"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: view.develop.error; color: Theme.textMuted
              width: Math.min(implicitWidth, view.width - Theme.px(80)); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
    }

    // what is shown, when it isn't simply the photo: click to get back
    component Badge: Frost {
        id: badge
        property string text
        signal clicked()
        source: view.contentItem
        width: bl.implicitWidth + Theme.s3 * 2; height: Theme.px(28); radius: Theme.rControl
        Txt { id: bl; anchors.centerIn: parent; text: badge.text; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: badge.clicked() }
    }
    Row {
        parent: view
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.s3
        spacing: Theme.px(6)
        Badge { visible: view.app.trying !== null; text: "Preview" }
        Badge { visible: view.app.clip; text: "Clipping"; onClicked: view.app.clip = false }
        Badge { visible: view.app.compare; text: "Before | after"; onClicked: view.app.compare = false }
        Badge { visible: view.develop.before; text: "Before"; onClicked: view.develop.before = false }
        Badge { visible: view.zoomed; text: Math.round(view.zoom * 100) + " % · Fit"; onClicked: view.whole() }
    }
    Shortcut { sequences: [...Keymap.zoomIn, "+", "="]; onActivated: view.zoomAt(view.zoom * 1.25, view.width / 2, view.height / 2) }
    Shortcut { sequences: [...Keymap.zoomOut, "-"]; onActivated: view.zoomAt(view.zoom / 1.25, view.width / 2, view.height / 2) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: view.whole() }
    Shortcut { sequences: Keymap.actualSize; onActivated: view.toggle() }
}
