import QtQuick
import Shade
import ShadeOffice

// The cell that is chosen, and what is in it: first in every tool's panel; `strip`: in one line over the
// cells, where no panel says it.
Item {
    id: f
    required property var app
    readonly property var ed: office.state.editing || ({ input: "", refs: [], result: null })
    width: parent ? parent.width : 0
    property bool strip: false
    implicitHeight: field.y + field.height
    Item {
        width: parent.width
        height: Theme.px(f.strip ? 30 : 26)
        Rectangle {
            id: chip
            height: parent.height
            width: Math.max(Theme.px(44), at.implicitWidth + Theme.px(18))
            radius: Theme.rControl
            color: Theme.soft(Theme.primary, 0.18)
            Txt { id: at; anchors.centerIn: parent; text: f.app.sel.many ? f.app.sel.range.split(",").pop() : f.app.sel.cell; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsSmall; width: Math.min(implicitWidth, Theme.px(120)); elide: Text.ElideRight }
        }
        Txt {
            visible: !f.strip
            anchors.left: chip.right; anchors.leftMargin: Theme.s2
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: f.app.editing ? (f.ed.result ? "= " + f.ed.result : "") : f.app.sel.text ? (f.app.sel.formula ? "= " : "") + f.app.sel.text : "Empty"
            textFormat: Text.PlainText
            color: f.app.sel.error && !f.app.editing ? Theme.red : f.app.sel.text || f.app.editing ? Theme.textBody : Theme.textFaint
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wStrong
        }
    }
    Rectangle {
        id: field
        x: f.strip ? chip.width + Theme.s2 : 0
        y: f.strip ? 0 : Theme.px(32)
        width: parent.width - x
        height: f.strip ? Theme.px(30) : Math.min(Theme.px(150), Math.max(Theme.px(30), box.implicitHeight + Theme.px(13)))
        radius: Theme.rControl
        color: Theme.inner
        border.width: 1
        border.color: box.mine ? Theme.primary : Theme.line
        clip: true
        CellEdit {
            id: box
            app: f.app
            where: "box"
            x: Theme.px(8); y: Theme.px(6)
            width: parent.width - 2 * x
            wrapMode: f.strip ? TextEdit.NoWrap : TextEdit.Wrap
            font.pixelSize: Theme.fsSmall
            Accessible.name: "Contents of " + f.app.sel.cell
            onActiveFocusChanged: if (activeFocus && !mine) { const at = cursorPosition; if (f.app.editing) { f.app.from = "box"; f.app.quick = false } else f.app.begin(null, "box"); cursorPosition = at }
        }
        Txt { visible: !box.length; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: "Value or =formula"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
    }
}
