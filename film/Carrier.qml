import QtQuick
import Shade

// Lets what it lies on be clicked, and dragged to another part of the window. `load`: () => what is
// carried ({ kind, name, icon, … }), or null to stay.
MouseArea {
    id: m
    required property var app
    property var load: null
    property point from
    property bool moving: false
    signal tapped(var mouse)
    signal twice()
    signal menu(real x, real y)
    anchors.fill: parent
    hoverEnabled: true
    preventStealing: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: moving ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    function follow(e) { app.carryAt = m.mapToItem(app.contentItem, e.x, e.y) }
    onPressed: (e) => { from = Qt.point(e.x, e.y); moving = false }
    onPositionChanged: (e) => {
        if (!(pressedButtons & Qt.LeftButton)) return;
        if (!moving && load && Math.hypot(e.x - from.x, e.y - from.y) > Theme.px(6)) { const c = load(); if (c) { moving = true; follow(e); app.carry = c } }
        if (moving) follow(e);
    }
    onReleased: (e) => { if (moving) { follow(e); moving = false; app.drop() } else if (e.button === Qt.RightButton) m.menu(e.x, e.y); else if (containsMouse) m.tapped(e) }
    onCanceled: { moving = false; app.carry = null }
    onDoubleClicked: (e) => { if (e.button === Qt.LeftButton) m.twice() }
}
