import QtQuick
import Shade

// One part of a screen preview that can be switched off in place. On: drawn as it shows; off:
// a dashed outline where it would be, with its name, so it can be switched back on. With
// `editable`, hovering frames it and puts an eye on its corner; a click flips it.
// Its size is its content's (one child, at 0,0).
Item {
    id: p
    property string label
    property bool on: true
    property bool editable: true
    signal flip(bool on)
    default property alias content: body.data
    implicitWidth: body.childrenRect.width
    implicitHeight: body.childrenRect.height
    width: implicitWidth
    height: implicitHeight

    Item {
        id: body
        width: childrenRect.width; height: childrenRect.height
        opacity: p.on ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
    // off: where it would be
    Canvas {
        id: ghost
        anchors.fill: parent
        anchors.margins: -Theme.px(3)
        visible: !p.on
        onPaint: {
            const g = getContext("2d"); g.reset();
            g.setLineDash([3, 3]); g.lineWidth = 1;
            g.strokeStyle = Qt.rgba(1, 1, 1, hov.hovered ? 0.7 : 0.38);
            g.beginPath(); g.roundedRect(0.5, 0.5, width - 1, height - 1, 4, 4); g.stroke();
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: requestPaint()
        Connections { target: hov; function onHoveredChanged() { ghost.requestPaint() } }
        Row {
            anchors.centerIn: parent
            spacing: Theme.px(4)
            visible: parent.height > Theme.px(12)
            Icon { name: "eye-slash"; size: Theme.px(10); color: Qt.rgba(1, 1, 1, 0.55); anchors.verticalCenter: parent.verticalCenter }
            // the name when it fits, the eye alone when not
            Txt { id: gl; visible: ghost.width > implicitWidth + Theme.px(24); text: p.label; font.pixelSize: Theme.fs(9); color: Qt.rgba(1, 1, 1, 0.6) }
        }
    }
    // hovered: framed, with the eye that says what a click does
    Rectangle {
        anchors.fill: parent
        anchors.margins: -Theme.px(3)
        visible: p.editable && hov.hovered && p.on
        radius: Theme.px(4)
        color: Qt.rgba(1, 1, 1, 0.06)
        border.width: Math.max(1, Theme.px(1.5)); border.color: Theme.primary
    }
    Rectangle {
        visible: p.editable && hov.hovered
        width: Theme.px(18); height: width; radius: width / 2
        x: parent.width - width / 2; y: -height / 2 - Theme.px(1)
        z: 2
        color: Theme.primary
        Icon { anchors.centerIn: parent; name: p.on ? "eye-slash" : "eye"; size: Theme.px(11); color: Theme.primaryInk }
    }
    HoverHandler { id: hov; enabled: p.editable; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: p.editable; onTapped: p.flip(!p.on) }
    Tip { target: tipArea; text: p.editable ? p.label + (p.on ? " · click to hide" : " · click to show") : "" }
    Item { id: tipArea; anchors.fill: parent; readonly property bool containsMouse: hov.hovered }
}
