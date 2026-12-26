import QtQuick
import Shade

// − value +, in one well: the timing of the subtitles and the sound, the exact speed. The value
// turns the accent while it's off its resting point (`changed`); then a reset arrow shows before
// the well, and a double click on the value does the same.
Row {
    id: st
    property string text
    property bool changed: false
    property string lessTip
    property string moreTip
    property real valueWidth: Theme.px(64)
    signal less()
    signal more()
    signal reset()
    spacing: Theme.s1

    IconButton {
        compact: true
        anchors.verticalCenter: parent.verticalCenter
        opacity: st.changed ? 1 : 0
        enabled: st.changed
        color: hovered ? Theme.hoverBg : "transparent"
        icon: "arrow-u-up-left"; tip: "reset"
        onClicked: st.reset()
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
    Rectangle {
        width: inner.implicitWidth + Theme.px(4)
        height: Theme.controlSm + Theme.px(4)
        radius: Theme.rControl
        color: Theme.inner
        Row {
            id: inner
            anchors.centerIn: parent
            IconButton { compact: true; icon: "minus"; tip: st.lessTip; color: hovered ? Theme.hoverBg : "transparent"; onClicked: st.less() }
            Txt {
                width: st.valueWidth
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: st.text
                color: st.changed ? Theme.primary : Theme.textPrimary
                font.weight: Theme.wStrong
                MouseArea { anchors.fill: parent; onDoubleClicked: st.reset() }
            }
            IconButton { compact: true; icon: "plus"; tip: st.moreTip; color: hovered ? Theme.hoverBg : "transparent"; onClicked: st.more() }
        }
    }
}
