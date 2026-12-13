import QtQuick
import Shade

// A panel of the forecast: section title (duotone icon, caps) and what it holds below.
Rectangle {
    id: card
    property string icon
    property string title
    property string context
    property alias head: sec.trailing
    default property alias content: body.data
    readonly property real innerWidth: body.width
    radius: Theme.rounding
    color: Theme.inner
    Section {
        id: sec
        x: Theme.px(14)
        y: Theme.px(10)
        width: parent.width - Theme.px(28)
        icon: card.icon
        text: card.title
        context: card.context
    }
    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: sec.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.px(14)
        anchors.rightMargin: Theme.px(14)
        anchors.topMargin: Theme.px(8)
        anchors.bottomMargin: Theme.px(12)
    }
}
