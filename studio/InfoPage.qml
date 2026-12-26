import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Where the pointer is, how large what is chosen is, and what the document is made of.
PanelPage {
    id: page
    required property var app
    readonly property var board: app.board_
    readonly property point at: board.toCanvas(board.pointer.x, board.pointer.y)
    readonly property rect chosen: board.chosen
    readonly property bool some: chosen.width > 0 || chosen.height > 0
    function n(v) { return app.said(v) }
    component Fact: Item {
        property string name
        property string value
        width: parent.width; height: Theme.px(22)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: parent.name; font.pixelSize: Theme.fsSmall; color: Theme.textMuted }
        Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.62; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: parent.value; font.pixelSize: Theme.fsSmall }
    }
    Part {
        icon: "=panelinfo"
        text: "Info"
        context: page.app.unitName(page.app.unit)
        Fact { name: "Pointer"; value: page.board.pointed ? "X " + page.n(page.at.x) + "   Y " + page.n(page.at.y) : "–" }
        Fact { name: "Position"; value: page.some ? "X " + page.n(page.chosen.x) + "   Y " + page.n(page.chosen.y) : "–" }
        Fact { name: "Size"; value: page.some ? page.n(page.chosen.width) + " × " + page.n(page.chosen.height) : "–" }
        Fact { visible: page.app.art.count > 0; name: "Fill"; value: page.app.fill.length ? page.app.fill.charAt(0) === "#" ? page.app.fill.toUpperCase() : Theme.cap(page.app.fill) : "None" }
        Fact { visible: page.app.art.count > 0; name: "Stroke"; value: page.app.stroke.length ? page.app.stroke.charAt(0) === "#" ? page.app.stroke.toUpperCase() : Theme.cap(page.app.stroke) : "None" }
    }
    Part {
        id: samples
        visible: (page.app.doc.samplers || []).length > 0
        icon: "=toolsampler"
        text: "Color Samplers"
        tools: SmallButton { icon: "trash"; tip: "Clear Samplers"; onClicked: page.app.clearMarks("sampler") }
        property var list: []
        readonly property string now: visible ? page.app.doc.step + JSON.stringify(page.app.doc.samplers) : ""
        onNowChanged: look()
        Component.onCompleted: look()
        function look() { if (now.length) page.app.engine.ask("run", { id: "view.colorSamplers.list" }, (v, e) => { if (!e.length) list = v.samplers || [] }) }
        Repeater {
            model: samples.list.length
            delegate: Item {
                id: smp
                required property int index
                readonly property var m: samples.list[index] || ({})
                readonly property var c: (m.rgb || [0, 0, 0]).slice(0, 3).map(n => Math.round(n))
                width: parent.width; height: Theme.px(26)
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.px(18); height: width; radius: Theme.px(3); color: Qt.rgba(smp.c[0] / 255, smp.c[1] / 255, smp.c[2] / 255, 1); border.width: 1; border.color: Theme.line }
                Txt { x: Theme.px(26); anchors.verticalCenter: parent.verticalCenter; text: "#" + (smp.index + 1); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "R " + smp.c[0] + "   G " + smp.c[1] + "   B " + smp.c[2]; font.pixelSize: Theme.fsSmall }
            }
        }
    }
    Part {
        visible: (page.app.doc.counts || []).some(g => g.at.length > 0)
        icon: "=toolcount"
        text: "Count"
        tools: SmallButton { icon: "trash"; tip: "Clear Count"; onClicked: page.app.clearMarks("count") }
        Repeater { model: (page.app.doc.counts || []).length; delegate: Fact { required property int index; readonly property var g: page.app.doc.counts[index] || ({ name: "", at: [] }); name: g.name; value: String(g.at.length) } }
    }
    Part {
        icon: "=panelhistogram"
        text: "Histogram"
        Histogram { app: page.app }
    }
    Part {
        icon: "=paneldocument"
        text: "Document"
        Fact { name: "Size"; value: page.n(page.app.doc.w) + " × " + page.n(page.app.doc.h) }
        Fact { name: "Resolution"; value: Math.round(page.app.doc.dpi || 72) + " ppi" }
        Fact { name: "Color Mode"; value: page.app.doc.mode + ", " + page.app.doc.bits + " bit" }
        Fact { name: "Artboards"; value: String((page.app.doc.boards || []).length) }
        Fact { name: "File"; value: page.app.doc.path || "Not saved" }
    }
}
