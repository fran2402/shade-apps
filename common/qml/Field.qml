import QtQuick

// UiField: a 1 px framed input; the frame turns to the accent while focused.
Rectangle {
    id: root
    property alias text: input.text
    property alias input: input
    property string placeholder
    property string icon
    signal accepted()
    signal escaped()

    implicitHeight: Theme.control
    implicitWidth: Theme.px(240)
    radius: Theme.rControl
    color: Theme.inner
    border.width: 1
    border.color: input.activeFocus ? Theme.primary : Theme.line

    Icon {
        id: ic
        visible: root.icon.length > 0
        name: root.icon
        size: Theme.px(14)
        color: input.activeFocus ? Theme.primary : Theme.textFaint
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
    }
    TextInput {
        id: input
        anchors.left: ic.visible ? ic.right : parent.left
        anchors.leftMargin: ic.visible ? Theme.s2 : Theme.px(10)
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.textPrimary
        selectionColor: Theme.soft(Theme.primary, 0.35)
        selectedTextColor: Theme.textPrimary
        font.family: Theme.font
        font.styleName: ""
        font.weight: Theme.wBody
        font.pixelSize: Theme.fsBody
        clip: true
        onAccepted: root.accepted()
        Keys.onEscapePressed: root.escaped()
        Txt {
            visible: !input.text.length && !input.preeditText.length
            text: root.placeholder
            color: Theme.textFaint
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wBody
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        acceptedButtons: Qt.NoButton
    }
}
