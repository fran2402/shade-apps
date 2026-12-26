import QtQuick
import Shade
import ShadeOffice

// The workbook's sheets, what lies on this one, and the names formulas can use.
Item {
    id: k
    required property var app
    readonly property var sheets: office.state.sheets || []
    readonly property var here: sheets.find(s => s.current) || ({ rows: 0, cols: 0, name: "" })
    readonly property var icons: ({ table: "table", chart: "chart-line", image: "image", comment: "chat-circle", pivot: "squares-four" })
    property int renaming: -1
    property int naming: -1
    PanelPage {
        anchors.fill: parent
        anchors.bottomMargin: foot.height
        Part {
            icon: "stack"
            text: "sheets"
            tools: SmallButton { icon: "plus"; tip: "new sheet"; onClicked: k.app.commit("", false, false, () => k.app.run("home.insertSheet")) }
            Repeater {
                model: k.sheets
                delegate: Item {
                    id: one
                    required property var modelData
                    width: parent.width; height: Theme.px(28)
                    ListRow {
                        visible: k.renaming !== one.modelData.index
                        height: parent.height
                        on: one.modelData.current
                        ink: one.modelData.hidden ? Theme.textFaint : Theme.textPrimary
                        text: one.modelData.name
                        sub: one.modelData.hidden ? "hidden" : one.modelData.rows ? one.modelData.rows + " × " + one.modelData.cols : "empty"
                        onClicked: k.app.commit("", false, false, () => k.app.run(one.modelData.hidden ? "sheet.unhide" : "sheet.activate", { sheet: one.modelData.name }))
                        onDoubleClicked: k.renaming = one.modelData.index
                        tools: [
                            SmallButton { icon: "pencil-simple"; tip: "rename"; onClicked: k.renaming = one.modelData.index },
                            SmallButton { icon: "dots-three"; tip: "more"; onClicked: k.more(this, one.modelData) }
                        ]
                    }
                    Rectangle { visible: !!one.modelData.color && k.renaming !== one.modelData.index; x: 0; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(4); height: width; radius: width / 2; color: one.modelData.color || "transparent" }
                    Loader {
                        anchors.fill: parent
                        active: k.renaming === one.modelData.index
                        sourceComponent: Field {
                            text: one.modelData.name
                            Component.onCompleted: { input.forceActiveFocus(); input.selectAll() }
                            onAccepted: { const t = text.trim(); k.renaming = -1; if (t.length && t !== one.modelData.name) k.app.run("sheet.rename", { sheet: one.modelData.name, name: t }); k.app.back() }
                            onEscaped: { k.renaming = -1; k.app.back() }
                        }
                    }
                }
            }
        }
        Part {
            icon: "shapes"
            text: "objects"
            Txt { visible: !(office.state.objects || []).length && !office.state.undrawn; text: "No objects on this sheet"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: office.state.objects || []
                delegate: ListRow {
                    required property var modelData
                    icon: k.icons[modelData.kind] || "shapes"
                    on: modelData.kind === "chart" && k.app.chartId === modelData.id
                    // a comment by what it says
                    readonly property var said: modelData.kind === "comment" ? (office.state.comments || []).find(c => c.at === modelData.at) : null
                    text: said ? said.text.replace(/\s+/g, " ") : modelData.name || Theme.cap(modelData.kind)
                    sub: modelData.at
                    onClicked: { if (modelData.at.length) k.app.goTo(modelData.at); if (modelData.kind === "chart") k.app.pickChart(modelData.id); else if (modelData.kind === "comment") k.app.showTool("comment") }
                }
            }
            Txt { visible: (office.state.undrawn || 0) > 0; width: parent.width; wrapMode: Text.Wrap; text: office.state.undrawn === 1 ? "1 shape or control isn't shown here. It stays in the file." : (office.state.undrawn || 0) + " shapes and controls aren't shown here. They stay in the file."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        }
        Part {
            icon: "tag"
            text: "named ranges"
            tools: SmallButton { icon: "plus"; tip: "name selection"; onClicked: k.app.showTool("function") }
            Txt { visible: !(office.state.names || []).length; width: parent.width; wrapMode: Text.Wrap; text: "Name a cell or range to use it in formulas."; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: office.state.names || []
                delegate: ListRow {
                    id: nm
                    required property var modelData
                    boxed: true
                    text: modelData.name
                    sub: modelData.value
                    tip: modelData.formula
                    onClicked: k.app.goTo(modelData.name)
                    tools: SmallButton { icon: "trash"; tip: "delete name"; onClicked: k.app.run("formulas.deleteName", { name: nm.modelData.name }) }
                }
            }
        }
    }
    function more(b, s) {
        app.menu.show(b, 0, b.height, [
            { text: "rename", icon: "pencil-simple", run: () => k.renaming = s.index },
            { text: "copy", icon: "copy", run: () => k.app.run("sheet.move", { sheet: s.name, copy: true, to: s.index + 1 }) },
            { text: "move up", icon: "arrow-up", enabled: s.index > 0, run: () => k.app.run("sheet.move", { sheet: s.name, to: s.index - 1 }) },
            { text: "move down", icon: "arrow-down", enabled: s.index < k.sheets.length - 1, run: () => k.app.run("sheet.move", { sheet: s.name, to: s.index + 1 }) },
            { text: "hide", icon: "eye-slash", enabled: k.sheets.filter(x => !x.hidden).length > 1, run: () => k.app.run("sheet.hide", { sheet: s.name }) },
            null,
            { text: "delete", icon: "trash", enabled: k.sheets.length > 1, run: () => s.rows ? k.app.card.ask("Delete “" + s.name + "”?", "Everything on this sheet will be deleted.", [{ text: "delete", kind: "danger", run: () => k.app.run("home.deleteSheet", { sheet: s.name }) }]) : k.app.run("home.deleteSheet", { sheet: s.name }) }
        ]);
    }
    Item {
        id: foot
        anchors.bottom: parent.bottom
        width: parent.width; height: Theme.px(34)
        Rectangle { width: parent.width; height: 1; color: Theme.line }
        Txt { anchors.centerIn: parent; text: k.here.rows ? k.here.rows + (k.here.rows === 1 ? " row · " : " rows · ") + k.here.cols + (k.here.cols === 1 ? " column" : " columns") : "Empty sheet"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
    }
}
