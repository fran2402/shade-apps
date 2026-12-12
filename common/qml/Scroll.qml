import QtQuick
import QtQuick.Controls.Basic as T

// A thin scrollbar that shows while scrolling or hovered.
T.ScrollBar {
    id: bar
    padding: Theme.px(2)
    minimumSize: 0.06
    contentItem: Rectangle {
        implicitWidth: Theme.px(4)
        implicitHeight: Theme.px(4)
        radius: Theme.px(2)
        color: bar.pressed ? Theme.textFaint : Theme.tick
        opacity: bar.active || bar.hovered ? 0.9 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }
}
