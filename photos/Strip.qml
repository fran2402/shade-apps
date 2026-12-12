import QtQuick
import Shade
import ShadePhotos

// The folder as a strip of small pictures; the one shown is outlined and kept in view.
ListView {
    id: strip
    required property var app
    orientation: ListView.Horizontal
    spacing: Theme.px(6)
    clip: true
    model: app.photos
    currentIndex: app.index
    highlightFollowsCurrentItem: false
    boundsBehavior: Flickable.StopAtBounds
    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
    cacheBuffer: Theme.px(800)

    delegate: Rectangle {
        required property string modelData
        required property int index
        readonly property bool on: index === strip.app.index
        width: Theme.px(84)
        height: strip.height
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.3)
        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(3)
            source: "file://" + modelData
            sourceSize.height: Theme.px(128)
            autoTransform: true
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: parent.on ? 1 : sm.containsMouse ? 0.9 : 0.62
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.width: parent.on ? Theme.px(2) : 0
            border.color: Theme.primary
        }
        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: strip.app.go(index) }
    }
    // the wheel scrolls sideways
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: (w) => strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX - (w.angleDelta.y || w.angleDelta.x)))
    }
}
