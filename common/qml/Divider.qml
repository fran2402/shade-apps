import QtQuick

Rectangle {
    property bool vertical: false
    implicitHeight: vertical ? Theme.px(18) : 1
    implicitWidth: vertical ? 1 : Theme.px(18)
    color: Theme.divider
}
