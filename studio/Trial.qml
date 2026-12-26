import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// What is being tried: a filter, or a command that was found. Every change of its controls takes the
// place of the one before, and all of it is one step.
Part {
    id: t
    required property var app
    readonly property var now: app.filter
    visible: now !== null
    icon: "sliders-horizontal"
    text: now ? now.text : ""
    Txt { visible: t.app.filterSays.length > 0; width: parent.width; wrapMode: Text.Wrap; text: t.app.filterSays; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Offer { visible: set.length > 0; app: t.app; set: t.now ? t.now.set : []; values: t.app.filterValues; onChanged: (k, v, last) => t.app.tuneFilter(k, v, last) }
    Choices { visible: !!t.app.pull && t.app.pull.kind === "lean"; columns: 2; model: [{ text: "Place", on: !!t.app.pull && !t.app.pull.src }, { text: "Warp", on: !!t.app.pull && !!t.app.pull.src }]; onPicked: (i) => { if ((i === 1) !== !!t.app.pull.src) t.app.pullStage() } }
    Row {
        anchors.right: parent.right
        spacing: Theme.s2
        Button { compact: true; text: "Cancel"; onClicked: t.app.dropFilter() }
        Button { compact: true; kind: "primary"; icon: "check"; text: "OK"; onClicked: t.app.settleFilter() }
    }
}
