import QtQuick
import Shade
import ShadeDevelop

// The folder as a strip of small pictures, developed ones as they turned out; the one shown is
// outlined and kept in view. Stars, a flag and a dot for edits under each.
ListView {
    id: strip
    required property var app
    orientation: ListView.Horizontal
    spacing: Theme.px(6)
    clip: true
    model: app.shown
    currentIndex: app.shown.indexOf(app.current)
    highlightFollowsCurrentItem: false
    boundsBehavior: Flickable.StopAtBounds
    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
    cacheBuffer: Theme.px(800)

    delegate: Rectangle {
        id: cell
        required property string modelData
        required property int index
        readonly property bool on: modelData === strip.app.current
        readonly property var m: strip.app.marksOf(modelData)
        readonly property bool edited: on && !strip.app.develop.loading ? strip.app.develop.edited : m.edited === true
        width: Theme.px(92)
        height: strip.height
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.3)
        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(3)
            source: "image://developthumb/" + encodeURIComponent(cell.modelData) + "?" + (strip.app.thumbRev[cell.modelData] || 0)
            sourceSize.height: Theme.px(128)
            autoTransform: true
            asynchronous: true
            retainWhileLoading: true
            fillMode: Image.PreserveAspectCrop
            opacity: cell.m.flag === -1 ? 0.25 : cell.on ? 1 : sm.containsMouse ? 0.95 : 0.7
        }
        Rectangle {
            visible: marks.visible
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: Theme.px(3)
            height: Theme.px(18)
            gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.8) } }
        }
        Row {
            id: marks
            visible: cell.edited || cell.m.rating > 0 || cell.m.flag !== 0
            anchors.left: parent.left; anchors.bottom: parent.bottom
            anchors.margins: Theme.px(6)
            spacing: Theme.px(2)
            Icon { visible: cell.m.flag !== 0; name: cell.m.flag > 0 ? "flag" : "x-circle"; weight: "fill"; size: Theme.px(11); color: cell.m.flag > 0 ? Theme.green : Theme.red }
            Repeater { model: cell.m.rating; delegate: Icon { name: "star"; weight: "fill"; size: Theme.px(10); color: Theme.yellow } }
        }
        Icon { visible: cell.edited; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(6); name: "sliders-horizontal"; size: Theme.px(11); color: Theme.textPrimary }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.width: parent.on ? Theme.px(2) : 0
            border.color: Theme.primary
        }
        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: strip.app.show(cell.modelData) }
        Tip { target: sm; text: strip.app.fileName(cell.modelData) }
    }
    // the wheel scrolls sideways
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: (w) => strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX - (w.angleDelta.y || w.angleDelta.x)))
    }
}
