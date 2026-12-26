import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Words and shapes over the picture: empty ones to begin with, and designs that only want their words.
PanelPage {
    id: p
    required property var app
    property var designs: []
    function read() { app.look("graphics.template.list", {}, (v) => { if (p) p.designs = v }) }
    Component.onCompleted: read()
    readonly property var sorts: { const o = []; for (const d of designs) if (o.indexOf(d.category) < 0) o.push(d.category); return o }
    function added() { app.page = "clip"; app.showPanel = true }
    Part {
        icon: "text-t"; text: "new"
        Choices {
            columns: 3
            tall: true
            model: [{ text: "text", icon: "text-t", id: "graphics.newText", tip: p.app.tipOf("add text at playhead", "graphics.newText") }, { text: "vertical text", icon: "=verticaltype", id: "graphics.newVerticalText" }, { text: "image…", icon: "image", id: "" },
                    { text: "rectangle", icon: "rectangle", id: "graphics.newRectangle" }, { text: "ellipse", icon: "circle", id: "graphics.newEllipse" }, { text: "polygon", icon: "polygon", id: "graphics.newPolygon" }]
            onPicked: (i, m) => {
                if (!m.id.length) { p.app.chooseOne("add image overlay", "insert", "Images and video", p.app.mediaGlobs, (f) => p.app.run("graphics.newFromFile", { path: f })); return }
                // onto the title that is chosen, or as one of its own
                const onto = p.app.hasClip && p.app.clip.kind === "title";
                p.app.run(m.id, onto ? { clip: p.app.clip.id } : {}, () => { p.added(); if (!onto && m.id === "graphics.newText") p.app.run("graphics.alignTextCenter") });
            }
        }
    }
    Repeater {
        model: p.sorts
        delegate: Part {
            id: part
            required property var modelData
            icon: "sticker"
            text: modelData
            key: "film/" + modelData
            Grid {
                width: parent.width
                columns: 2
                spacing: Theme.s2
                Repeater {
                    model: p.designs.filter(d => d.category === part.modelData)
                    delegate: Item {
                        id: cell
                        required property var modelData
                        width: (part.width - Theme.s2) / 2; height: Math.round(width * 9 / 16) + Theme.px(24)
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.name
                        Accessible.onPressAction: ma.tapped(null)
                        Sample {
                            width: parent.width; height: Math.round(width * 9 / 16); radius: Theme.px(3)
                            app: p.app; run: "graphics.template.apply"; params: ({ template: cell.modelData.id })
                            Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: ma.containsMouse ? Theme.selOutline : 1; border.color: ma.containsMouse ? Theme.primary : Theme.hair }
                        }
                        Txt { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(3); width: parent.width; elide: Text.ElideRight; text: cell.modelData.name.replace(/^.* – /, ""); textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                        Carrier {
                            id: ma
                            app: p.app
                            load: () => ({ kind: "template", id: cell.modelData.id, name: cell.modelData.name, icon: "text-t", d: cell.modelData.duration, video: true })
                            onTapped: p.app.run("graphics.template.apply", { template: cell.modelData.id }, p.added)
                            onMenu: (x, y) => p.app.menuAt(cell, x, y, [{ text: "insert at playhead", icon: "plus", run: () => ma.tapped(null) }, { text: "delete", icon: "trash", enabled: cell.modelData.source === "user", run: () => p.app.run("graphics.template.remove", { template: cell.modelData.id }, p.read) }])
                            Tip { target: ma; text: cell.modelData.description || "" }
                        }
                    }
                }
            }
        }
    }
    Part {
        icon: "package"; text: "my templates"
        ListRow { icon: "download-simple"; text: "Import title template…"; onClicked: p.app.chooseOne("import title template", "import", "Title templates", ["*.fcgt"], (f) => p.app.run("graphics.template.install", { path: f }, p.read)) }
        ListRow { icon: "floppy-disk"; text: "Save selected title as template…"; still: !(p.app.hasClip && p.app.clip.kind === "title"); opacity: still ? 0.45 : 1; onClicked: p.app.rename(p.app.clip.name, (t) => p.app.run("graphics.template.export", { name: t }, () => { p.read(); p.app.say("saved as template " + t, "done") })) }
    }
}
