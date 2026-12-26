import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Rulers, guides, the grid, and what things snap to while they are moved, scaled or drawn.
PanelPage {
    id: page
    required property var app
    readonly property var guides: app.doc.guides || [[], []]
    readonly property int count: guides[0].length + guides[1].length
    function make(level) { app.guidesShown = true; app.run("view.newGuide", { orientation: level ? "horizontal" : "vertical", position: Math.round((level ? app.doc.h : app.doc.w) / 2) }) }
    Trial { app: page.app }
    Part {
        icon: "magnet"
        text: "Snapping"
        SwitchLine { name: "Smart Guides"; on: page.app.smart; onToggled: (v) => page.app.smart = v }
        SwitchLine { name: "Snap to Grid"; on: page.app.toGrid; onToggled: (v) => { page.app.toGrid = v; if (v) page.app.mesh = true } }
        SwitchLine { name: "Snap to Pixel"; on: page.app.toPixel; onToggled: (v) => page.app.toPixel = v }
        SwitchLine { name: "Live Corner Widgets"; on: page.app.widgets; onToggled: (v) => page.app.widgets = v }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Hold Ctrl while dragging to suspend snapping."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        icon: "=panelguides"
        text: "Guides"
        context: page.count ? String(page.count) : ""
        SwitchLine { name: "Rulers"; on: page.app.rulers; onToggled: (v) => page.app.rulers = v }
        SwitchLine { name: "Show Guides"; on: page.app.guidesShown; onToggled: (v) => page.app.guidesShown = v }
        SwitchLine { name: "Lock Guides"; on: page.app.guidesLocked; onToggled: (v) => page.app.guidesLocked = v }
        Txt { visible: !page.count; width: parent.width; wrapMode: Text.Wrap; text: "Drag from a ruler to create a guide. Drag a guide back to the ruler to delete it."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: 2
            delegate: Column {
                id: way
                required property int index
                readonly property string axis: index ? "horizontal" : "vertical"
                visible: page.guides[index].length > 0
                width: parent.width
                spacing: Theme.px(4)
                Label { name: way.index ? "Horizontal" : "Vertical" }
                Repeater {
                    model: page.guides[way.index].length
                    delegate: Item {
                        id: one
                        required property int index
                        width: way.width; height: Theme.px(26)
                        NumBox { width: parent.width - del.width - Theme.px(4); name: way.index ? "Y" : "X"; value: String(page.app.said(page.guides[way.index][one.index] || 0)); onTyped: (v) => page.app.run("view.moveGuide", { orientation: way.axis, index: one.index, position: page.app.meant(v) }) }
                        SmallButton { id: del; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; tip: "Delete Guide"; onClicked: page.app.run("view.deleteGuide", { orientation: way.axis, index: one.index }) }
                    }
                }
            }
        }
        Acts {
            of: [{ text: "New Vertical", tip: "Creates a guide at the center", run: () => page.make(false) }, { text: "New Horizontal", tip: "Creates a guide at the center", run: () => page.make(true) },
                    { text: "New Guide Layout…", tip: "Columns, rows and margins", id: "view.newGuideLayout", set: [{ key: "columns", name: "Columns", from: 0, to: 24, rest: 3 }, { key: "gutter", name: "Gutter", from: 0, to: 200, rest: 20, unit: " px" }, { key: "rows", name: "Rows", from: 0, to: 24, rest: 0 }, { key: "margin", name: "Margin", from: 0, to: 500, rest: 0, unit: " px" }, { key: "clearExisting", name: "Clear Existing Guides", kind: "switch", rest: true }] },
                    { text: "Clear Guides", enabled: page.count > 0, run: () => page.app.run("view.clearGuides") }]
            onPicked: (i, m) => { if (m.run) m.run(); else { page.app.guidesShown = true; page.app.tryOut(m, page.app.rests(m.set)) } }
        }
    }
    Part {
        icon: "=toolgrid"
        text: "Grid"
        SwitchLine { name: "Show Grid"; on: page.app.mesh; onToggled: (v) => page.app.mesh = v }
        SlideLine { name: "Spacing"; from: 4; to: 200; step: 1; resetTo: 50; format: (v) => Math.round(v) + " px"; value: page.app.cell; onMoved: (v) => page.app.cell = Math.round(v) }
    }
}
