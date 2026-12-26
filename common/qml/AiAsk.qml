import QtQuick
import Shade

// The ask field, scoped to what is on screen: the sparkle, the scope as a chip ("this thread",
// "this document"), the question, and ctrl j (the same key in every app) on the right.
// Enter asks; Esc gives the focus back.
Rectangle {
    id: f
    property string scope
    property string placeholder: "Ask a question"
    property alias text: input.text
    property alias input: input
    property bool busy: false
    signal asked(string question)
    signal escaped()
    function focusField() { input.forceActiveFocus(); input.selectAll() }

    implicitHeight: Theme.control + Theme.px(4)
    implicitWidth: Theme.px(320)
    radius: Theme.rControl
    color: Theme.aiFill
    border.width: 1
    border.color: input.activeFocus ? Theme.aiEdge : Theme.aiCardEdge

    AiMark { id: mark; x: Theme.px(10); size: Theme.px(14); anchors.verticalCenter: parent.verticalCenter }
    Rectangle {
        id: chip
        visible: f.scope.length > 0
        x: mark.x + mark.width + Theme.px(8)
        width: sc.implicitWidth + Theme.px(12); height: Theme.px(20); radius: Theme.px(2)
        color: Theme.aiChip
        anchors.verticalCenter: parent.verticalCenter
        Txt { id: sc; anchors.centerIn: parent; text: f.scope; color: Theme.textPrimary; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
    }
    TextInput {
        id: input
        anchors.left: chip.visible ? chip.right : mark.right
        anchors.leftMargin: Theme.px(8)
        anchors.right: keys.left
        anchors.rightMargin: Theme.px(8)
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.textPrimary
        selectionColor: Theme.soft(Theme.ai, 0.35)
        selectedTextColor: Theme.textPrimary
        font.family: Theme.font
        font.styleName: ""
        font.weight: Theme.wBody
        font.pixelSize: Theme.fsBody
        clip: true
        onAccepted: if (text.trim().length) f.asked(text.trim())
        Keys.onEscapePressed: f.escaped()
        Txt {
            visible: !input.text.length && !input.preeditText.length
            text: f.placeholder
            color: Theme.textFaint
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; elide: Text.ElideRight
        }
    }
    KeyCaps { id: keys; keys: ["ctrl", "j"]; anchors.right: parent.right; anchors.rightMargin: Theme.px(6); visible: !input.activeFocus || !input.text.length }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; cursorShape: Qt.IBeamCursor }
}
