import QtQuick

// UiButton: a row-colored chip with an optional icon. kind: "plain" | "outline" | "primary" | "danger".
// checked draws the 2 px accent outline of a selected / on control; hover only lightens.
Rectangle {
    id: root
    property string text
    property string icon
    property string kind: "plain"
    property bool checked: false
    property bool compact: false
    property string tip
    property real iconSize: compact ? Theme.px(14) : Theme.px(15)
    readonly property bool hovered: area.containsMouse
    property color fg: kind === "primary" ? Theme.primaryInk : kind === "danger" ? Theme.red : Theme.textPrimary
    signal clicked()

    implicitHeight: compact ? Theme.controlSm : Theme.control
    implicitWidth: row.implicitWidth + (text.length ? Theme.px(24) : 0) + (text.length ? 0 : implicitHeight)
    radius: Theme.rControl
    opacity: enabled ? 1 : 0.45
    color: kind === "primary" ? (area.containsMouse ? Qt.lighter(Theme.primary, 1.08) : Theme.primary)
         : area.pressed ? Theme.hoverBg
         : checked ? Theme.selBg
         : area.containsMouse ? Theme.hoverBg : Theme.inner
    border.width: checked ? Theme.selOutline : kind === "outline" ? 1 : 0
    border.color: checked ? Theme.primary : Theme.line
    Behavior on color { ColorAnimation { duration: Theme.motionMs } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.px(6)
        Icon {
            visible: root.icon.length > 0
            name: root.icon
            size: root.iconSize
            color: root.fg
            anchors.verticalCenter: parent.verticalCenter
        }
        Txt {
            visible: root.text.length > 0
            text: root.text
            color: root.fg
            font.pixelSize: Theme.fsBody
            font.weight: Theme.wStrong
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    Tip { target: area; text: root.tip }
}
