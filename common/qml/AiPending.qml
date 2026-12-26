import QtQuick
import Shade

// What a model is about to suggest, while it works: the chips to come, still empty, breathing in
// turn where they will land (`chips`: their widths), and a stop. `esc`: show that Esc stops it too
// (the caller handles the key). `note`: a quiet word after the stop ("looking at it · model").
Flow {
    id: p
    property var chips: [Theme.px(118), Theme.px(150), Theme.px(96)]
    property string icon: "sparkle"
    property bool esc: false
    property string note: ""
    signal stop()
    spacing: Theme.px(6)

    Repeater {
        model: p.chips
        Rectangle {
            id: ghost
            required property var modelData
            required property int index
            width: modelData; height: Theme.px(26)
            radius: Theme.rControl
            color: Theme.aiFill
            border.width: 1; border.color: Theme.aiCardEdge
            Icon { id: gm; x: Theme.px(8); name: p.icon; size: Theme.px(13); color: Theme.ai; opacity: 0.7; anchors.verticalCenter: parent.verticalCenter }
            Rectangle {
                anchors.left: gm.right; anchors.leftMargin: Theme.px(6)
                anchors.right: parent.right; anchors.rightMargin: Theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.px(6); radius: height / 2
                color: Theme.aiChip
            }
            SequentialAnimation on opacity {
                running: p.visible
                loops: Animation.Infinite
                PauseAnimation { duration: ghost.index * 180 }
                NumberAnimation { from: 1; to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.35; to: 1; duration: 700; easing.type: Easing.InOutSine }
                PauseAnimation { duration: (p.chips.length - 1 - ghost.index) * 180 }
            }
        }
    }
    Rectangle {
        width: stopR.implicitWidth + Theme.px(16); height: Theme.px(26)
        radius: Theme.rControl
        color: stopM.containsMouse ? Theme.hoverBg : "transparent"
        border.width: 1; border.color: Theme.hair
        Row { id: stopR; anchors.centerIn: parent; spacing: Theme.px(6)
            Icon { name: "x"; size: Theme.px(11); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Txt { text: "Stop"; font.weight: Theme.wStrong; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            KeyCaps { visible: p.esc; keys: ["esc"]; anchors.verticalCenter: parent.verticalCenter } }
        MouseArea { id: stopM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: p.stop() }
    }
    Txt { visible: p.note.length > 0; height: Theme.px(26); verticalAlignment: Text.AlignVCenter
          text: p.note; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
}
