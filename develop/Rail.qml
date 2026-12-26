import QtQuick
import Shade

// The tools, down the window's edge. The one that is out again puts it away.
Column {
    id: r
    required property var app
    readonly property var tools: [["edit", "sliders-horizontal", "edit (E)"], ["crop", "crop", "crop & straighten (R)"], ["heal", "=toolremove", "remove (Q)"], ["mask", "=quickmask", "masks (K)"],
                                  ["info", "info", "info (N)"]]
    spacing: Theme.px(4)
    Repeater {
        model: r.tools
        delegate: Column {
            required property var modelData
            required property int index
            spacing: Theme.px(4)
            // what changes the photo's parts, and what is about the photo
            Item {
                visible: index === 4
                width: Theme.px(38); height: Theme.px(9)
                Rectangle { anchors.centerIn: parent; width: Theme.px(22); height: 1; color: Theme.line }
            }
            IconButton {
                width: Theme.px(38); height: width
                iconSize: Theme.px(18)
                icon: modelData[1]
                checked: r.app.tool === modelData[0]
                tip: modelData[2]
                onClicked: r.app.setTool(checked && modelData[0] !== "edit" ? "edit" : modelData[0])
            }
        }
    }
}
