import QtQuick
import Shade

// A line in a list: a number or an icon, a name (as it is spelled), something quieter at the right.
Rectangle {
    id: r
    property string number
    property string icon
    property string text
    property string note                    // under it
    property string sub                     // at the right
    property string tip
    property bool on: false
    property bool strong: true
    property bool boxed: false              // stands on a row of its own ground
    property bool still: false              // says something, does nothing
    property real indent: 0
    property string face                    // drawn in this font
    property real faceSize: Theme.fsBody
    property bool boldFace: false
    property bool italicFace: false
    property color ink: Theme.textPrimary
    property alias tools: extra.data        // shown while the mouse is on it
    readonly property bool hovered: area.containsMouse || hover.hovered || keys.activeFocus || inTools
    readonly property bool inTools: { for (const c of extra.children) for (const k of c.children) if (k.activeFocus) return true; return false }
    signal clicked(var mouse)
    signal doubleClicked()

    width: parent ? parent.width : 0
    height: note.length ? Theme.px(38) : Math.max(Theme.px(26), name.implicitHeight + Theme.px(8))
    radius: Theme.rControl
    color: on ? Theme.selBg : hovered && !still ? Theme.inner : boxed ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
    Accessible.role: Accessible.ListItem
    Accessible.name: text + (sub.length ? ", " + sub : "")
    Accessible.selected: on
    Accessible.onPressAction: clicked(null)

    Txt { id: num; visible: r.number.length > 0; x: Theme.px(6) + r.indent; y: name.y + name.baselineOffset - baselineOffset; text: r.number; font.pixelSize: Theme.fsSmall; color: Theme.textMuted }
    Icon { id: ic; visible: r.icon.length > 0; x: Theme.px(6) + r.indent; y: (r.height - height) / 2; name: r.icon; size: Theme.px(14); color: r.on ? Theme.primary : Theme.textMuted }
    Txt {
        id: name
        x: ic.visible ? ic.x + ic.width + Theme.px(8) : num.visible ? num.x + Math.max(num.width + Theme.px(8), Theme.px(20)) : Theme.px(6) + r.indent
        y: r.note.length ? Theme.px(4) : (r.height - height) / 2
        width: (extra.visible ? extra.x : right.x) - x - Theme.px(6)
        text: r.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        color: r.ink
        font.family: r.face.length ? r.face : Theme.font
        font.pixelSize: r.face.length ? r.faceSize : Theme.fsSmall
        font.italic: r.italicFace
        font.weight: r.face.length ? (r.boldFace ? Font.Bold : Font.Normal) : r.strong ? Theme.wStrong : Theme.wBody
    }
    Txt { visible: r.note.length > 0; x: name.x; y: name.y + name.height + Theme.px(1); width: r.width - x - Theme.px(6); elide: Text.ElideRight; text: r.note; textFormat: Text.PlainText; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    Txt { id: right; visible: !extra.visible; x: r.width - width - Theme.px(6); y: (r.height - height) / 2; text: r.sub; textFormat: Text.PlainText; color: r.boxed ? Theme.textPrimary : r.on ? Theme.textMuted : Theme.textFaint; font.pixelSize: r.boxed ? Theme.fsSmall : Theme.fsCaption; font.weight: r.boxed ? Theme.wStrong : Theme.wBody
          width: Math.min(implicitWidth, r.width * 0.6); elide: Text.ElideLeft }
    MouseArea { id: area; anchors.fill: parent; enabled: !r.still; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton; onClicked: (m) => r.clicked(m); onDoubleClicked: r.doubleClicked() }
    HoverHandler { id: hover }
    Row { id: extra; visible: children.length > 0 && r.hovered; anchors.right: parent.right; anchors.rightMargin: Theme.px(2); anchors.verticalCenter: parent.verticalCenter }
    KeyTarget { id: keys; enabled: !r.still; onGo: r.clicked(null) }
    Tip { target: area; text: r.tip }
}
