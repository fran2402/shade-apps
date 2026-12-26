import QtQuick
import Shade
import ShadeOffice

// Each step since the document was opened, the newest on top. Click one to go back to it; those
// after it stay until something new is done.
PanelPage {
    id: page
    required property var app
    readonly property var h: app.history
    readonly property int count: (h.steps || []).length
    Part {
        icon: "=panelhistory"
        text: "history"
        Column {
            width: parent.width
            Repeater {
                model: page.count
                delegate: ListRow {
                    required property int index
                    readonly property int at: page.count - 1 - index
                    on: at === page.h.at
                    ink: at > page.h.at ? Theme.textFaint : Theme.textPrimary
                    text: at === 0 ? "Open" : page.h.steps[at] || ""
                    onClicked: page.app.goTo(at - page.h.at)
                }
            }
        }
    }
    Part {
        icon: "=snapshots"
        text: "Snapshots"
        tools: SmallButton { icon: "plus"; tip: "New Snapshot"; onClicked: page.app.run("history.newSnapshot", {}) }
        Column {
            width: parent.width
            Repeater {
                model: (page.app.doc.snaps || []).length
                delegate: ListRow {
                    required property int index
                    readonly property var c: page.app.doc.snaps[index] || ({ id: 0, name: "" })
                    icon: "=newsnapshot"
                    text: c.name
                    tip: "Returns to this state"
                    onClicked: page.app.run("history.selectSnapshot", { snapshot: c.id })
                    tools: SmallButton { icon: "trash"; tip: "Delete Snapshot"; onClicked: page.app.run("history.deleteSnapshot", { snapshot: c.id }) }
                }
            }
        }
    }
    StepsPart { width: parent.width; app: page.app }
    Part {
        icon: "=layercomps"
        text: "Layer Comps"
        tools: SmallButton { icon: "plus"; tip: "New Layer Comp"; onClicked: page.app.run("layerComp.new", { name: "Layer Comp " + ((page.app.doc.comps || []).length + 1) }) }
        Txt { visible: !(page.app.doc.comps || []).length; width: parent.width; wrapMode: Text.Wrap; text: "Stores layer visibility, position and appearance. Use comps to compare layout variations."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Column {
            width: parent.width
            Repeater {
                model: (page.app.doc.comps || []).length
                delegate: ListRow {
                    required property int index
                    readonly property var c: page.app.doc.comps[index] || ({ id: 0, name: "" })
                    icon: "bookmark-simple"
                    text: c.name
                    onClicked: page.app.run("layerComp.apply", { comp: c.id })
                    tools: Row {
                        SmallButton { icon: "arrows-clockwise"; tip: "Update Layer Comp"; onClicked: page.app.run("layerComp.update", { comp: c.id }) }
                        SmallButton { icon: "trash"; tip: "Delete Preset"; onClicked: page.app.run("layerComp.delete", { comp: c.id }) }
                    }
                }
            }
        }
    }
}
