import QtQuick
import Shade
import ShadeOffice

// One design, filled in from a list: name cards, labels. Texts and pictures get a name, a table has a
// column for each, and every line of it makes a file.
Part {
    id: l
    required property var app
    icon: "table"
    text: "Variables"
    fold: true
    key: "studio-list"
    property var fields: []
    property var rows: []
    property var active: null
    readonly property string now: app.doc.step + ":" + (app.layer ? app.layer.id : "") + open
    onNowChanged: if (open) later.restart()
    Component.onCompleted: if (open) look()
    Timer { id: later; interval: 100; onTriggered: l.look() }
    function look() {
        app.engine.ask("peek", { id: "variable.list" }, (v, e) => fields = e.length ? [] : v.variables || []);
        app.engine.ask("peek", { id: "dataset.list" }, (v, e) => { rows = e.length ? [] : v.datasets || []; active = e.length ? null : v.active });
    }
    readonly property var art: app.art
    Txt { width: parent.width; wrapMode: Text.Wrap; text: l.fields.length ? "Import a data file (.csv) whose header row contains these variable names." : "1. Bind text or images to variables. 2. Import a data file with a column for each variable. 3. Export one file per data set."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Acts {
        of: [{ text: "Bind Text", id: "variable.makeTextDynamic", enabled: !!l.art.text }, { text: "Bind Image", id: "variable.makeImageDynamic", enabled: l.art.count > 0 && /image/i.test(String(l.art.kind || "")) }, { text: "Bind Visibility", tip: "The data set controls visibility", id: "variable.makeVisibilityDynamic", enabled: l.art.count > 0 }, { text: "Import Data Sets…", id: "", enabled: l.fields.length > 0 }]
        onPicked: (i, m) => { if (m.id.length) l.app.vec(m.id, {}, () => l.look()); else l.app.choose("open", ["--title", "Import Data Sets", "--accept", "load", "--filters", JSON.stringify([{ name: "Tables", globs: ["*.csv", "*.tsv", "*.txt"] }]), l.app.here], (p) => l.app.vec("dataset.import", { path: p }, () => l.look())) }
    }
    Label { visible: l.fields.length > 0; name: "Variables" }
    Repeater {
        model: l.fields.length
        delegate: Column {
            id: f
            required property int index
            readonly property var m: l.fields[index] || ({ name: "", kind: "" })
            property bool naming: false
            width: parent.width
            ListRow {
                visible: !f.naming
                icon: ({ text: "text-t", image: "image", visibility: "eye", graph: "chart-bar" })[f.m.kind] || "text-t"
                text: f.m.name
                onClicked: f.naming = true
                tip: "Click to rename the variable"
                tools: SmallButton { icon: "trash"; tip: "Remove Variable"; onClicked: l.app.vec("variable.delete", { names: [f.m.name] }, () => l.look()) }
            }
            Loader { width: parent.width; active: f.naming; visible: active; sourceComponent: Field { implicitHeight: Theme.px(28); text: f.m.name; Accessible.name: "Variable name"; Component.onCompleted: { input.forceActiveFocus(); input.selectAll() } onAccepted: { const t = text.trim(), was = f.m.name; f.naming = false; if (t.length && t !== was) l.app.vec("variable.rename", { name: was, newName: t }, () => l.look()); l.app.back(true) } onEscaped: { f.naming = false; l.app.back(true) } } }
        }
    }
    Label { visible: l.rows.length > 0; name: l.rows.length + (l.rows.length === 1 ? " line" : " data sets") }
    Repeater {
        model: Math.min(l.rows.length, 12)
        delegate: ListRow {
            required property int index
            readonly property var m: l.rows[index] || ({ name: "", values: {} })
            number: String(index + 1)
            text: Object.keys(m.values).map(k => { const v = m.values[k]; return v && v.text !== undefined ? v.text : "" }).filter(t => String(t).length).join(", ") || m.name
            on: l.active === index || l.active === m.name
            onClicked: l.app.vec("dataset.select", { name: m.name }, () => l.look())
        }
    }
    Txt { visible: l.rows.length > 12; text: "and " + (l.rows.length - 12) + " more"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Row {
        visible: l.rows.length > 0
        spacing: Theme.s2
        Button { compact: true; icon: "bookmark-simple"; text: "Capture Data Set"; tip: "Stores the current values as a data set"; onClicked: l.app.vec("dataset.capture", {}, () => l.look()) }
        Button { compact: true; kind: "primary"; icon: "export"; text: "Export Data Sets as Files…"; onClicked: l.app.exportRows() }
    }
}
