import QtQuick
import Shade
import ShadeOffice

// Steps recorded once and done again with a click, here or to a whole folder of pictures.
Part {
    id: s
    required property var app
    icon: "record"
    text: "Actions"
    property var list: []
    property var recording: null
    property string opened: ""
    property var steps: []
    property var off: []
    Component.onCompleted: look()
    function look() { app.engine.ask("run", { id: "actions.list" }, (v, e) => { if (e.length) return; list = v.actions; recording = v.recording || null; app.recording = recording !== null; if (opened.length) read(opened) }) }
    function read(name) { opened = name; app.engine.ask("run", { id: "actions.get", params: { action: name } }, (v, e) => { steps = e.length ? [] : v.steps; off = e.length ? [] : v.disabled }) }
    function act(id, p, then) { app.engine.ask("run", { id: id, params: p }, app.answer((v) => { s.look(); if (then) then(v) })) }
    function nice(id) { const t = id.slice(id.lastIndexOf(".") + 1); return Theme.cap(t.replace(/([a-z])([A-Z0-9])/g, "$1 $2").toLowerCase()) }
    tools: SmallButton { icon: s.recording ? "stop" : "record"; on: s.recording !== null; tip: s.recording ? "Stop Recording" : "Record New Action"; onClicked: { if (!s.recording) s.app.engine.ask("run", { id: "actions.allowToolRecording", params: { enabled: true } }); s.act(s.recording ? "actions.stop" : "actions.record", {}, (v) => { if (v && v.steps !== undefined) s.app.say(v.steps + (v.steps === 1 ? " step" : " steps") + " saved in “" + v.action + "”", "done") }) } }
    Txt { visible: s.recording !== null; width: parent.width; wrapMode: Text.Wrap; text: "Recording “" + (s.recording || "") + "”. Perform the steps, then stop recording."; color: Theme.primary; font.pixelSize: Theme.fsSmall }
    Txt { visible: !s.list.length && !s.recording; width: parent.width; wrapMode: Text.Wrap; text: "Record a sequence of steps and play it back on other documents or a folder. Edits to vector objects are not recorded."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Repeater {
        model: s.list.length
        delegate: Column {
            id: a
            required property int index
            readonly property var m: s.list[index] || ({ name: "", steps: 0 })
            readonly property bool shown: s.opened === m.name
            width: parent.width
            ListRow {
                icon: a.shown ? "caret-down" : "caret-right"
                text: a.m.name
                sub: a.m.steps + (a.m.steps === 1 ? " step" : " steps")
                onClicked: { if (a.shown) s.opened = ""; else s.read(a.m.name) }
                tools: Row {
                    SmallButton { icon: "play"; tip: "Play Action"; onClicked: { s.app.settleFilter(); s.act("actions.play", { action: a.m.name }, (v) => { if (v.failed) s.app.say("Stopped at step " + (v.failed.step + 1) + ": " + v.failed.error, "warn") }) } }
                    SmallButton { icon: "folder-open"; tip: "Batch Process Folder…"; onClicked: s.folder(a.m.name) }
                    SmallButton { icon: "trash"; tip: "Delete"; onClicked: s.act("actions.delete", { action: a.m.name }) }
                }
            }
            Loader {
                width: parent.width
                active: a.shown
                visible: active
                sourceComponent: Column {
                    spacing: Theme.px(2)
                    bottomPadding: Theme.s2
                    Field { width: parent.width; implicitHeight: Theme.px(28); text: a.m.name; Accessible.name: "Action name"; onAccepted: { const t = text.trim(); if (t.length && t !== a.m.name) { s.opened = t; s.act("actions.rename", { action: a.m.name, name: t }) } s.app.back(true) } }
                    Repeater {
                        model: s.steps.length
                        delegate: ListRow {
                            id: st
                            required property int index
                            readonly property bool used: s.off.indexOf(index) < 0
                            number: String(index + 1)
                            text: s.nice(String((s.steps[index] || [""])[0]))
                            ink: used ? Theme.textPrimary : Theme.textFaint
                            tip: used ? "Disable Step" : "Enable Step"
                            onClicked: s.act("actions.toggle", { action: a.m.name, step: index })
                            tools: SmallButton { icon: "trash"; tip: "Delete Step"; onClicked: s.act("actions.delete", { action: a.m.name, step: st.index }) }
                        }
                    }
                    Choices { visible: s.recording === null; columns: 1; list: true; model: [{ text: "Append Recording", icon: "record" }]; onPicked: s.act("actions.record", { action: a.m.name }) }
                }
            }
        }
    }
    function folder(name) {
        app.chooseFolder("Source Folder", (from) => app.chooseFolder("Destination Folder", (to) => {
            if (from === to) { app.say("Choose a destination that differs from the source folder, so the originals are not overwritten", "warn"); return }
            app.say("Processing folder…");
            app.engine.ask("run", { id: "file.automate.batch", params: { action: name, input: from, output: to, format: app.exporting.format === "jpg" ? "jpg" : "png" } }, app.answer((v) => { const bad = (v.failed || v.errors || []).length, n = v.processed === undefined ? (v.files || v.outputs || []).length : typeof v.processed === "number" ? v.processed : v.processed.length; app.say(n + " files processed" + (bad ? ", " + bad + " failed" : ""), bad ? "warn" : "done") }));
        }));
    }
}
