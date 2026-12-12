import QtQuick
import Shade

// The one hero area of a page (UiWell): a lighter panel holding the page's main state.
Rectangle {
    default property alias content: col.data
    property alias spacing: col.spacing
    width: parent ? parent.width : 0
    implicitHeight: col.implicitHeight + Theme.px(32)
    radius: Theme.rounding
    color: Theme.inner
    Column {
        id: col
        x: Theme.px(18)
        y: Theme.px(16)
        width: parent.width - Theme.px(36)
        spacing: Theme.s3
    }
}
