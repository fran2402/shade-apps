import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Everything that selects by what things are, and selections kept under a name.
PanelPage {
    id: page
    required property var app
    property var kept: []
    readonly property string now: app.doc.step + ":" + (app.layer ? app.layer.id : "")
    onNowChanged: look()
    Component.onCompleted: look()
    function look() { app.engine.ask("peek", { id: "select.savedList" }, (v, e) => kept = e.length ? [] : v) }
    Trial { app: page.app }
    Part {
        icon: "bookmark-simple"
        text: "Saved Selections"
        Txt { visible: !page.kept.length; width: parent.width; wrapMode: Text.Wrap; text: "Save the selected objects under a name and select them again later."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater { model: page.kept; delegate: ListRow { required property var modelData; icon: "selection-all"; text: modelData; tip: "Selects these objects"; onClicked: page.app.vec("select.recall", { name: modelData }) } }
        Acts {
            of: [{ text: "Save Selection", enabled: page.app.art.count > 0, id: "select.save" }, { text: "Update Selection", tip: "Replaces the last recalled selection", enabled: page.app.art.count > 0 && page.kept.length > 0, id: "select.update" }]
            onPicked: (i, m) => page.app.vec(m.id, {}, () => page.look())
        }
    }
    Commands { app: page.app; group: "same" }
    Commands { app: page.app; group: "object" }
    Commands { app: page.app; group: "layers" }
}
