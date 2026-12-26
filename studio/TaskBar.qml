import QtQuick
import Shade
import ShadeOffice

// The Contextual Task Bar: what is most often done with what is chosen, right under it. It is out of
// the way while anything is dragged, typed or tried out.
Frost {
    id: t
    deep: true
    required property var app
    required property var board
    readonly property var art: app.art
    readonly property var sheet: app.layer
    readonly property rect box: board.chosen
    readonly property bool lettered: !!art.text
    readonly property bool several: app.several
    readonly property bool pixels: !several && art.count === 0 && sheet !== null
    readonly property bool some: box.width > 0 && (art.count > 0 || app.together !== null || pixels && sheet.kind !== "group")
    // where the box is seen, and where there is room: under it, else over it, else inside at the bottom
    readonly property real gap: Theme.px(18)
    readonly property real under: (box.y + box.height - board.origin.y) * board.zoom + gap
    readonly property real over: (box.y - board.origin.y) * board.zoom - gap - height
    readonly property real highest: board.ruled + Theme.px(4)
    readonly property real lowest: board.height - height - Theme.s2
    readonly property bool seen: (box.x + box.width - board.origin.x) * board.zoom > 0 && (box.x - board.origin.x) * board.zoom < board.width && under - gap > 0 && over + height + gap < board.height
    visible: app.taskBar && app.doc.open === true && app.tool === "move" && some && seen && !board.busy && !board.turned && !board.space && !app.pull && !app.engine.state.typing && app.filter === null
    x: Math.round(Math.max(board.ruled + Theme.px(4), Math.min(board.width - width - Theme.s2, (box.x + box.width / 2 - board.origin.x) * board.zoom - width / 2)))
    y: Math.round(under <= lowest ? under : over >= highest ? over : lowest)
    width: row.width + 2 * Theme.px(5); height: Theme.px(38)
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Contextual Task Bar"

    readonly property var acts: several ? [
            { icon: "align-center-horizontal", tip: "Horizontal Align Center", run: () => app.align("horizontal", "center") },
            { icon: "align-center-vertical", tip: "Vertical Align Center", run: () => app.align("vertical", "center") },
            { icon: "=panelalign", tip: "Align Panel", run: () => app.openPage("place") },
            art.count > 1 ? { icon: "=unite", tip: "Unite", run: () => app.vec("object.pathfinder.unite") } : null,
            { icon: "=group", text: "Group", tip: "Group (Ctrl+G)", run: () => app.group() }
        ] : pixels ? [
            sheet.kind === "pixels" || sheet.kind === "smart" ? { icon: "=removebackground", text: "Remove Background", run: () => app.run("layer.removeBackground") } : null,
            { icon: sheet.mask ? "=releaseopacitymask" : "=addlayermask", tip: sheet.mask ? "Delete Layer Mask" : app.picked ? "Add Mask from Selection" : "Add Layer Mask", run: () => app.toggleMask() },
            { icon: "=paneladjustments", tip: "Adjustments Panel", run: () => app.openPage("adjust") }
        ] : [
            lettered ? { icon: "=paneltype", text: "Type", tip: "Type Panel", run: () => app.openPage("type") } : { icon: "=panelpaths", text: "Edit Path", tip: "Direct Selection Tool", run: () => app.setTool("node") },
            lettered ? { icon: "=createoutlines", tip: "Create Outlines", run: () => app.vec("type.createOutlines") } : null,
            art.group ? { icon: "=ungroup", tip: "Ungroup (Ctrl+Shift+G)", run: () => app.vec("object.ungroup") } : null,
            { icon: "arrow-up", tip: "Bring Forward (Ctrl+])", run: () => app.arrange("bringForward") },
            { icon: "arrow-down", tip: "Send Backward (Ctrl+[)", run: () => app.arrange("sendBackward") }
        ]
    // (a click beside the buttons is not one on the picture)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: (w) => w.accepted = false }
    Row {
        id: row
        x: Theme.px(5)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(2)
        Repeater {
            model: t.art.count > 0 ? ["fill", "stroke"] : []
            delegate: Item {
                id: dot
                required property string modelData
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(28); height: Theme.px(28)
                Ink {
                    id: well
                    anchors.centerIn: parent
                    width: Theme.px(20); height: Theme.px(20)
                    ink: t.app[dot.modelData]
                    Accessible.name: Theme.cap(dot.modelData)
                    onClicked: t.app.pickColor(well, String(ink).charAt(0) === "#" ? ink : "", true, (v, last) => t.app.setColor(dot.modelData, v, last))
                }
            }
        }
        Repeater {
            model: t.visible ? t.acts.filter(a => a !== null) : []
            delegate: Loader {
                required property var modelData
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: modelData.text ? wide : small
                Component { id: wide; Button { compact: true; icon: modelData.icon; text: modelData.text; onClicked: modelData.run() } }
                Component { id: small; SmallButton { icon: modelData.icon; tip: modelData.tip; onClicked: modelData.run() } }
            }
        }
        SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "copy-simple"; tip: "Duplicate (Ctrl+J)"; onClicked: t.app.duplicate() }
        SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "trash"; tip: "Delete"; onClicked: t.app.ask("delete") }
        SmallButton { id: more; anchors.verticalCenter: parent.verticalCenter; icon: "dots-three"; tip: "More Options"; onClicked: t.app.offerHere(more, 0, more.height, t.board.toCanvas(t.x, t.y)) }
    }
}
