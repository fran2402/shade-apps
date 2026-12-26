import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The document's artboards, its slices, and its variables.
PanelPage {
    id: page
    required property var app
    readonly property var boards: app.doc.boards || []
    readonly property var slices: app.doc.slices || []
    Part {
        icon: "=panelartboards"
        text: "Artboards"
        context: page.boards.length ? String(page.boards.length) : ""
        tools: SmallButton { icon: "file-plus"; tip: "New Artboard"; onClicked: page.app.ask("board", { op: "add" }) }
        Txt { visible: !page.boards.length; width: parent.width; wrapMode: Text.Wrap; text: "Artboards hold several designs or sizes in one document. Each one has its own layers and exports separately."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Choices {
            visible: !page.boards.length
            columns: 1
            list: true
            model: [{ text: "Convert Canvas to Artboard", icon: "file", run: () => page.app.ask("board", { op: "only" }) }, { text: "Artboard Tool", icon: "file-plus", tip: "Drag on the canvas to create an artboard", run: () => page.app.setTool("board") }]
            onPicked: (i, m) => m.run()
        }
        Repeater {
            model: page.boards.length
            delegate: ListRow {
                required property int index
                readonly property var m: page.boards[index] || ({ id: 0, name: "", box: [0, 0, 0, 0] })
                height: Theme.px(30)
                icon: "file"
                text: m.name
                sub: page.app.said(m.box[2]) + " × " + page.app.said(m.box[3])
                on: page.app.doc.board === m.id
                tip: "Double-click to fit in window"
                onClicked: page.app.chooseBoard(m.id)
                onDoubleClicked: page.app.goBoard(m)
                tools: Row {
                    SmallButton { icon: "copy"; tip: "Duplicate Artboard"; onClicked: page.app.ask("board", { op: "copy", id: m.id }) }
                    SmallButton { icon: "trash"; tip: "Delete Artboard"; onClicked: page.app.dropBoard(m.id) }
                }
            }
        }
        Button { visible: page.boards.length > 0; compact: true; icon: "export"; text: "Export Artboards…"; onClicked: page.app.exportParts("boards") }
    }
    Part {
        icon: "=toolslice"
        text: "Slices"
        context: page.slices.length ? String(page.slices.length) : ""
        tools: SmallButton { icon: "=toolslice"; tip: "Slice Tool"; onClicked: page.app.setTool("slice") }
        Txt { visible: !page.slices.length; width: parent.width; wrapMode: Text.Wrap; text: "Slices are areas of the document that export as separate files."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.slices.length
            delegate: ListRow {
                required property int index
                readonly property var m: page.slices[index] || ({ id: 0, name: "", box: [0, 0, 0, 0] })
                icon: "selection"
                text: m.name || "Slice " + (index + 1)
                sub: page.app.said(m.box[2]) + " × " + page.app.said(m.box[3])
                onClicked: page.app.goTo_(m.box)
                tools: SmallButton { icon: "trash"; tip: "Delete Slice"; onClicked: page.app.run("slice.delete", { slice: m.id }) }
            }
        }
        Acts {
            of: [{ text: "Slices from Guides", id: "slice.fromGuides", set: [] }, { text: "Divide Slice…", tip: "Divides the last slice", enabled: page.slices.length > 0, id: "slice.divide", set: [{ key: "horizontal", name: "Horizontal", from: 1, to: 20, rest: 2 }, { key: "vertical", name: "Vertical", from: 1, to: 20, rest: 2 }] }]
            onPicked: (i, m) => { if (!m.set.length) page.app.run(m.id); else page.app.tryOut({ id: m.id, text: m.text, set: m.set }, Object.assign({ slice: page.slices[page.slices.length - 1].id }, page.app.rests(m.set))) }
        }
        Button { visible: page.slices.length > 0; compact: true; icon: "export"; text: "Export Slices…"; onClicked: page.app.exportParts("slices") }
    }
    Loader { width: parent.width; active: page.app.drawing; visible: active; sourceComponent: ListPart { app: page.app } }
}
