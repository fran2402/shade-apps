import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade

// The signature: drawn here once, or a picture of it, kept for the next time, then placed on a page.
// It is a drawing in the page, not a certified digital signature, and says so.
Popup {
    id: box
    property var strokes: []               // [[{x, y} …] …], in 0 … 1 of its own extent
    property string picture
    property real aspect: 3
    property bool hasOne: strokes.length > 0 || picture.length > 0
    signal ready()
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(480)
    modal: true
    function load() {
        picture = Store.value("pdf/signatureImage", "");
        try { const s = JSON.parse(Store.value("pdf/signature", "{}")); strokes = s.strokes || []; aspect = s.aspect || 3; } catch (e) { strokes = [] }
    }
    function begin() { pad.lines = []; open() }
    function keep() {
        // cut to what was drawn
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (const l of pad.lines) for (const p of l) { x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y); }
        const w = Math.max(1, x1 - x0), h = Math.max(1, y1 - y0);
        strokes = pad.lines.map(l => l.map(p => ({ x: (p.x - x0) / w, y: (p.y - y0) / h })));
        aspect = w / h;
        picture = "";
        Store.setValue("pdf/signature", JSON.stringify({ strokes: strokes, aspect: aspect }));
        Store.setValue("pdf/signatureImage", "");
        ready();
        close();
    }
    // into this rectangle, in its own proportions
    function place(doc, page, x, y, w, h, color) {
        if (picture.length) return doc.addPicture(page, x, y, w, h, picture);
        const k = Math.min(w / aspect, h), sw = k * aspect;
        return doc.addSignature(page, x + (w - sw) / 2, y + (h - k) / 2, sw, k, strokes, color);
    }
    FileDialog {
        id: pictureDialog
        title: "Signature image"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.svg)"]
        onAccepted: { box.picture = Os.expand(selectedFile.toString()); Store.setValue("pdf/signatureImage", box.picture); box.ready(); box.close() }
    }
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; icon: "pen-nib"; text: "signature" }
        Rectangle {
            width: parent.width
            height: Theme.px(170)
            radius: Theme.rControl
            color: "#ffffff"
            Canvas {
                id: pad
                anchors.fill: parent
                property var lines: []
                onLinesChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    c.strokeStyle = "#1a2a5a"; c.lineWidth = Theme.px(2); c.lineCap = c.lineJoin = "round";
                    for (const l of lines) { c.beginPath(); c.moveTo(l[0].x, l[0].y); for (const p of l) c.lineTo(p.x + 0.01, p.y); c.stroke(); }
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: Qt.CrossCursor
                    onPressed: (m) => pad.lines = pad.lines.concat([[{ x: m.x, y: m.y }]])
                    onPositionChanged: (m) => { const l = pad.lines; l[l.length - 1].push({ x: m.x, y: m.y }); pad.lines = l.slice() }
                }
            }
            Rectangle { x: Theme.s4; width: parent.width - Theme.s4 * 2; y: parent.height * 0.76; height: 1; color: "#bbbbbb" }
        }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "The signature is added as a drawing. It is not a certified digital signature."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Item {
            width: parent.width
            height: Theme.controlSm
            Row {
                spacing: Theme.px(6)
                Button { compact: true; icon: "image"; text: "image…"; tip: "Use an image of the signature"; onClicked: pictureDialog.open() }
                Button { compact: true; icon: "eraser"; text: "clear"; enabled: pad.lines.length > 0; onClicked: pad.lines = [] }
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: box.close() }
                Button { compact: true; kind: "primary"; text: "use"; enabled: pad.lines.length > 0; onClicked: box.keep() }
            }
        }
    }
}
