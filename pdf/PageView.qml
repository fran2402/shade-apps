import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// The pages, one or two per row, scrolled continuously. Pages render off the GUI thread at the
// zoom settled 120 ms after the last change; until then the current image is stretched, over a
// low-resolution copy, so zooming and scrolling never wait for MuPDF.
// Scrolling is SmoothScroll's; pinch or Ctrl+wheel zooms about the point under the pointer.
ListView {
    id: view
    property var doc
    property real zoom: 1                 // 1 = 100 % (96 dpi)
    property int perRow: 1
    property string tool: "select"        // select · highlight · note
    property color ink: Theme.yellow
    property int currentHit: -1
    property bool dark: false             // Ctrl+R: inverted grey, the paper transparent
    // the live selection, in page points
    property int selPage: -1
    property point selA
    property point selB
    property var selRects: []
    signal noteRequested(int page, real x, real y, real gx, real gy)
    signal linkOpened(string uri)
    signal noteOpened(var note, real gx, real gy)

    readonly property int gap: Theme.px(16)             // between pages, and around them
    readonly property real ppt: zoom * 96 / 72          // screen pixels per PDF point
    property real renderScale: ppt
    readonly property real dpr: Screen.devicePixelRatio
    readonly property int currentPage: {
        const item = itemAt(width / 2, contentY + height * 0.3);
        return item ? item.firstPage : 0;
    }

    clip: true
    spacing: gap
    topMargin: gap
    bottomMargin: gap
    cacheBuffer: 1600
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 6000
    model: doc ? Math.ceil(doc.pageCount / perRow) : 0
    contentWidth: Math.max(width, rowWidth() + gap * 3)
    flickableDirection: Flickable.AutoFlickIfNeeded
    C.ScrollBar.vertical: Scroll {}
    C.ScrollBar.horizontal: Scroll {}

    function rowWidth() {
        if (!doc || doc.pageCount === 0) return 0;
        let w = 0;
        for (let i = 0; i < perRow && i < doc.pageCount; ++i) w += doc.pageWidth(i) * ppt;
        return w + (perRow - 1) * gap;
    }
    function jump(page, yPt) {
        positionViewAtIndex(Math.floor(page / perRow), ListView.Beginning);
        if (yPt !== undefined && yPt > 0) contentY += yPt * ppt - gap * 1.5;
    }
    function clearSelection() { selPage = -1; selRects = []; }
    function selectionText() {
        return selPage < 0 ? "" : doc.selectionText(selPage, selA.x, selA.y, selB.x, selB.y);
    }

    onPptChanged: settle.restart()
    Timer { id: settle; interval: 120; onTriggered: view.renderScale = view.ppt }

    delegate: Item {
        id: rowItem
        required property int index
        readonly property int firstPage: index * view.perRow
        width: view.contentWidth
        height: pagesRow.height

        Row {
            id: pagesRow
            spacing: view.gap
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: Math.min(view.perRow, view.doc.pageCount - rowItem.firstPage)
                delegate: Item {
                    id: pg
                    required property int index
                    readonly property int page: rowItem.firstPage + index
                    property int rev: view.doc.revision(page)
                    width: view.doc.pageWidth(page) * view.ppt
                    height: view.doc.pageHeight(page) * view.ppt

                    Connections {
                        target: view.doc
                        function onPageChanged(p) { if (p === pg.page) pg.rev = view.doc.revision(pg.page) }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: view.dark ? "transparent" : "#ffffff"
                        Rectangle {           // the page's edge: a soft shadow, or a hairline in dark mode
                            z: -1
                            anchors.fill: parent
                            anchors.margins: -1
                            color: "transparent"
                            border.width: 1
                            border.color: view.dark ? Theme.hair : Qt.rgba(0, 0, 0, 0.35)
                        }
                    }
                    Image {                   // low-res stand-in until the sharp page is in: hidden then,
                        anchors.fill: parent  // or with transparent paper (dark) it shows through as a glow
                        visible: sharp.status !== Image.Ready
                        asynchronous: true
                        smooth: true
                        source: "image://page/" + view.doc.key + "/" + pg.page + "/250/" + pg.rev + (view.dark ? "/dark" : "")
                    }
                    Image {
                        id: sharp
                        anchors.fill: parent
                        asynchronous: true
                        smooth: true
                        source: "image://page/" + view.doc.key + "/" + pg.page + "/"
                                + Math.round(view.renderScale * view.dpr * 1000) + "/" + pg.rev + (view.dark ? "/dark" : "")
                    }

                    Repeater {               // search hits on this page
                        model: view.doc.hits.map((h, i) => ({ h: h, i: i })).filter(o => o.h.page === pg.page)
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool current: modelData.i === view.currentHit
                            x: modelData.h.x * view.ppt; y: modelData.h.y * view.ppt
                            width: modelData.h.w * view.ppt; height: modelData.h.h * view.ppt
                            color: Qt.rgba(1, 0.8, 0.2, current ? 0.55 : 0.3)
                            border.width: current ? 2 : 0
                            border.color: Theme.primary
                        }
                    }
                    Repeater {               // the selection
                        model: view.selPage === pg.page ? view.selRects : []
                        delegate: Rectangle {
                            required property var modelData
                            x: modelData.x * view.ppt; y: modelData.y * view.ppt
                            width: modelData.w * view.ppt; height: modelData.h * view.ppt
                            color: view.tool === "highlight" ? Theme.soft(view.ink, 0.45) : Qt.rgba(0.24, 0.45, 0.9, 0.3)
                        }
                    }

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        property point start
                        property bool dragged: false
                        hoverEnabled: true
                        cursorShape: view.tool === "note" ? Qt.CrossCursor
                                   : view.tool === "highlight" ? Qt.IBeamCursor : Qt.IBeamCursor
                        preventStealing: true
                        onPressed: (m) => {
                            start = Qt.point(m.x / view.ppt, m.y / view.ppt);
                            dragged = false;
                            view.clearSelection();
                            view.forceActiveFocus();
                        }
                        onPositionChanged: (m) => {
                            if (!pressed) return;
                            const p = Qt.point(m.x / view.ppt, m.y / view.ppt);
                            if (!dragged && Math.abs(p.x - start.x) + Math.abs(p.y - start.y) < 2) return;
                            dragged = true;
                            view.selPage = pg.page;
                            view.selA = start;
                            view.selB = p;
                            view.selRects = view.doc.selection(pg.page, start.x, start.y, p.x, p.y);
                        }
                        onReleased: (m) => {
                            const p = Qt.point(m.x / view.ppt, m.y / view.ppt);
                            if (dragged) {
                                if (view.tool === "highlight" && view.selRects.length > 0) {
                                    view.doc.addHighlight(pg.page, start.x, start.y, p.x, p.y, view.ink);
                                    view.clearSelection();
                                }
                                return;
                            }
                            if (view.tool === "note") {
                                const g = mapToItem(null, m.x, m.y);
                                view.noteRequested(pg.page, p.x, p.y, g.x, g.y);
                                return;
                            }
                            const link = view.doc.linkAt(pg.page, p.x, p.y);
                            if (link.uri) view.linkOpened(link.uri);
                            else if (link.page !== undefined) view.jump(link.page, link.y);
                        }
                    }
                    Repeater {               // notes on this page: a click opens one
                        model: view.doc.annotations.filter(a => a.page === pg.page && a.type === "note")
                        delegate: MouseArea {
                            required property var modelData
                            x: modelData.x * view.ppt; y: modelData.y * view.ppt
                            width: modelData.w * view.ppt; height: modelData.h * view.ppt
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (m) => {
                                const g = mapToItem(null, m.x, m.y);
                                view.noteOpened(modelData, g.x, g.y);
                            }
                        }
                    }
                }
            }
        }
    }

    // ── scrolling: the shared wheel / touchpad handling; Ctrl+wheel zooms about the pointer
    function scrollBy(dx, dy) { wheel.scrollBy(dx, dy) }
    function clampY(y) { return wheel.clampY(y) }
    function clampX(x) { return wheel.clampX(x) }
    SmoothScroll {
        id: wheel
        flickable: view
        onCtrlWheel: (e, at) => {
            const steps = (e.angleDelta.y || e.pixelDelta.y * 4) / 120;
            view.zoomAt(view.zoom * Math.pow(1.1, steps), at.x, at.y);
        }
    }

    // ── zoom about a point of the view (vx, vy), keeping what is under it in place
    function zoomBy(f) { zoomAt(zoom * f, width / 2, height / 3); }
    function zoomAt(z, vx, vy) {
        z = Math.max(0.25, Math.min(6, z));
        if (Math.abs(z - zoom) < 0.0005 || !doc || !doc.pageCount) { zoom = z; return; }
        wheel.stop();
        // what lies under the point: a row, and how far into it (in PDF points)
        let item = itemAt(contentX + vx, contentY + vy);
        if (!item) item = itemAt(contentX + vx, contentY + vy + gap) || itemAt(contentX + vx, contentY + vy - gap);
        const xFrac = (contentX + vx) / contentWidth;
        const row = item ? item.index : -1;
        const off = item ? (contentY + vy - item.y) / ppt : 0;
        zoom = z;
        forceLayout();
        contentX = clampX(xFrac * contentWidth - vx);
        if (row < 0) return;
        positionViewAtIndex(row, ListView.Beginning);
        const again = itemAtIndex(row);
        if (again) contentY = clampY(again.y + off * ppt - vy);
    }

    // touchpad pinch (and two-finger touch)
    PinchHandler {
        id: pinch
        target: null
        property real base: 1
        onActiveChanged: if (active) base = view.zoom
        onActiveScaleChanged: {
            if (!active) return;
            const c = view.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y);
            view.zoomAt(base * activeScale, c.x, c.y);
        }
    }
}
