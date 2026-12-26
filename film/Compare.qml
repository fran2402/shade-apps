import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The picture beside another moment of the film: next to each other, or one half of each with a
// line between them to pull.
Item {
    id: c
    required property var app
    property string how: Store.value("film/compare", "beside")          // beside, across, down
    onHowChanged: Store.setValue("film/compare", how)
    property real at: Math.max(0, app.now - 2 * app.second)             // the other moment
    property real cut: 0.5
    signal done()
    readonly property real ratio: app.seq.w / app.seq.h
    readonly property real most: Math.max(0, app.seq.end - app.fd)
    readonly property var cuts: { const l = new Set([0]); for (const r of app.seq.video) for (const k of r.clips) { l.add(k.s); l.add(k.s + k.d) } return Array.from(l).filter(x => x <= most).sort((a, b) => a - b) }
    function to(way) { const l = way < 0 ? cuts.filter(x => x < at - app.fd / 2) : cuts.filter(x => x > at + app.fd / 2); if (l.length) at = way < 0 ? l[l.length - 1] : l[0] }
    Rectangle { anchors.fill: parent; radius: Theme.rounding; color: Theme.base }
    Item {
        id: stage
        x: Theme.s3; y: Theme.s3
        width: parent.width - 2 * x; height: parent.height - y - foot.height - Theme.s3
        readonly property bool pair: c.how === "beside"
        readonly property real w: Math.floor(Math.min(pair ? (width - Theme.s2) / 2 : width, height * c.ratio))
        readonly property real h: Math.floor(w / c.ratio)
        component Half: Item {
            id: hf
            property string key
            property real when: 0
            property string name
            width: stage.w; height: stage.h
            Rectangle { anchors.fill: parent; color: "black" }
            Shot { anchors.fill: parent; office: c.app.engine; key: hf.key; arg: ({ draw: "frame", t: Math.round(hf.when), h: Math.round(Math.min(1080, stage.h * Screen.devicePixelRatio)) }) }
        }
        component Name: Rectangle { property string text; width: nt.width + Theme.s3; height: Theme.px(20); radius: Theme.px(3); color: Qt.rgba(0, 0, 0, 0.6); Txt { id: nt; anchors.centerIn: parent; text: parent.text; color: "white"; font.pixelSize: Theme.fsCaption } }
        Half { id: other; key: "compare-other"; when: c.at; x: stage.pair ? (stage.width - 2 * stage.w - Theme.s2) / 2 : (stage.width - stage.w) / 2; y: (stage.height - stage.h) / 2 }
        Item {
            id: mine
            readonly property real cx: c.how === "across" ? Math.round(stage.w * c.cut) : 0
            readonly property real cy: c.how === "down" ? Math.round(stage.h * c.cut) : 0
            x: (stage.pair ? other.x + stage.w + Theme.s2 : other.x) + cx; y: other.y + cy
            width: stage.w - cx; height: stage.h - cy
            clip: true
            Half { key: "compare-now"; when: c.app.now; x: -mine.cx; y: -mine.cy }
        }
        Name { text: "At " + c.app.tc(c.at); x: other.x + Theme.s2; y: other.y + Theme.s2 }
        Name { text: "Current frame"; x: other.x + (stage.pair ? 2 * stage.w + Theme.s2 : stage.w) - width - Theme.s2; y: other.y + stage.h - height - Theme.s2 }
        Rectangle {
            visible: !stage.pair
            x: c.how === "across" ? mine.x - width / 2 : other.x; y: c.how === "down" ? mine.y - height / 2 : other.y
            width: c.how === "across" ? Theme.px(2) : stage.w; height: c.how === "down" ? Theme.px(2) : stage.h
            color: Theme.primary
            MouseArea {
                anchors.fill: parent; anchors.margins: -Theme.px(8)
                preventStealing: true; cursorShape: c.how === "across" ? Qt.SplitHCursor : Qt.SplitVCursor
                onPositionChanged: (e) => { const p = mapToItem(other, e.x, e.y); c.cut = Math.max(0.02, Math.min(0.98, c.how === "across" ? p.x / stage.w : p.y / stage.h)) }
            }
        }
    }
    Item {
        id: foot
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
        x: Theme.s3; width: parent.width - 2 * x; height: Theme.px(28)
        Seg { id: hows; implicitHeight: Theme.px(28); iconsOnly: true; model: [{ icon: "columns", text: "side by side" }, { icon: "split-horizontal", text: "vertical split" }, { icon: "split-vertical", text: "horizontal split" }]; currentIndex: ["beside", "across", "down"].indexOf(c.how); onActivated: (i) => c.how = ["beside", "across", "down"][i] }
        SmallButton { id: back; anchors.left: hows.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; icon: "skip-back"; tip: "previous cut"; onClicked: c.to(-1) }
        Slide {
            anchors.left: back.right; anchors.right: on.left; anchors.margins: Theme.px(4); anchors.verticalCenter: parent.verticalCenter
            bare: true; wheel: false; discrete: false; trackH: Theme.px(16); slices: 2
            from: 0; to: Math.max(1, c.most / c.app.fd); step: 1; value: Math.round(c.at / c.app.fd)
            format: (v) => c.app.tc(v * c.app.fd)
            parse: (n, t) => { const v = c.app.readTime(t, c.at); return isNaN(v) ? NaN : v / c.app.fd }
            onMoved: (v) => c.at = c.app.snapFrame(v * c.app.fd)
            onDone: (v) => c.at = c.app.snapFrame(v * c.app.fd)
            Accessible.name: "Reference frame"
        }
        SmallButton { id: on; anchors.right: last.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; icon: "skip-forward"; tip: "next cut"; onClicked: c.to(1) }
        Row {
            id: last
            anchors.right: parent.right; height: parent.height; spacing: Theme.px(4)
            Button { compact: true; height: parent.height; icon: "crosshair"; text: "set reference"; tip: "use the current frame as reference"; onClicked: c.at = c.app.now }
            Button { compact: true; height: parent.height; icon: "=colorbalance"; text: "match color"; tip: "match this clip's color to the reference"; enabled: c.app.byId["lumetri.applyMatch"] !== undefined; onClicked: c.app.run("timeline.selectClipAtPlayhead", {}, () => c.app.run("lumetri.applyMatch", { referenceTime: Math.round(c.at) }, () => c.app.say("color matched", "done"))) }
            Button { compact: true; height: parent.height; text: "done"; onClicked: c.done() }
        }
    }
}
