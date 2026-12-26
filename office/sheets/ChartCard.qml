import QtQuick
import Shade
import ShadeOffice
import ShadeSheets

// A chart on the sheet: a card with its name, drawn by the engine in the window's colors.
Floating {
    id: c
    kind: "chart"
    chosen: sheet.app.chartId === what.id
    onTaken: { sheet.held = null; sheet.app.pickChart(what.id); sheet.typing.forceActiveFocus() }
    Rectangle {
        anchors.fill: parent
        radius: Theme.rControl
        color: Theme.solidRaised
        border.width: 1; border.color: Theme.line
        Txt { x: Theme.px(10); height: 30 * c.sheet.zoom; verticalAlignment: Text.AlignVCenter; width: parent.width - 2 * x; elide: Text.ElideRight; text: c.what.title || c.what.name || "Chart"; textFormat: Text.PlainText; font.weight: Theme.wHeavy; font.pixelSize: Math.round(10 * c.sheet.zoom) }
        Drawing { anchors.fill: parent; anchors.topMargin: 30 * c.sheet.zoom; anchors.margins: 1; prims: c.what.prims || []; drawnW: c.what.w || 1; drawnH: c.what.h || 1; family: Theme.font; ink: Theme.textPrimary }
    }
}
