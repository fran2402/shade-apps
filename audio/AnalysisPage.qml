import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// How loud a part is and which frequencies it is made of; and how loud what is playing is.
PanelPage {
    id: page
    required property var app
    readonly property var a: app.analysis
    property bool mix: false
    readonly property var t: app.track
    readonly property string of: a ? (a.track ? (app.trackOf(a.track) || { name: "" }).name : "Mix") : ""
    function scan() { const o = { track: mix || !t ? 0 : t.id }; if (app.ranged) { o.start = app.sel.start; o.end = app.sel.end } else { o.start = 0; o.end = app.song.end } app.ask("analyze", o) }
    function lufs(v) { return v === null || v === undefined ? "−∞" : app.dB(v).replace("+", "") + " LUFS" }
    function level(v) { return v === null || v === undefined ? "−∞" : app.dB(v) + " dB" }
    Part {
        icon: "=audioloudness"; text: "loudness"
        tools: SmallButton { icon: "arrow-counter-clockwise"; tip: "reset loudness"; onClicked: page.app.engine.ask("loudness.reset") }
        readonly property var l: page.app.meters.loudness || ({})
        id: live
        Row {
            width: parent.width
            Repeater {
                model: [["Momentary", "momentary"], ["Short-term", "short"], ["Integrated", "integrated"]]
                delegate: Column { required property var modelData; width: parent.width / 3; Txt { text: { const v = live.l[parent.modelData[1]]; return v === null || v === undefined ? "−∞" : page.app.dB(v).replace("+", "") } font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy; font.features: ({ "tnum": 1 }) } Txt { text: parent.modelData[0]; color: Theme.textFaint; font.pixelSize: Theme.fsCaption } }
            }
        }
        FactLine { name: "true peak"; value: live.l.peak === null || live.l.peak === undefined ? "−∞" : page.app.dB(live.l.peak) + " dBTP"; ink: (live.l.peak || -99) > -1 ? Theme.orange : Theme.textPrimary }
    }
    Part {
        icon: "=audioanalysis"; text: "frequency analysis"; context: page.of
        Row {
            width: parent.width; spacing: Theme.s2
            Seg { id: which; model: [{ text: "track" }, { text: "mix" }]; currentIndex: page.mix ? 1 : 0; onActivated: (i) => page.mix = i === 1 }
            Button { compact: true; kind: "primary"; enabled: !page.app.analyzing && page.app.song.end > 0; icon: "=audioanalysis"; text: page.app.analyzing ? "scanning…" : page.app.ranged ? "scan selection" : "scan all"; onClicked: page.scan() }
        }
        Rectangle {
            id: box
            visible: page.a !== null
            width: parent.width; height: Theme.px(170)
            radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.28); border.width: 1; border.color: Theme.hair
            clip: true
            readonly property real lo: page.a ? page.a.low : 20
            readonly property real hi: page.a ? page.a.top : 20000
            readonly property var l: page.a ? Array.from(page.a.mean) : []
            // the scale ends just over the loudest
            readonly property real high: page.a ? Math.ceil(Math.max(-60, ...Array.from(page.a.most).filter(v => v !== null)) / 12) * 12 : 0
            function xOf(f) { return width * Math.log(f / lo) / Math.log(hi / lo) }
            function yOf(d) { return height * Math.max(0, Math.min(1, (high - d) / 96)) }
            function path(v) { const n = v.length; let p = ""; for (let i = 0; i < n; i++) p += (i ? "L" : "M") + (width * i / (n - 1)).toFixed(1) + " " + yOf(v[i] === null ? -200 : v[i]).toFixed(1); return p || "M0 0" }
            Repeater { model: [50, 100, 500, 1000, 5000, 10000]; delegate: Item { required property real modelData; visible: modelData < box.hi; x: Math.round(box.xOf(modelData)); height: box.height; Rectangle { width: 1; height: parent.height; color: Theme.hair } Txt { visible: String(parent.modelData)[0] === "1"; x: Theme.px(3); y: parent.height - height; text: parent.modelData >= 1000 ? parent.modelData / 1000 + "k" : parent.modelData; color: Theme.textFaint; font.pixelSize: Theme.fsMicro } } }
            Repeater { model: 3; delegate: Item { required property int index; readonly property real d: box.high - 24 * (index + 1); y: Math.round(box.yOf(d)); width: box.width; Rectangle { width: parent.width; height: 1; color: Theme.hair } Txt { x: Theme.px(3); text: page.app.dB(parent.d, 0); color: Theme.textFaint; font.pixelSize: Theme.fsMicro } } }
            Shape {
                anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: Theme.soft(Theme.primary, 0.45); strokeWidth: 1; fillColor: "transparent"; PathSvg { path: box.path(page.a ? Array.from(page.a.most) : []) } }
                ShapePath { strokeColor: Theme.primary; strokeWidth: Math.max(1, Theme.px(1.6)); fillColor: "transparent"; PathSvg { path: box.path(box.l) } }
                ShapePath { strokeColor: "transparent"; fillColor: Theme.soft(Theme.primary, 0.16); PathSvg { path: box.path(box.l) + "L" + box.width + " " + box.height + "L0 " + box.height + "Z" } }
            }
            MouseArea { id: ha; anchors.fill: parent; hoverEnabled: true; readonly property int i: Math.max(0, Math.min(box.l.length - 1, Math.round(mouseX / width * (box.l.length - 1)))); readonly property real f: box.lo * Math.pow(box.hi / box.lo, Math.max(0, Math.min(1, mouseX / width))) }
            Rectangle { visible: ha.containsMouse; x: ha.mouseX; width: 1; height: parent.height; color: Theme.textMuted }
            Txt { visible: ha.containsMouse && box.l.length > 0; anchors.right: parent.right; anchors.rightMargin: Theme.px(6); y: Theme.px(4); text: visible ? (ha.f >= 1000 ? (ha.f / 1000).toFixed(2) + " kHz" : Math.round(ha.f) + " Hz") + "   " + page.level(box.l[ha.i]) : ""; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
        }
    }
    Part {
        visible: page.a !== null
        icon: "=audiowave"; text: "amplitude statistics"
        Item {
            id: head
            readonly property bool two: page.a !== null && page.a.peak.length === 2
            visible: two; width: parent.width; height: Theme.px(20)
            Txt { anchors.right: parent.right; width: Theme.px(74); horizontalAlignment: Text.AlignRight; text: "Right"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Txt { anchors.right: parent.right; anchors.rightMargin: Theme.px(80); width: Theme.px(74); horizontalAlignment: Text.AlignRight; text: "Left"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        }
        Repeater {
            model: page.a ? [["Peak amplitude", Array.from(page.a.peak).map(page.level)], ["Total RMS", Array.from(page.a.rms).map(page.level)], ["DC offset", Array.from(page.a.dc).map(v => (v === null ? 0 : v).toFixed(3).replace("-", "−") + " %")]] : []
            delegate: Item {
                required property var modelData
                width: parent.width; height: Theme.px(24)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(74); horizontalAlignment: Text.AlignRight; text: parent.modelData[1][parent.modelData[1].length - 1]; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                Txt { visible: head.two; anchors.right: parent.right; anchors.rightMargin: Theme.px(80); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(74); horizontalAlignment: Text.AlignRight; text: parent.modelData[1][0]; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            }
        }
        FactLine { name: "true peak"; value: page.a ? page.level(page.a.truePeak).replace("dB", "dBTP") : "" }
        FactLine { name: "integrated loudness"; value: page.a ? page.lufs(page.a.integrated) : "" }
        FactLine { name: "maximum momentary"; value: page.a ? page.lufs(page.a.momentary) : "" }
        FactLine { name: "loudest frequency"; value: page.a && page.a.loudest !== null ? page.a.loudest + " Hz" : "—" }
        FactLine { name: "clipped samples"; value: page.a ? String(page.a.clipped) : ""; ink: page.a && page.a.clipped > 0 ? Theme.red : Theme.textPrimary }
        FactLine { name: "range"; value: page.a ? page.app.fmt(page.a.start) + " – " + page.app.fmt(page.a.end) : "" }
    }
}
