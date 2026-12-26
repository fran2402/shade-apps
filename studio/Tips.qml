import QtQuick
import Shade
import ShadeOffice

// The brush presets: click one to paint with it.
Column {
    id: tipsBox
    required property var app
    property bool all: false
    property bool naming: false
    spacing: Theme.px(6)
    readonly property var list: tipsBox.app.tips
    Choices {
        columns: 3
        faceH: Theme.px(30)
        face: Component { Item { readonly property var m: parent && parent.m ? parent.m : ({}); anchors.fill: parent; Shot { anchors.fill: parent; office: tipsBox.app.engine; key: m.name ? "tip:" + m.name + Theme.textPrimary : ""; arg: ({ color: String(Theme.textPrimary), name: m.name || "", w: Math.round(width * 1.5), h: Math.round(height * 1.5) }) } } }
        model: (tipsBox.all ? tipsBox.list : tipsBox.list.slice(0, 6)).map(b => ({ text: b.name, raw: true, name: b.name, tip: b.name, on: tipsBox.app.options.preset === b.name }))
        onPicked: (i, m) => tipsBox.app.engine.ask("opt", { key: "preset", value: m.on ? null : m.name })
    }
    Choices { list: true; columns: 2; model: [{ text: tipsBox.all ? "Show Less" : "All " + tipsBox.list.length + " Brushes", icon: tipsBox.all ? "caret-up" : "caret-down" }, { text: "Import Brushes…", icon: "folder-open" }, { text: "New Brush Preset", icon: "bookmark-simple", tip: "Saves the current size, hardness and settings" }, { text: "Delete Brush", icon: "trash", enabled: !!tipsBox.app.options.preset }]
              onPicked: (i) => {
                  if (i === 0) tipsBox.all = !tipsBox.all;
                  else if (i === 1) tipsBox.app.loadBrushes();
                  else if (i === 2) tipsBox.naming = true;
                  else tipsBox.app.run("brush.presets.delete", { name: tipsBox.app.options.preset }, () => { tipsBox.app.engine.ask("opt", { key: "preset", value: null }); tipsBox.app.lookUp() });
              } }
    Loader { width: parent.width; active: tipsBox.naming; visible: active; sourceComponent: Field { implicitHeight: Theme.px(28); placeholder: "Preset name, then Enter"; Accessible.name: "Name of the brush"; Component.onCompleted: input.forceActiveFocus(); onAccepted: { const n = text.trim(); if (!n.length) return; tipsBox.naming = false; tipsBox.app.ask("keepBrush", { name: n }, () => { tipsBox.app.lookUp(); tipsBox.app.say("“" + n + "” was added to the brush presets", "done") }); tipsBox.app.back(true) } onEscaped: { tipsBox.naming = false; tipsBox.app.back(true) } } }
}
