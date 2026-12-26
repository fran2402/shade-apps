import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// A frame of an item, at `t`; what has no picture shows its sound, or what it is.
Rectangle {
    id: th
    required property var app
    property var item: null                 // as in the project's list
    property real t: item ? Math.round(item.d * 0.12) : 0
    property int tall: 90                   // the picture's height, in pixels: few sizes, many uses
    readonly property bool pictured: !!item && item.video && !item.offline
    color: Qt.rgba(0, 0, 0, 0.32)
    clip: true
    Shot {
        anchors.centerIn: parent
        readonly property real r: th.item && th.item.w && th.item.h ? th.item.w / th.item.h : 16 / 9
        width: Math.min(th.width, th.height * r); height: width / r
        visible: th.pictured
        office: th.app.engine
        key: th.pictured ? "thumb/" + th.item.id + "/" + Math.round(th.t) + "/" + th.tall : ""
        arg: ({ draw: "thumb", item: th.item ? th.item.id : 0, t: Math.round(th.t), h: th.tall })
    }
    Wave {
        visible: !!th.item && !th.item.video && th.item.audio && !th.item.offline
        anchors.fill: parent; anchors.topMargin: parent.height * 0.2; anchors.bottomMargin: parent.height * 0.2
        office: visible ? th.app.engine : null
        item: th.item ? th.item.id : 0
        from: 0; span: th.item ? th.item.d / th.app.second : 1
        color: th.app.kindInk("audio")
    }
    Icon { visible: !!th.item && (th.item.offline || !th.item.video && !th.item.audio); anchors.centerIn: parent; name: th.item && th.item.offline ? "link-break" : th.item && th.item.kind === "script" ? "article" : "file"; size: Theme.px(20); color: th.item && th.item.offline ? Theme.red : Theme.textFaint }
}
