import QtQuick
import QtQuick.Shapes
import Shade

// Boxes side by side, one per choice: sizes, letters, effects, alignment. `flat`: icons without a
// box, spread over the width; `tall`: the icon over its name; `list`: icon and name, no box.
// `face`: a picture of the choice (a Sketch of its `draw`, or a Component that reads parent.m, the
// choice, and parent.hot, whether it is looked at) with the name under it.
// model: [{ text, icon, turn (of the icon, degrees), tip, on, enabled, path }], path: an outline in a 24 by 24 box in place of an icon; picked(index, model[index]).
Grid {
    id: g
    property var model: []
    property bool flat: false
    property bool tall: false
    property bool list: false
    property bool raw: false
    property Component face: Array.from(model || []).some(m => !!m.draw) ? sketch : null
    property real faceH: Theme.px(44)
    Component { id: sketch; Sketch { readonly property var it: parent; anchors.fill: parent; draw: it && it.m ? it.m.draw || [] : []; on: it ? it.on === true : false } }
    signal picked(int index, var item)
    width: parent ? parent.width : 0
    columns: 3
    readonly property bool iconed: Array.from(model || []).some(m => !!m.icon)
    readonly property real gap: flat || list ? 0 : Theme.px(4)
    columnSpacing: gap
    rowSpacing: face ? Theme.px(6) : gap
    // whole pixels, and the last one ends where the panel does
    function edge(i) { return Math.round((width + gap) * i / columns) }
    // Tab stops once: at what is chosen, or the first that can be
    readonly property int entry: { const l = Array.from(model || []), on = l.findIndex(m => m.on === true && m.enabled !== false); return on >= 0 ? on : l.findIndex(m => m.enabled !== false) }
    function aim(i, dx, dy) {
        for (let n = i + dx + dy * columns; n >= 0 && n < rep.count; n += dx + dy * columns) if (rep.itemAt(n).can) { rep.itemAt(n).aim(); return true }
        return false;
    }
    // (by number: another model changes what stands there and makes nothing anew)
    readonly property var items: Array.from(model || [])
    Repeater {
        id: rep
        model: g.items.length
        delegate: Item {
            id: shell
            required property int index
            readonly property var modelData: g.items[index] || ({})
            readonly property bool can: modelData.enabled !== false
            width: c.width; height: c.height
            function aim() { c.aim() }
            // (what cannot be used now still says what it is)
            MouseArea { id: idle; visible: !shell.can && !!shell.modelData.tip; anchors.fill: parent; acceptedButtons: Qt.NoButton; hoverEnabled: true }
            Tip { target: idle; text: Theme.cap(shell.modelData.tip) }
            Rectangle {
                id: c
                readonly property int index: shell.index
                readonly property var modelData: shell.modelData
                readonly property bool on: modelData.on === true
                enabled: shell.can
                opacity: enabled ? 1 : 0.4
                width: g.edge(index % g.columns + 1) - g.edge(index % g.columns) - g.gap
                readonly property bool named: !!modelData.text
                height: g.face ? g.faceH + (named ? Theme.px(20) : 0) : g.tall ? Theme.px(48) : g.flat ? Theme.px(30) : Theme.px(26)
                radius: Theme.rControl
                color: g.face ? (area.containsMouse ? Theme.hoverBg : "transparent") : on ? Theme.selBg : area.containsMouse ? Theme.hoverBg : g.flat || g.list ? "transparent" : Theme.inner
                border.width: on && !g.flat && !g.list && !g.face ? Theme.selOutline : 0
                border.color: Theme.primary
                Behavior on color { ColorAnimation { duration: Theme.motionMs } }
                Accessible.role: Accessible.Button
                Accessible.name: Theme.cap(modelData.tip || modelData.text)
                Accessible.checked: on
                Accessible.onPressAction: g.picked(index, modelData)
                // the picture of it, framed when it is the chosen one
                Rectangle {
                    id: plate
                    visible: g.face !== null
                    width: parent.width; height: g.faceH
                    radius: Theme.rControl
                    color: Theme.inner
                    clip: true
                    Loader {
                        readonly property var m: c.modelData
                        readonly property bool hot: area.containsMouse || keys.activeFocus
                        readonly property bool on: c.on
                        anchors.fill: parent
                        active: g.face !== null
                        sourceComponent: g.face
                    }
                    Rectangle { anchors.fill: parent; color: "transparent"; radius: Theme.rControl; border.width: c.on ? Theme.selOutline : 1; border.color: c.on ? Theme.primary : area.containsMouse ? Theme.textFaint : Theme.hair }
                }
                Icon {
                    id: ic
                    visible: !g.face && !!c.modelData.icon
                    name: c.modelData.icon || ""
                    size: g.tall ? Theme.px(17) : g.list ? Theme.px(14) : Theme.px(16)
                    rotation: c.modelData.turn || 0
                    color: c.on ? Theme.primary : g.list ? Theme.textBody : Theme.textPrimary
                    x: g.list ? Theme.px(6) : (c.width - width) / 2
                    y: g.tall ? Theme.px(8) : (c.height - height) / 2
                }
                Txt {
                    visible: !g.flat && !!c.modelData.text
                    x: g.list ? (g.iconed ? ic.x + ic.width : 0) + Theme.px(6) : (c.width - width) / 2
                    y: g.face ? g.faceH + Theme.px(2) : g.tall ? c.height - height - Theme.px(6) : (c.height - height) / 2
                    width: Math.min(implicitWidth, c.width - (g.list ? x : g.face ? 0 : Theme.px(4)))
                    elide: Text.ElideRight
                    text: g.raw ? c.modelData.text || "" : Theme.cap(c.modelData.text)
                    font.pixelSize: g.face ? Theme.fsCaption : Theme.fsSmall
                    font.weight: Theme.wStrong
                    color: c.on ? Theme.textPrimary : Theme.textBody
                }
                MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: g.picked(c.index, c.modelData) }
                function aim() { keys.forceActiveFocus() }
                KeyTarget { id: keys; stop: c.index === g.entry; step: (dx, dy) => g.aim(c.index, dx, dy); onGo: g.picked(c.index, c.modelData) }
                Loader {
                    active: !!c.modelData.path
                    anchors.centerIn: parent
                    sourceComponent: Shape {
                        width: Theme.px(18); height: width
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath { scale: Qt.size(Theme.px(18) / 24, Theme.px(18) / 24); strokeColor: Theme.textPrimary; strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathSvg { path: c.modelData.path } }
                    }
                }
                Tip { target: area; text: Theme.cap(c.modelData.tip) }
            }
        }
    }
}
