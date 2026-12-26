import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Asset Export: objects of the vector layer that are wanted as files of their own, in several sizes.
PanelPage {
    id: page
    required property var app
    property var list: []
    property string naming: ""
    property var formats: { try { return JSON.parse(Store.value("studio/assets", "")) } catch (e) { return [{ format: "png", scale: 1 }] } }
    onFormatsChanged: Store.setValue("studio/assets", JSON.stringify(formats))
    readonly property string now: app.doc.step + ":" + (app.layer ? app.layer.id : "")
    onNowChanged: look()
    Component.onCompleted: look()
    function look() { app.engine.ask("peek", { id: "assets.list" }, (v, e) => list = e.length ? [] : v.assets) }
    function send(ids) {
        app.settleFilter();
        app.chooseFolder("Export Assets To Folder", (dir) => app.engine.ask("assets", { dir: dir, ids: ids, formats: formats }, (v, e) => { if (e.length) app.say(app.plain(e), "warn"); else app.wrote(v, dir) }));
    }
    Part {
        icon: "=panelassets"
        text: "Asset Export"
        context: page.list.length ? String(page.list.length) : ""
        Txt { visible: !page.list.length; width: parent.width; wrapMode: Text.Wrap; text: "Collect objects of a vector layer to export each as its own file. Assets update with the artwork."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.list.length
            delegate: Column {
                id: one
                required property int index
                readonly property var m: page.list[index] || ({ id: 0, name: "", bounds: null })
                width: parent.width
                ListRow {
                    visible: page.naming !== String(one.m.id)
                    icon: "shapes"; text: one.m.name; tip: "Click to rename the asset"
                    sub: one.m.bounds ? page.app.said(one.m.bounds[2]) + " × " + page.app.said(one.m.bounds[3]) : ""
                    onClicked: page.naming = String(one.m.id)
                    tools: Row {
                        SmallButton { icon: "export"; tip: "Export This Asset"; onClicked: page.send([one.m.id]) }
                        SmallButton { icon: "trash"; tip: "Remove Asset"; onClicked: page.app.vec("assets.remove", { assets: [one.m.id] }, () => page.look()) }
                    }
                }
                Loader {
                    width: parent.width
                    active: page.naming === String(one.m.id); visible: active
                    sourceComponent: Field {
                        implicitHeight: Theme.px(28); text: one.m.name; Accessible.name: "Asset name"
                        Component.onCompleted: { input.forceActiveFocus(); input.selectAll() }
                        onAccepted: { const n = text.trim(); page.naming = ""; if (n.length) page.app.vec("assets.rename", { asset: one.m.id, name: n }, () => page.look()); page.app.back(true) }
                    }
                }
            }
        }
        Choices {
            columns: 2
            model: [{ text: "Collect for Export", tip: "One asset per selected object", many: true, enabled: page.app.art.count > 0 }, { text: "As Single Asset", tip: "One asset of all selected objects", many: false, enabled: page.app.art.count > 1 }]
            onPicked: (i, m) => page.app.vec("assets.add", { multiple: m.many }, () => page.look())
        }
    }
    Part {
        icon: "export"
        text: "Export Settings"
        Repeater {
            model: page.formats.length
            delegate: Item {
                id: f
                required property int index
                readonly property var m: page.formats[index] || ({ format: "png", scale: 1 })
                function put(o) { page.formats = page.formats.map((x, i) => i === f.index ? Object.assign({}, x, o) : x) }
                width: parent.width; height: Theme.px(28)
                Drop { id: size; width: Theme.px(84); implicitWidth: 0; implicitHeight: Theme.px(28); enabled: ["svg", "pdf"].indexOf(f.m.format) < 0; options: ["0.5×", "1×", "2×", "3×", "4×"]; current: f.m.scale + "×"; onPicked: (i) => f.put({ scale: [0.5, 1, 2, 3, 4][i] }) }
                Drop { anchors.left: size.right; anchors.leftMargin: Theme.px(4); width: Theme.px(96); implicitWidth: 0; implicitHeight: Theme.px(28); options: ["PNG", "JPG", "WEBP", "SVG", "PDF"]; current: f.m.format.toUpperCase(); onPicked: (i, v) => f.put({ format: ["png", "jpg", "webp", "svg", "pdf"][i] }) }
                SmallButton { visible: page.formats.length > 1; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; tip: "Remove Scale"; onClicked: page.formats = page.formats.filter((x, i) => i !== f.index) }
            }
        }
        Choices { columns: 1; model: [{ text: "Add Scale" }]; onPicked: page.formats = page.formats.concat([{ format: "png", scale: 2 }]) }
        Button { anchors.right: parent.right; kind: "primary"; icon: "export"; text: "Export…"; enabled: page.list.length > 0; onClicked: page.send(page.list.map(a => a.id)) }
    }
}
