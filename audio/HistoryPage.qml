import QtQuick
import Shade
import ShadeOffice

// Every step since the session was opened, to go back to.
PanelPage {
    id: page
    required property var app
    readonly property var steps: Array.from(app.history.undo)
    function go(n) { if (n) app.ask("undo.to", { steps: n }) }
    Part {
        icon: "clock-counter-clockwise"; text: "history"
        ListRow { icon: page.steps.length ? "folder-open" : "caret-right"; text: "Opened"; on: !page.steps.length; onClicked: page.go(-page.steps.length) }
        Repeater { model: page.steps.length; delegate: ListRow { required property int index; icon: index === page.steps.length - 1 ? "caret-right" : ""; text: page.app.stepName(page.steps[index]); on: index === page.steps.length - 1; onClicked: page.go(index - page.steps.length + 1) } }
        ListRow { visible: !!page.app.history.redo; icon: "arrow-u-up-right"; text: "Redo " + page.app.stepName(page.app.history.redo); opacity: 0.55; onClicked: page.app.run("edit.redo") }
    }
    Part {
        visible: page.app.path.length > 0
        icon: "floppy-disk"; text: "file"
        ListRow { icon: "folder"; text: "Show in files"; onClicked: Os.detach(["shade-files", page.app.path]) }
        ListRow { icon: "copy"; text: "Save as…"; onClicked: page.app.saveCopy() }
    }
}
