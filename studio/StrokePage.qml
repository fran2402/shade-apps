import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The outline of the chosen shapes, with everything that can be set of one; with nothing chosen, of the next one drawn.
PanelPage {
    id: page
    required property var app
    readonly property var art: app.art
    readonly property var line: art.line || null
    readonly property bool some: art.count > 0
    readonly property bool lined: line !== null && (!some || app.stroke.length > 0)
    Part {
        icon: "=panelstroke"
        text: "Stroke"
        context: page.some ? "" : "New objects"
        tools: [
            SmallButton { visible: page.some; icon: "=addnewstroke"; tip: "Add New Stroke"; onClicked: rows.add("stroke") },
            SmallButton { visible: rows.shown.length > 1; icon: "copy"; tip: "Duplicate Stroke"; onClicked: rows.copy() },
            SmallButton { visible: rows.shown.length > 1; icon: "trash"; tip: "Delete Stroke"; onClicked: rows.remove(rows.at) }
        ]
        // (several: which of them is edited, and what lies over what)
        StackList { id: rows; visible: shown.length > 1; app: page.app; only: "stroke" }
        Txt { visible: !page.lined; width: parent.width; wrapMode: Text.Wrap; text: "Choose a stroke color to edit the stroke."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        ColorLine { app: page.app; name: "color"; canBeNone: true; current: page.app.stroke; onPicked: (v, last) => page.app.setColor("stroke", v, last) }
        SizeLine {
            visible: page.lined
            app: page.app
            name: "Weight"; looks: ""; unit: " px"; least: 0.1; most: 1000
            sizes: [0.25, 0.5, 1, 1.5, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 30, 40, 60, 80, 120, 200]
            size: page.line && !(page.line.mixed && page.line.mixed.weight) ? page.line.width : null
            set: (v) => ["vec:stroke.set", { weight: v }]
        }
        Loader { width: parent.width; active: page.lined; visible: active; sourceComponent: LineParts { app: page.app } }
    }
    Part {
        visible: page.some && page.lined
        icon: "=gradientalongstroke"
        text: "Gradient on Stroke"
        fold: true
        key: "studio-line-gradient"
        FadeParts { app: page.app; bare: true; line: true }
    }
    Part {
        visible: page.some && page.lined
        icon: "=panelbrushes"
        text: "Brush & Overprint"
        fold: true
        key: "studio-line-more"
        Item {
            width: parent.width; height: Theme.px(28)
            Txt { anchors.verticalCenter: parent.verticalCenter; width: parent.width - brushes.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: page.line && page.line.brush ? String(page.line.brush) : "Basic stroke"; font.pixelSize: Theme.fsSmall }
            SmallButton { id: brushes; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "=panelbrushes"; tip: "Brushes"; onClicked: page.app.showPage("brushes") }
        }
        Acts {
            readonly property bool brushed: !!page.line && !!page.line.brush
            of: [{ text: "Remove Brush Stroke", tip: "Restores the basic stroke", id: "brush.remove", enabled: brushed }, { text: "Expand Brush Stroke", tip: "Converts the brush stroke to paths", id: "object.expandBrush", enabled: brushed }, { text: "Outline Stroke", tip: "Converts the stroke to a filled path", id: "object.path.outlineStroke" }]
            onPicked: (i, m) => page.app.vec(m.id)
        }
        SwitchLine { name: "Overprint Stroke"; on: !!page.line && page.line.overprint === true; onToggled: (v) => page.app.vec("object.setOverprint", { stroke: v }) }
        SwitchLine { name: "Overprint Fill"; on: page.art.fillOverprint === true; onToggled: (v) => page.app.vec("object.setOverprint", { fill: v }) }
    }
}
