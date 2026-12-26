import QtQuick
import Shade

// The card the drawn controls sit in, the same as Slide's: the name (and a quieter line) on top,
// the value in a box on the right, then the control itself on a stage `stageH` tall. Takes the
// keyboard focus like a slider (the control handles its keys); the edge lights while it has it.
Rectangle {
    id: v
    property string text
    property string sub
    property string readout
    // the value typed in its box, as the numbers in it; unset: it can only be read
    property var typed: null
    property real stageH: Theme.px(96)
    default property alias stage: area.data
    readonly property alias stageW: area.width
    readonly property int padX: Theme.s3
    readonly property int padY: Theme.px(10)

    width: parent ? (parent.cell !== undefined ? parent.cell : parent.width) : 0
    implicitHeight: 2 * padY + head.height + Theme.px(10) + stageH
    height: implicitHeight
    radius: Theme.rControl
    color: Theme.inner
    opacity: enabled ? 1 : 0.4
    activeFocusOnTab: true
    border.width: activeFocus ? 1 : 0
    border.color: Theme.primary
    Accessible.name: text
    Accessible.description: readout

    Item {
        id: head
        x: v.padX; y: v.padY
        width: v.width - 2 * v.padX
        height: Math.max(nm.implicitHeight, box.height)
        Row {
            id: names
            spacing: Theme.s2
            width: (box.visible ? box.x - Theme.s2 : head.width)
            anchors.verticalCenter: parent.verticalCenter
            Txt { id: nm; text: v.text; font.weight: Theme.wStrong; elide: Text.ElideRight; width: Math.min(implicitWidth, names.width) }
            Txt { visible: v.sub.length > 0 && width > Theme.px(30); text: v.sub; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.baseline: nm.baseline
                  elide: Text.ElideRight; width: Math.min(implicitWidth, names.width - nm.width - names.spacing) }
        }
        ValueBox {
            id: box
            visible: v.readout.length > 0
            anchors.right: parent.right
            text: v.readout
            name: v.text
            editable: !!v.typed
            onTyped: (n) => { if (n.length) v.typed(n) }
        }
    }
    Item {
        id: area
        x: v.padX
        y: head.y + head.height + Theme.px(10)
        width: v.width - 2 * v.padX
        height: v.stageH
    }
}
