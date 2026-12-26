import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// What a command wants to know before it runs, made from the engine's own description of it.
Popup {
    id: c
    required property var app
    property var cmd: ({ id: "", name: "", fields: [] })
    property var values: ({})
    property var given: ({})
    readonly property var fields: Array.from(cmd.fields).filter(f => given[f.id] === undefined)
    readonly property bool whole: fields.every(f => !f.need || values[f.id] !== undefined || f["default"] !== null && f["default"] !== undefined)
    function show(command, params) {
        cmd = command; given = params;
        const v = {};
        for (const f of command.fields) if (f.need && f.id === "name" && params.name === undefined) v.name = Theme.cap(command.name);
        values = v;
        open();
    }
    function put(k, v) { const n = Object.assign({}, values); if (v === undefined) delete n[k]; else n[k] = v; values = n }
    function go() {
        const p = Object.assign({}, given, values);
        for (const f of cmd.fields) if (f.need && p[f.id] === undefined && f["default"] !== null && f["default"] !== undefined) p[f.id] = f.kind === "number" ? Number(f["default"]) : f.kind === "switch" ? f["default"] === "true" : f["default"];
        const id = cmd.id, name = cmd.name;
        close();
        app.run(id, p, (v) => { if (app.byId[id].query) app.say(answerOf(v)); else app.say(name + ": done", "done") });
    }
    function answerOf(v) { const t = typeof v === "string" ? v : JSON.stringify(v); return t.length > 240 ? t.slice(0, 240) + "…" : t }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 3) : 0
    width: Theme.px(440)
    padding: Theme.s4
    background: Frost { follow: c; deep: true }
    contentItem: Column {
        spacing: Theme.s3
        Txt { width: parent.width; elide: Text.ElideRight; text: Theme.cap(c.cmd.name); font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
        Flickable {
            width: parent.width; height: Math.min(contentHeight, Theme.px(420)); contentHeight: fl.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            Column {
                id: fl
                width: parent.width - (parent.parent.contentHeight > parent.parent.height ? Theme.s3 : 0)
                spacing: Theme.px(4)
                Repeater { model: c.fields; delegate: FormField { required property var modelData; app: c.app; f: modelData; value: c.values[modelData.id]; onPut: (v) => c.put(modelData.id, v) } }
            }
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.s2
            Button { text: "cancel"; onClicked: c.close() }
            Button { kind: "primary"; text: "apply"; enabled: c.whole; onClicked: c.go() }
        }
    }
}
