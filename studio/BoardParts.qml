import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// One artboard: its name, place, size and background.
Part {
    id: p
    required property var app
    property var m
    icon: "=toolboard"
    text: "Artboard"
    readonly property var presets: Tools.boardSizes
    Field { width: parent.width; implicitHeight: Theme.px(28); text: p.m.name; Accessible.name: "Artboard name"; onAccepted: { p.app.run("layer.artboard.set", { layer: p.m.id, name: text.trim() || p.m.name }); p.app.back(true) } }
    Pairs { model: ["X", "Y", "W", "H"].map((n, i) => ({ name: n, value: p.app.said(p.m.box[i]) })); onTyped: (i, v) => p.app.sizeBoard(p.m, i, v) }
    Drop {
        anchors.verticalCenter: undefined
        width: parent.width; implicitWidth: 0; implicitHeight: Theme.px(28)
        searchable: false
        options: p.presets.slice(1).map(z => z[0])
        current: { const z = p.presets.find(z => z[1] === p.m.box[2] && z[2] === p.m.box[3]); return z ? z[0] : "Custom" }
        onPicked: (i) => { const z = p.presets[i + 1]; p.app.ask("board", { op: "set", id: p.m.id, stay: true, box: [p.m.box[0], p.m.box[1], z[1], z[2]] }) }
    }
    Label { name: "Background" }
    Choices { columns: 3; model: [["white", "White"], ["black", "Black"], ["transparent", "Transparent"]].map(c => ({ text: c[1], id: c[0], on: p.m.paper === c[0] })); onPicked: (i, c) => p.app.run("layer.artboard.set", { layer: p.m.id, background: c.id }) }
    Acts { of: [{ text: "Portrait / Landscape", tip: "Swaps width and height", run: () => p.app.ask("board", { op: "set", id: p.m.id, stay: true, box: [p.m.box[0], p.m.box[1], p.m.box[3], p.m.box[2]] }) }, { text: "Duplicate Artboard", run: () => p.app.ask("board", { op: "copy", id: p.m.id }) }]; onPicked: (i, c) => c.run() }
}
