import QtQuick
import Shade
import ShadeOffice

// Said over the picture while something that lies inside a layer or a shape is worked on.
Frost {
    id: b
    required property var app
    readonly property string what: app.inside || ""
    visible: what.length > 0 || app.doc.deep === true
    width: row.width + Theme.s3 + Theme.px(6); height: Theme.px(40)
    readonly property var names: ({ mask: "Opacity Mask", pattern: "Pattern", symbol: "Symbol", group: "Group" })
    Row {
        id: row
        x: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "arrow-elbow-down-right"; size: Theme.px(15); color: Theme.primary }
        Txt { anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.s2; text: "Isolation Mode: " + (b.what.length ? b.names[b.what] || "it" : "Smart Object"); font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall }
        Button { visible: b.what === "pattern" || !b.what.length; compact: true; text: "Discard"; onClicked: b.app.leaveInside(false) }
        Button { compact: true; kind: "primary"; icon: "check"; text: "Done"; onClicked: b.app.leaveInside(true) }
    }
}
