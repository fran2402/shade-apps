import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Filters change the layer itself (or its selected part). One is used as soon as it is clicked; its
// controls stand on top until something else is done, and every change of them is still that one step.
PanelPage {
    id: page
    required property var app
    readonly property var all: app.offers.filters || []
    readonly property var now: app.filter
    readonly property var kinds: [["light", "Adjustments (Destructive)", "sun"], ["blur", "blur", "drop-half"], ["sharpen", "Sharpen & Noise", "triangle"], ["texture", "Texture", "dots-nine"], ["art", "Artistic", "paint-brush"], ["strokes", "Brush Strokes", "=brushstrokes"], ["sketch", "Sketch", "pencil-simple"], ["bend", "bend", "spiral"], ["make", "Render", "cloud"]]
    readonly property bool able: app.canFilter || apart && app.doc.open === true
    property bool apart: Store.flag("studio/livefilters", false)
    Trial { app: page.app }
    SwitchLine { name: "Apply as filter layer"; on: page.apart; onToggled: (v) => { page.apart = v; Store.setValue("studio/livefilters", v) } }
    function use(f) { if (apart && f.live) { page.app.page = "edit"; page.app.run(f.live, page.app.rests(f.set)) } else page.app.useFilter(f) }
    Txt {
        visible: !page.able
        width: parent.width; wrapMode: Text.Wrap
        text: page.app.layer ? "The selected layer has no pixels to filter. Select another layer." : "Select a layer first"
        color: Theme.textMuted; font.pixelSize: Theme.fsSmall
    }
    Repeater {
        model: page.kinds.length
        delegate: Part {
            id: part
            required property int index
            readonly property string kind: page.kinds[index][0]
            icon: page.kinds[index][2]
            text: page.kinds[index][1]
            fold: index !== 1
            visible: !page.apart || page.all.some(f => f.group === kind && !!f.live)
            key: "studio-" + kind
            Loader {
                width: parent.width
                active: part.open
                enabled: page.able
                opacity: enabled ? 1 : 0.4
                sourceComponent: Choices {
                    columns: 3
                    faceH: Theme.px(58)
                    face: Component { Glimpse { app: page.app } }
                    model: page.all.filter(f => f.group === part.kind && (!page.apart || !!f.live)).map(f => ({ text: f.text, id: f.id, show: f.show, offer: f, on: page.now !== null && page.now.id === f.id }))
                    onPicked: (i, m) => page.use(m.offer)
                }
            }
        }
    }
}
