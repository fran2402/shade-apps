import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Paragraph and character styles: how text looks, under a name. Click one to use it.
PanelPage {
    id: page
    required property var app
    readonly property bool text: !!app.art.text
    readonly property string now: app.doc.step + ":" + (app.layer ? app.layer.id : "")
    signal stale()
    onNowChanged: later.restart()
    Timer { id: later; interval: 120; onTriggered: page.stale() }
    // (letters that are marked while writing are the ones meant)
    function meant(p) { const t = app.art.type; return t && t.marked ? Object.assign({ id: t.id, start: t.marked[0], end: t.marked[1] }, p) : p }
    component Kept: Part {
        id: k
        required property string base
        property var list: []
        property string naming: ""
        function look() { page.app.engine.ask("peek", { id: base + ".list" }, (v, e) => list = e.length ? [] : v.styles) }
        Component.onCompleted: look()
        Connections { target: page; function onStale() { k.look() } }
        tools: SmallButton { icon: "plus"; tip: page.text ? "New Style from Selection" : "New Style"; onClicked: page.app.vec(k.base + ".new", page.text ? page.meant({}) : { attrs: {} }, () => k.look()) }
        Repeater {
            model: k.list.length
            delegate: Column {
                id: one
                required property int index
                readonly property var m: k.list[index] || ({ name: "", uses: 0, attrs: {} })
                readonly property bool normal: /^\[?Normal/.test(m.name)
                width: parent.width
                ListRow {
                    visible: k.naming !== one.m.name || one.normal
                    icon: k.icon
                    text: String(one.m.name).replace(/^\[|\]$/g, "")
                    sub: one.m.uses ? one.m.uses + "×" : ""
                    boldFace: /bold/i.test(String((one.m.attrs || {}).style || ""))
                    tip: page.text ? "Click to apply the style" : "Select text to apply the style"
                    onClicked: if (page.text) page.app.vec(k.base + ".apply", page.meant({ name: one.m.name, clearOverrides: true }))
                    tools: Row {
                        SmallButton { visible: page.text; icon: "arrows-clockwise"; tip: "Redefine Style from Selection"; onClicked: page.app.vec(k.base + ".redefine", { name: one.m.name }, () => k.look()) }
                        SmallButton { visible: !one.normal; icon: "pencil-simple"; tip: "Rename Style"; onClicked: k.naming = one.m.name }
                        SmallButton { icon: "copy-simple"; tip: "Duplicate Style"; onClicked: page.app.vec(k.base + ".duplicate", { name: one.m.name }, () => k.look()) }
                        SmallButton { visible: !one.normal; icon: "trash"; tip: "Delete Style"; onClicked: page.app.vec(k.base + ".delete", { name: one.m.name }, () => k.look()) }
                    }
                }
                Loader {
                    width: parent.width
                    active: k.naming === one.m.name && !one.normal
                    visible: active
                    sourceComponent: Field {
                        implicitHeight: Theme.px(28); text: one.m.name; Accessible.name: "Style name"
                        Component.onCompleted: { input.forceActiveFocus(); input.selectAll() }
                        onAccepted: { const n = text.trim(), from = one.m.name; k.naming = ""; if (n.length && n !== from) page.app.vec(k.base + ".rename", { name: from, to: n }, () => k.look()); page.app.back(true) }
                    }
                }
            }
        }
    }
    Kept { base: "paraStyle"; icon: "=paneltextstyles"; text: "Paragraph Styles" }
    Kept { base: "charStyle"; icon: "=characterstyles"; text: "Character Styles" }
    Txt { width: parent.width; wrapMode: Text.Wrap; text: page.text ? "The plus button saves the look of the selected text as a style." : "Select a type object to apply a style or create one from it."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
}
