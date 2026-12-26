import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The picture itself, small, as one of the choices would leave it. (Reads parent.m, the choice.)
Item {
    id: g
    required property var app
    readonly property var m: parent && parent.m ? parent.m : ({})
    readonly property real r: app.doc.open ? app.doc.w / app.doc.h : 1
    anchors.fill: parent
    clip: true
    Shot {
        anchors.centerIn: parent
        width: Math.max(g.width, g.height * g.r); height: width / g.r
        office: g.app.engine
        key: g.m.id ? "glimpse:" + g.m.id + ":" + (g.m.value || "") : ""
        arg: ({ id: g.m.id || "", params: g.m.show || {}, size: Math.min(192, Math.round(Math.max(width, height) * Screen.devicePixelRatio)) })
    }
}
