import QtQuick
import Shade

// A model at work: what it reads ("reading 12 messages"), esc stops it, a thin line runs under
// it (or fills to `progress` when known, 0..1; -1 unknown).
Item {
    id: t
    property string text: "thinking"
    property real progress: -1
    property bool stoppable: true
    signal stop()
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.px(30)

    Row {
        id: row
        y: Theme.px(4)
        spacing: Theme.s2
        AiMark { size: Theme.px(13); anchors.verticalCenter: parent.verticalCenter }
        Txt { text: t.text; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
    }
    Row {
        id: stopRow
        visible: t.stoppable
        anchors.right: parent.right
        y: Theme.px(1)
        spacing: Theme.px(6)
        KeyCaps { keys: ["esc"] }
        Txt { text: "Stop"; font.weight: Theme.wStrong; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea { anchors.fill: stopRow; enabled: t.stoppable; cursorShape: Qt.PointingHandCursor; onClicked: t.stop() }
    // the line: a known share fills; unknown, a short dash runs along it
    Rectangle {
        id: track
        anchors.bottom: parent.bottom
        width: parent.width; height: Math.max(1, Theme.px(2)); radius: height / 2
        color: Theme.aiFill
        clip: true
        Rectangle {
            visible: t.progress >= 0
            height: parent.height; radius: height / 2
            width: parent.width * Math.max(0, Math.min(1, t.progress))
            color: Theme.ai
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            id: dash
            visible: t.progress < 0
            height: parent.height; radius: height / 2
            width: parent.width * 0.28
            color: Theme.ai
            NumberAnimation on x {
                running: dash.visible && t.visible
                loops: Animation.Infinite
                from: -dash.width; to: track.width
                duration: 1400
                easing.type: Easing.InOutQuad
            }
        }
    }
    Keys.onEscapePressed: t.stop()
}
