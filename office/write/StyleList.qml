import QtQuick
import Shade
import ShadeOffice

// The document's styles in their own letters and sizes, in the panel's ink; a dot shows the color
// one has on the page.
Column {
    id: k
    required property var app
    property int most: 100
    signal use(string id)
    width: parent ? parent.width : 0
    spacing: Theme.px(1)
    Repeater {
        model: (office.state.styles || []).slice(0, k.most)
        delegate: Rectangle {
            id: r
            required property var modelData
            readonly property bool on: k.app.fmt.style === modelData.id
            // (none for the page's own ink, black or nearly)
            readonly property string own: { const c = k.app.hex(modelData.color); if (!c || !c.length) return ""; const q = Qt.color(c); return Math.max(q.r, q.g, q.b) < 0.16 ? "" : c }
            width: k.width
            height: Math.max(Theme.px(28), name.implicitHeight + Theme.px(6))
            radius: Theme.rControl
            color: on ? Theme.selBg : area.containsMouse ? Theme.hoverBg : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.motionMs } }
            Accessible.role: Accessible.Button
            Accessible.name: name.text
            Accessible.checked: on
            Accessible.onPressAction: k.use(modelData.id)
            Text {
                id: name
                x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
                width: (dot.visible ? dot.x : size.x) - x - Theme.px(6)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: r.modelData.name === "Normal" ? "Body text" : r.modelData.name
                color: r.on ? Theme.primary : Theme.textPrimary
                font.family: r.modelData.font
                font.pixelSize: Theme.fs(Math.max(11, Math.min(23, r.modelData.size * 0.95)))
                font.weight: r.modelData.bold ? Font.Bold : Font.Normal
                font.italic: r.modelData.italic
            }
            Rectangle { id: dot; visible: r.own.length > 0; width: Theme.px(8); height: width; radius: width / 2; x: k.width - Theme.px(46); anchors.verticalCenter: parent.verticalCenter; color: r.own || "transparent"; border.width: 1; border.color: Theme.soft(Theme.textPrimary, 0.35) }
            Txt { id: size; x: parent.width - width - Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: +r.modelData.size.toFixed(1); font.pixelSize: Theme.fsCaption; color: Theme.textFaint }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: k.use(r.modelData.id) }
            KeyTarget { id: keys; onGo: k.use(r.modelData.id) }
        }
    }
}
