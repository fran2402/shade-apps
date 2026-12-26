import QtQuick
import Shade
import ShadePhotos

// One picture, fitted. Scroll or pinch to zoom where the pointer is, drag to move around,
// double click: actual pixels there (again: fit). At fit, a sideways swipe goes to the next.
Flickable {
    id: view
    property string source
    signal swipe(int direction)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: zoomed
    contentWidth: Math.max(width, img.width)
    contentHeight: Math.max(height, img.height)

    // the picture's own size, upright
    readonly property real natW: img.implicitWidth > 0 ? img.implicitWidth : 1
    readonly property real natH: img.implicitHeight > 0 ? img.implicitHeight : 1
    readonly property real fit: Math.min(1, Math.min((width - Theme.s4 * 2) / natW, (height - Theme.s4 * 2) / natH))
    property real zoom: fit
    readonly property bool zoomed: zoom > fit + 0.001
    onSourceChanged: zoom = Qt.binding(() => fit)

    // keep the point under (px, py) in the view where it is while zooming
    function zoomAt(z, px, py) {
        z = Math.max(fit, Math.min(8, z));
        const fx = (contentX + px - img.x) / img.width, fy = (contentY + py - img.y) / img.height;
        zoom = z;
        contentX = Math.max(0, Math.min(contentWidth - width, img.x + fx * natW * z - px));
        contentY = Math.max(0, Math.min(contentHeight - height, img.y + fy * natH * z - py));
        if (Math.abs(z - fit) < 0.001) zoom = Qt.binding(() => fit);
    }

    Image {
        id: img
        source: view.source.length ? "file://" + view.source : ""
        autoTransform: true
        asynchronous: true
        smooth: true
        mipmap: true
        cache: false
        width: view.natW * view.zoom
        height: view.natH * view.zoom
        x: Math.max(0, (view.contentWidth - width) / 2)
        y: Math.max(0, (view.contentHeight - height) / 2)
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }
    Txt {
        visible: img.status === Image.Error
        anchors.centerIn: parent
        text: "Could not open the picture"
        color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsBody
    }

    MouseArea {
        width: view.contentWidth
        height: view.contentHeight
        acceptedButtons: Qt.LeftButton
        cursorShape: view.zoomed ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
        property real downX: 0
        onPressed: (m) => downX = m.x
        onReleased: (m) => { if (!view.zoomed && Math.abs(m.x - downX) > Theme.px(80)) view.swipe(m.x < downX ? 1 : -1) }
        onDoubleClicked: (m) => view.zoomed ? view.zoomAt(view.fit, m.x - view.contentX, m.y - view.contentY)
                                            : view.zoomAt(1, m.x - view.contentX, m.y - view.contentY)
        onWheel: (w) => view.zoomAt(view.zoom * (w.angleDelta.y > 0 ? 1.15 : 1 / 1.15), w.x - view.contentX, w.y - view.contentY)
    }
    PinchHandler {
        target: null
        onScaleChanged: (delta) => view.zoomAt(view.zoom * delta, centroid.position.x, centroid.position.y)
    }

    // the zoom, while zoomed: click for fit
    Rectangle {
        visible: view.zoomed
        parent: view
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.s3
        width: zl.implicitWidth + Theme.s3 * 2; height: Theme.px(26); radius: Theme.rControl
        color: Qt.rgba(0.04, 0.05, 0.04, 0.7); border.width: 1; border.color: Theme.hair
        Txt { id: zl; anchors.centerIn: parent; text: Math.round(view.zoom * 100) + " % · Fit"; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.zoomAt(view.fit, view.width / 2, view.height / 2) }
    }
    Shortcut { sequences: [...Keymap.zoomIn, "+", "="]; enabled: view.visible; onActivated: view.zoomAt(view.zoom * 1.25, view.width / 2, view.height / 2) }
    Shortcut { sequences: [...Keymap.zoomOut, "-"]; enabled: view.visible; onActivated: view.zoomAt(view.zoom / 1.25, view.width / 2, view.height / 2) }
    Shortcut { sequences: Keymap.zoomFit; enabled: view.visible; onActivated: view.zoomAt(view.fit, view.width / 2, view.height / 2) }
    Shortcut { sequences: Keymap.actualSize; enabled: view.visible; onActivated: view.zoomAt(1, view.width / 2, view.height / 2) }
}
