import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The picture's red, green and blue one by one, and masks that are kept as channels of their own.
PanelPage {
    id: page
    required property var app
    readonly property var d: app.doc
    readonly property var view: d.channels || ({})
    readonly property var alphas: d.alphas || []
    readonly property var names: ({ Rgb: ["red", "green", "blue"], Cmyk: ["cyan", "magenta", "yellow", "black"], Lab: ["lightness", "a", "b"], Grayscale: ["gray"] })[d.mode] || ["red", "green", "blue"]
    readonly property var inks: ({ red: String(Theme.red), green: String(Theme.green), blue: "#61afef", cyan: "#56b6c2", magenta: "#c678dd", yellow: String(Theme.yellow), black: "#5c6370" })
    function hidden(i) { return !!(view.colorHidden && view.colorHidden[i]) }
    readonly property bool all: names.every((n, i) => !hidden(i))
    Trial { app: page.app }
    Part {
        icon: "=panelchannels"
        text: "Colors"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Click a channel to target it. The eye toggles its visibility."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        ListRow { icon: "=panelchannels"; text: "All Channels"; on: page.whole; onClicked: { page.app.run("channel.target", { channel: "composite" }); if (!page.all) page.app.run("channel.setVisible", { channel: "composite", visible: true }) } }
        Repeater {
            model: page.names.length
            delegate: ListRow {
                id: c
                required property int index
                readonly property string name: page.names[index]
                readonly property bool seen: !page.hidden(index)
                text: Theme.cap(name)
                indent: Theme.px(20)
                ink: seen ? Theme.textPrimary : Theme.textFaint
                on: !page.whole && page.aimed.indexOf(index) >= 0
                onClicked: page.app.run("channel.target", { channel: name })
                Rectangle { x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(12); height: width; radius: width / 2; color: page.inks[c.name] || Theme.textMuted }
                tools: Row {
                    SmallButton { icon: "=loadchannelasselection"; tip: "Load Channel as Selection"; onClicked: page.app.run("select.loadSelection", { channel: c.name }) }
                    SmallButton { icon: "copy"; tip: "Duplicate Channel"; onClicked: page.app.run("channel.duplicate", { channel: c.name }) }
                    SmallButton { icon: c.seen ? "eye" : "eye-slash"; tip: c.seen ? "Hide" : "Show"; onClicked: page.app.run("channel.setVisible", { channel: c.name, visible: !c.seen }) }
                }
            }
        }
    }
    readonly property var aimed: view.selectedColors || []
    readonly property bool whole: !aimed.length || aimed.length === names.length
    Part {
        icon: "=addlayermask"
        text: "Alpha Channels"
        tools: SmallButton { icon: "plus"; tip: page.app.picked ? "Save Selection as Channel" : "New Channel"; onClicked: page.app.run("channel.new", page.app.picked ? { fill: "selection" } : {}) }
        Txt { visible: !page.alphas.length; width: parent.width; wrapMode: Text.Wrap; text: "Saved selections are stored with the document and can be loaded again at any time."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.alphas.length
            delegate: ListRow {
                id: a
                required property int index
                readonly property var m: page.alphas[index]
                readonly property string name: typeof m === "string" ? m : m ? m.name : ""
                readonly property bool seen: !!(page.view.alphaVisible && page.view.alphaVisible[index])
                icon: "=addlayermask"
                text: name
                onClicked: page.app.run("select.loadSelection", { channel: index + page.names.length }, () => page.app.say("selected", "done"))
                tip: "Click to load as selection"
                tools: Row {
                    SmallButton { icon: a.seen ? "eye" : "eye-slash"; tip: a.seen ? "Hide" : "Show as Overlay"; onClicked: page.app.run("channel.setVisible", { channel: a.name, visible: !a.seen }) }
                    SmallButton { icon: "paint-brush"; tip: "Edit Channel"; onClicked: page.app.run("channel.target", { channel: a.name }) }
                    SmallButton { icon: "trash"; tip: "Delete"; onClicked: page.app.run("channel.delete", { channel: a.name }) }
                }
            }
        }
    }
    Part {
        icon: "=applyimage"
        text: "Apply Image"
        fold: true
        key: "studio-mixin"
        Choices {
            columns: 2
            model: [{ text: "Apply Image", tip: "Blends a channel of the composite into the selected layer", id: "image.applyImage" }, { text: "Channel Mixer", tip: "Sets how much each source channel contributes", id: "layer.newAdjustmentLayer.channelMixer" }]
            onPicked: (i, m) => {
                if (i) { page.app.run(m.id, {}, () => page.app.openPage("adjust")); return }
                const from = ["composite"].concat(page.names).map(n => ({ value: n, text: n === "composite" ? "RGB" : n }));
                page.app.tryOut({ id: m.id, text: m.text, set: [{ key: "source", at: "channel", name: "channel", kind: "list", options: from, rest: "red" }, { key: "blending", name: "Blending", kind: "list", options: ["normal", "multiply", "screen", "overlay", "softLight", "hardLight", "darken", "lighten", "difference", "add", "subtract"].map(v => ({ value: v, text: v.replace(/[A-Z]/g, c => " " + c.toLowerCase()) })), rest: "multiply" }, { key: "opacity", name: "Strength", from: 0, to: 100, rest: 100, unit: "%" }] },
                                { source: { layer: "merged", channel: page.names[0] }, blending: "multiply", opacity: 100 });
            }
        }
    }
}
