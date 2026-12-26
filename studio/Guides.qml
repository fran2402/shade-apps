import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Rulers along two edges, the guides pulled out of them, and a grid. A guide dragged back onto its
// ruler is gone. (What something being moved is in line with is drawn by Marks.)
Item {
    id: g
    required property var app
    required property var board
    readonly property real ratio: board.zoom
    readonly property var guides: app.doc.guides || [[], []]
    property rect chosen                    // what is selected, on the canvas
    readonly property bool some: chosen.width > 0 || chosen.height > 0
    readonly property real thick: Theme.px(18)
    // where a guide is while it is pulled, said beside it
    component Told: Rectangle {
        property real value
        width: said.implicitWidth + Theme.px(12); height: Theme.px(20); radius: Theme.px(4)
        color: Theme.solidRaised
        Txt { id: said; anchors.centerIn: parent; text: g.app.said(parent.value) + " " + g.app.unit; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; color: Theme.textPrimary }
    }
    function sx(x) { return (x - board.origin.x) * ratio }
    function sy(y) { return (y - board.origin.y) * ratio }

    Canvas {
        id: mesh
        anchors.fill: parent
        visible: g.app.mesh && g.app.cell * g.ratio >= 4
        readonly property string dep: [g.board.origin.x, g.board.origin.y, g.ratio, g.app.cell, width, height, visible].join()
        onDepChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"), n = g.app.cell;
            c.reset();
            c.strokeStyle = Qt.rgba(0.5, 0.5, 0.5, 0.45);
            c.lineWidth = 1;
            c.beginPath();
            const l = Math.max(0, g.sx(0)), r = Math.min(width, g.sx(g.app.doc.w)), t = Math.max(0, g.sy(0)), b = Math.min(height, g.sy(g.app.doc.h));
            for (let x = Math.max(0, Math.floor(g.board.origin.x / n) * n); x <= g.app.doc.w && g.sx(x) <= width; x += n) { const p = Math.round(g.sx(x)) + 0.5; c.moveTo(p, t); c.lineTo(p, b) }
            for (let y = Math.max(0, Math.floor(g.board.origin.y / n) * n); y <= g.app.doc.h && g.sy(y) <= height; y += n) { const p = Math.round(g.sy(y)) + 0.5; c.moveTo(l, p); c.lineTo(r, p) }
            c.stroke();
        }
    }
    // [upright, level]
    Repeater {
        model: 2
        delegate: Repeater {
            id: way
            required property int index
            readonly property bool upright: index === 0
            model: g.guides[index].length
            delegate: Item {
                id: line
                visible: g.app.guidesShown
                required property int index
                property real moved: NaN
                readonly property real place: isNaN(moved) ? g.guides[way.index][index] || 0 : moved
                x: way.upright ? g.sx(place) - Theme.px(3) : 0
                y: way.upright ? 0 : g.sy(place) - Theme.px(3)
                width: way.upright ? Theme.px(7) : g.width; height: way.upright ? g.height : Theme.px(7)
                Rectangle { anchors.centerIn: parent; width: way.upright ? 1 : parent.width; height: way.upright ? parent.height : 1; color: g.board.guideColor; opacity: drag.containsMouse || drag.pressed ? 1 : 0.75 }
                Told { visible: !isNaN(line.moved); value: line.place; x: way.upright ? Theme.px(10) : g.thick + Theme.px(6); y: way.upright ? g.thick + Theme.px(6) : Theme.px(10) }
                MouseArea {
                    id: drag
                    anchors.fill: parent
                    enabled: g.app.tool === "move" && !g.app.guidesLocked
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: way.upright ? Qt.SizeHorCursor : Qt.SizeVerCursor
                    onPositionChanged: (m) => { if (!pressed) return; const p = mapToItem(g, m.x, m.y), c = g.board.toCanvas(p.x, p.y); line.moved = Math.round(way.upright ? c.x : c.y) }
                    onReleased: (m) => {
                        if (isNaN(line.moved)) return;
                        const p = mapToItem(g, m.x, m.y), o = way.upright ? "vertical" : "horizontal", to = line.moved;
                        if (g.app.rulers && (way.upright ? p.x : p.y) < g.thick) g.app.run("view.deleteGuide", { orientation: o, index: line.index }); else g.app.run("view.moveGuide", { orientation: o, index: line.index, position: to }, () => { line.moved = NaN });
                    }
                }
            }
        }
    }
    // the rulers: pull a guide out of one
    Repeater {
        model: g.app.rulers && !g.board.turned ? 2 : 0
        delegate: Rectangle {
            id: ruler
            required property int index
            readonly property bool level: index === 0
            property real pulled: NaN
            width: level ? g.width : g.thick; height: level ? g.thick : g.height
            color: Theme.solidRaised
            Accessible.role: Accessible.Pane
            Accessible.name: level ? "Horizontal ruler" : "Vertical ruler"
            Ruler {
                anchors.fill: parent
                upright: !ruler.level
                start: ruler.level ? g.board.origin.x : g.board.origin.y
                zoom: g.ratio
                per: g.app.perUnit
                unit: Theme.px(10) / 10
                span: !g.some ? [] : ruler.level ? [g.chosen.x, g.chosen.x + g.chosen.width] : [g.chosen.y, g.chosen.y + g.chosen.height]
                ink: Theme.textMuted; tick: Theme.textFaint; accent: Theme.primary
                font.family: Theme.font; font.pixelSize: Math.round(Theme.fsCaption * 0.85)
            }
            Rectangle { anchors.bottom: ruler.level ? parent.bottom : undefined; anchors.right: ruler.level ? undefined : parent.right; width: ruler.level ? parent.width : 1; height: ruler.level ? 1 : parent.height; color: Theme.line }
            // where the pointer is
            Rectangle { visible: g.board.pointed; x: ruler.level ? Math.round(g.board.pointer.x) : 0; y: ruler.level ? 0 : Math.round(g.board.pointer.y); width: ruler.level ? 1 : parent.width; height: ruler.level ? parent.height : 1; color: Theme.primary }
            Item {
                parent: g
                visible: !isNaN(ruler.pulled)
                x: ruler.level ? 0 : Math.round(g.sx(ruler.pulled || 0)); y: ruler.level ? Math.round(g.sy(ruler.pulled || 0)) : 0
                Rectangle { width: ruler.level ? g.width : 1; height: ruler.level ? 1 : g.height; color: g.board.guideColor }
                Told { value: ruler.pulled || 0; x: ruler.level ? g.thick + Theme.px(6) : Theme.px(6); y: ruler.level ? Theme.px(6) : g.thick + Theme.px(6) }
            }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: ruler.level ? Qt.SizeVerCursor : Qt.SizeHorCursor
                onPositionChanged: (m) => { const p = mapToItem(g, m.x, m.y), c = g.board.toCanvas(p.x, p.y); ruler.pulled = Math.round(ruler.level ? c.y : c.x) }
                onReleased: (m) => {
                    const p = mapToItem(g, m.x, m.y);
                    if (!isNaN(ruler.pulled) && (ruler.level ? p.y : p.x) > g.thick) { g.app.guidesShown = true; g.app.run("view.newGuide", { orientation: ruler.level ? "horizontal" : "vertical", position: ruler.pulled }) }
                    ruler.pulled = NaN;
                }
                onCanceled: ruler.pulled = NaN
                onDoubleClicked: g.app.openPage("guides")
            }
        }
    }
    Rectangle {
        visible: g.app.rulers && !g.board.turned
        width: g.thick; height: g.thick
        color: Theme.solidRaised
        SmallButton { anchors.centerIn: parent; width: g.thick; height: g.thick; icon: "=panelguides"; tip: "Guides & Snapping"; onClicked: g.app.openPage("guides") }
    }
}
