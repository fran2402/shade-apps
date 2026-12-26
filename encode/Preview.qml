import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The source at one moment, with what is cropped away darkened, and the part of it that is encoded.
Rectangle {
    id: v
    required property var app
    readonly property var src: app.job ? app.job.src : ({ seconds: 0, w: 16, h: 9, path: "", crop: [0, 0, 0, 0] })
    readonly property var out: app.out
    readonly property var range: out ? out.range : ({})
    readonly property real all: Math.max(0.1, src.seconds || 0.1)
    readonly property real from: range.from || 0
    readonly property real to: range.to > 0 ? range.to : all
    readonly property real frame: src.fps > 0 ? 1 / src.fps : 0.04
    // top, bottom, left, right in the source's pixels
    readonly property var cut: { if (!out || !out.p || R.isFf(out.p)) return [0, 0, 0, 0]; const p = out.p; return p.PictureCropMode === 3 ? [p.PictureTopCrop, p.PictureBottomCrop, p.PictureLeftCrop, p.PictureRightCrop] : p.PictureCropMode === 2 ? [0, 0, 0, 0] : Array.from(src.crop) }
    onSrcChanged: if (src.path !== was) { was = src.path; app.at = (src.seconds || 0) * 0.15 }
    property string was
    function go(t) { app.at = Math.max(0, Math.min(all - frame, t)) }
    function limit(k, t) { app.edit((o) => { const r = Object.assign({}, o.range); delete r.chapters; if (k === "from") { r.from = t < frame ? 0 : +t.toFixed(3); if (r.to > 0 && r.to <= r.from) r.to = 0 } else { r.to = t > v.all - v.frame ? 0 : +t.toFixed(3); if (r.from >= t) r.from = 0 } o.range = r }) }
    radius: Theme.rounding; color: Qt.rgba(0, 0, 0, 0.2); border.width: 1; border.color: Theme.hair
    Still { id: still; app: v.app; src: v.src; at: v.app.at; size: 1280 }
    Item {
        id: stage
        anchors.fill: parent; anchors.margins: Theme.s2; anchors.bottomMargin: low.height + Theme.s2
        Item {
            id: pic
            readonly property real ratio: v.src.w && v.src.h ? v.src.w * (v.src.par || 1) / v.src.h : 16 / 9
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height * ratio); height: width / ratio
            Rectangle { anchors.fill: parent; color: "black" }
            Image { anchors.fill: parent; source: still.file; asynchronous: true; retainWhileLoading: true; fillMode: Image.Stretch }
            readonly property real kx: width / Math.max(1, v.src.w)
            readonly property real ky: height / Math.max(1, v.src.h)
            readonly property bool cuts: v.cut.some(c => c > 0)
            component Dark: Rectangle { color: Qt.rgba(0, 0, 0, 0.7); visible: pic.cuts }
            Dark { width: parent.width; height: v.cut[0] * pic.ky }
            Dark { width: parent.width; height: v.cut[1] * pic.ky; anchors.bottom: parent.bottom }
            Dark { y: v.cut[0] * pic.ky; width: v.cut[2] * pic.kx; height: parent.height - (v.cut[0] + v.cut[1]) * pic.ky }
            Dark { y: v.cut[0] * pic.ky; width: v.cut[3] * pic.kx; height: parent.height - (v.cut[0] + v.cut[1]) * pic.ky; anchors.right: parent.right }
            Rectangle { visible: pic.cuts; x: v.cut[2] * pic.kx; y: v.cut[0] * pic.ky; width: parent.width - (v.cut[2] + v.cut[3]) * pic.kx; height: parent.height - (v.cut[0] + v.cut[1]) * pic.ky; color: "transparent"; border.width: 1; border.color: Theme.primary }
            Txt { visible: !still.file.length && !still.working; anchors.centerIn: parent; text: "No preview for discs"; color: Theme.textMuted }
        }
    }
    Item {
        id: low
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: Theme.s2
        height: Theme.px(56)
        Item {
            id: line
            width: parent.width; height: Theme.px(22)
            function xOf(t) { return t / v.all * width }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(8); radius: Theme.px(3); color: Theme.inner }
            Rectangle { x: line.xOf(v.from); width: line.xOf(v.to) - x; anchors.verticalCenter: parent.verticalCenter; height: Theme.px(8); radius: Theme.px(3); color: Theme.soft(Theme.primary, 0.5) }
            Repeater { model: (v.src.chapters || []).length > 1 ? v.src.chapters.length - 1 : 0; delegate: Rectangle { required property int index; x: line.xOf(v.src.chapters.slice(0, index + 1).reduce((s, c) => s + c.seconds, 0)); width: Theme.px(2); height: Theme.px(12); anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted } }
            Rectangle { x: line.xOf(v.app.at) - width / 2; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(3); height: Theme.px(20); radius: Theme.px(1); color: Theme.primary }
            MouseArea { anchors.fill: parent; preventStealing: true; cursorShape: Qt.PointingHandCursor; onPressed: (m) => v.go(m.x / width * v.all); onPositionChanged: (m) => v.go(m.x / width * v.all) }
        }
        ValueBox { id: at; anchors.bottom: parent.bottom; height: Theme.px(26); size: Theme.fsBody; name: "position"; color: "transparent"; text: R.clock(v.app.at); onTyped: (n, t) => { const s = R.readClock(t); if (!isNaN(s)) v.go(s) } }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
            spacing: Theme.px(2)
            component B: IconButton { compact: true; width: Theme.px(30); height: Theme.px(28) }
            B { icon: "arrow-line-left"; checked: v.from > 0; enabled: !v.app.locked; tip: "set start"; onClicked: v.limit("from", v.app.at) }
            B { icon: "caret-left"; tip: "previous frame"; onClicked: v.go(v.app.at - v.frame) }
            B { icon: "caret-right"; tip: "next frame"; onClicked: v.go(v.app.at + v.frame) }
            B { icon: "arrow-line-right"; checked: v.range.to > 0; enabled: !v.app.locked; tip: "set end"; onClicked: v.limit("to", v.app.at) }
            B { visible: v.from > 0 || v.range.to > 0 || !!v.range.chapters; icon: "arrow-counter-clockwise"; enabled: !v.app.locked; tip: "encode the whole video"; onClicked: v.app.edit((o) => { o.range = {} }) }
        }
        Row {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            spacing: Theme.s2
            Txt { anchors.verticalCenter: parent.verticalCenter; text: v.out ? R.clock(R.lengthOf(v.src, v.out)) + " to encode" : ""; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Button { compact: true; icon: v.app.sampling ? "stop" : "eye"; text: v.app.sampling ? Math.round(v.app.sampleAt * 100) + "%" : "sample"; tip: "encode 10 seconds from here, play them and estimate the size"; onClicked: v.app.sampling ? v.app.stopSample() : v.app.sample() }
        }
    }
}
