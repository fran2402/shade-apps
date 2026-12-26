import QtQuick

// UiSeg: a segmented switch in a well. model: [{ text, icon }]; currentIndex; activated(index).
// fill: the segments share the width it is given, evenly.
Rectangle {
    id: root
    property var model: []
    property int currentIndex: 0
    property bool iconsOnly: false
    property bool fill: false
    property bool raw: false            // units: the labels as given
    signal activated(int index)

    implicitHeight: Theme.control
    implicitWidth: fill ? 0 : row.implicitWidth + Theme.px(4)
    radius: Theme.rControl
    color: Theme.inner

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.px(2)
        Repeater {
            model: root.model
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property bool on: index === root.currentIndex
                height: root.height - Theme.px(4)
                width: root.fill ? (root.width - Theme.px(4) - row.spacing * (root.model.length - 1)) / Math.max(1, root.model.length)
                                 : inner.implicitWidth + (root.iconsOnly ? Theme.px(14) : Theme.px(24))
                radius: Theme.px(3)
                color: on ? Theme.selBg : seg.containsMouse ? Theme.inner : "transparent"
                Row {
                    id: inner
                    anchors.centerIn: parent
                    spacing: Theme.px(6)
                    Icon {
                        visible: !!modelData.icon
                        name: modelData.icon || ""
                        size: Theme.px(14)
                        color: on ? Theme.textPrimary : Theme.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        visible: !root.iconsOnly && !!modelData.text
                        text: root.raw ? modelData.text || "" : Theme.cap(modelData.text)
                        color: on ? Theme.textPrimary : Theme.textMuted
                        font.pixelSize: Theme.fsBody
                        font.weight: Theme.wStrong
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: seg
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.currentIndex = index; root.activated(index) }
                }
                Tip { target: seg; text: root.iconsOnly ? Theme.cap(modelData.text) : "" }
            }
        }
    }
}
