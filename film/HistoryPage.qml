import QtQuick
import Shade
import ShadeOffice

// Every step since the project was opened, to go back to; and what one wants to remember about it.
PanelPage {
    id: page
    required property var app
    property var h: ({ undo: [], redo: [] })
    property string notes: ""
    function read() { app.look("history.list", {}, (v) => { if (page) page.h = v }) }
    readonly property var step: [app.doc.undo, app.doc.redo, app.doc.epoch, app.seq]
    onStepChanged: again.restart()
    Timer { id: again; interval: 60; onTriggered: page.read() }
    Component.onCompleted: { read(); app.look("project.notes", {}, (v) => { if (page) page.notes = typeof v === "string" ? v : v && (v.notes || v.text) || "" }) }
    // back or forward by so many steps, one after another
    function go(n) { if (!n) return; app.look(n < 0 ? "edit.undo" : "edit.redo", {}, () => page.go(n < 0 ? n + 1 : n - 1)) }
    Part {
        icon: "clock-counter-clockwise"; text: "history"
        tools: SmallButton { id: hm; icon: "dots-three"; tip: "more"; onClicked: page.app.menuAt(hm, 0, height, [{ text: "clear redo steps", icon: "broom", enabled: page.h.redo.length > 0, run: () => page.app.run("history.deleteRedoable", {}, page.read) }, { text: "clear history…", icon: "trash", enabled: page.h.undo.length > 0, run: () => page.app.askFirst("Clear history?", "The project stays as it is, but you can't undo anything done before now.", [{ text: "clear history", kind: "danger", run: () => page.app.run("history.clear", {}, page.read) }]) }]) }
        ListRow { icon: "folder-open"; text: "Project opened"; on: !page.h.undo.length; onClicked: page.go(-page.h.undo.length) }
        Repeater { model: page.h.undo.length; delegate: ListRow { required property int index; icon: index === page.h.undo.length - 1 ? "caret-right" : ""; text: page.app.us(page.h.undo[index] || ""); on: index === page.h.undo.length - 1; onClicked: page.go(index - page.h.undo.length + 1) } }
        Repeater { model: page.h.redo.length; delegate: ListRow { required property int index; readonly property int at: page.h.redo.length - 1 - index; text: page.app.us(page.h.redo[at] || ""); opacity: 0.5; onClicked: page.go(index + 1) } }
    }
    Part { icon: "note-pencil"; text: "notes"; Writing { width: parent.width; height: Math.max(Theme.px(110), implicitHeight); text: page.notes; placeholder: "Write notes about this project"; onDone: (s) => { page.notes = s; page.app.run("project.setNotes", { text: s }) } } }
    Part {
        visible: page.app.path.length > 0
        icon: "floppy-disk"; text: "file"; fold: true; key: "film/file"
        ListRow { icon: "folder"; text: "Show in files"; onClicked: Os.detach(["shade-files", page.app.path]) }
        ListRow { icon: "arrow-counter-clockwise"; text: "Revert to saved…"; onClicked: page.app.askFirst("Revert to the saved project?", "Changes made since the last save will be lost.", [{ text: "revert", kind: "danger", run: () => page.app.run("file.revert") }]) }
        ListRow { icon: "clock"; text: "Auto-saves…"; tip: "open an auto-save or import its sequences"; onClicked: page.app.project("copies") }
        ListRow { icon: "gear-six"; text: "Project settings…"; onClicked: page.app.project() }
    }
}
