import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// While a clip is slipped: the first and last picture it will show, and those of its neighbors.
Item {
    id: s
    required property var app
    property var of: ({ clip: 0, delta: 0 })
    property var v: null
    onOfChanged: app.look("timeline.slipPreview", { clip: of.clip, delta: of.delta }, (r) => { if (s) s.v = r })
    Component.onCompleted: ofChanged()
    readonly property real ratio: app.seq ? app.seq.w / app.seq.h : 16 / 9
    Rectangle { anchors.fill: parent; radius: Theme.rounding; color: Theme.base }
    component Shown: Item {
        id: f
        property var c: null
        property string name
        property string key
        property real w: 100
        width: w; height: w / s.ratio + Theme.px(22)
        opacity: c !== null ? 1 : 0
        Rectangle { width: parent.w; height: parent.w / s.ratio; radius: Theme.px(3); color: "black"
            Shot { visible: f.c !== null; anchors.fill: parent; office: s.app.engine; key: visible ? "slip-" + f.key : ""; arg: ({ draw: "thumb", item: f.c ? f.c.item : 0, t: f.c ? f.c.mediaTime : 0, h: Math.round(Math.min(720, f.w / s.ratio * Screen.devicePixelRatio)) }) } }
        Txt { anchors.bottom: parent.bottom; text: f.name; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
        Txt { anchors.bottom: parent.bottom; anchors.right: parent.right; text: f.c ? f.c.sourceTimecode || "" : ""; font.pixelSize: Theme.fsCaption }
    }
    Column {
        anchors.centerIn: parent
        spacing: Theme.s2
        readonly property real big: Math.floor(Math.min((s.width - Theme.s3 * 3) / 2, (s.height - Theme.px(110)) / 1.5 * s.ratio))
        Row { spacing: Theme.s3; Shown { w: parent.parent.big; key: "in"; name: "Clip start"; c: s.v ? s.v["in"] : null } Shown { w: parent.parent.big; key: "out"; name: "Clip end"; c: s.v ? s.v.out : null } }
        Row { width: parent.width; spacing: parent.width - 2 * parent.big * 0.5; Shown { w: parent.parent.big * 0.5; key: "previous"; name: "Previous clip"; c: s.v ? s.v.previous : null } Shown { w: parent.parent.big * 0.5; key: "next"; name: "Next clip"; c: s.v ? s.v.next : null } }
        Txt { anchors.horizontalCenter: parent.horizontalCenter; font.weight: Theme.wStrong; text: { if (!s.v) return ""; const n = s.v.offsetFrames; return (n > 0 ? "+" : n < 0 ? "−" : "") + Math.abs(n) + " frames" + (s.v.atLimit ? ", limit reached" : "") } }
    }
}
