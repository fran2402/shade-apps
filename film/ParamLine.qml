import QtQuick
import Shade
import ShadeOffice

// One setting of an effect, as the control for what it is; with a key for the moment at the
// playhead, and under it how it moves.
Column {
    id: l
    required property var app
    property var p: ({ id: "", name: "", kind: "" })
    property int effect: 0
    property bool keyed: true               // it can move over time here
    property string name: app.us(p.name || "")
    signal put(var v, bool last)
    readonly property bool moves: keyed && p.moves === true && p.kind !== "text"
    readonly property bool animated: p.animated === true
    readonly property bool onKey: animated && Array.from(p.keys || []).some(k => Math.abs(k.t - app.clip.t) < app.fd * Math.abs(app.clip.speed || 1) / 2)
    width: parent ? parent.width : 0
    spacing: Theme.px(3)
    Item {
        width: parent.width; height: body.height
        Loader {
            id: body
            width: parent.width - (l.keyed ? Theme.px(24) : 0)
            sourceComponent: ({ number: number, angle: angle, point: point, "switch": onOff, choice: choice, color: color, text: words, curve: curve, wheel: wheel })[l.p.kind] || none
        }
        Item {
            visible: l.moves
            anchors.right: parent.right; y: Math.max(0, Math.round((Math.min(body.height, Theme.px(28)) - height) / 2))
            width: Theme.px(20); height: Theme.px(24)
            Rectangle { anchors.centerIn: parent; width: Theme.px(8); height: width; rotation: 45; radius: 1; color: l.onKey ? Theme.primary : "transparent"; border.width: Math.max(1, Theme.px(1.5)); border.color: l.animated ? Theme.primary : ka.containsMouse ? Theme.textPrimary : Theme.textFaint }
            Accessible.role: Accessible.Button
            Accessible.name: l.name + ": key"
            Accessible.onPressAction: go()
            function go() { const a = l.app, o = { clip: a.clip.id, effect: l.effect, param: l.p.id }; if (!l.animated) a.run("effects.toggleAnimation", o); else a.run("effects.addKeyframe", Object.assign({ time: Math.round(Math.max(a.clip.s, Math.min(a.clip.s + a.clip.d - a.fd, a.now))) }, o)) }
            MouseArea {
                id: ka
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (e) => {
                    if (e.button === Qt.LeftButton) { parent.go(); return }
                    const a = l.app, o = { clip: a.clip.id, effect: l.effect, param: l.p.id };
                    a.menuAt(parent, e.x, e.y, [{ text: l.animated ? "animation off" : "turn on animation", icon: "path", run: () => a.run("effects.toggleAnimation", o) }, { text: "reset", icon: "arrow-counter-clockwise", run: () => a.run("effects.resetParam", o) }]);
                }
            }
            Tip { target: ka; text: !l.animated ? "Add a keyframe and turn on animation" : l.onKey ? "Delete keyframe" : "Add keyframe" }
        }
    }
    Loader { active: l.moves && l.animated; visible: active; width: parent.width; sourceComponent: KeyStrip { app: l.app; effect: l.effect; p: l.p } }

    Component { id: none; Item { height: Theme.px(26); Txt { anchors.verticalCenter: parent.verticalCenter; text: l.name; font.pixelSize: Theme.fsSmall; color: Theme.textMuted } } }
    Component {
        id: number
        SlideLine {
            readonly property int d: l.p.decimals === undefined || l.p.decimals === null ? 1 : l.p.decimals
            name: l.name
            nameW: Theme.px(84)
            from: Math.min(l.p.from !== null && l.p.from !== undefined ? l.p.from : 0, l.p.value); to: Math.max(l.p.id === "scale" || l.p.id === "scale_width" ? 200 : l.p.to !== null && l.p.to !== undefined ? l.p.to : 100, l.p.value)
            step: (to - from) > 20 ? 1 : (to - from) > 2 ? 0.1 : 0.01
            bipolar: from < 0 && to > 0 && Math.abs(from + to) < 1e-6
            resetTo: typeof l.p["default"] === "number" ? l.p["default"] : NaN
            value: typeof l.p.value === "number" ? l.p.value : 0
            format: (v) => { const n = Math.min(3, step < 0.1 ? 2 : step < 1 ? Math.max(1, d) : Math.abs(v % 1) > 0.05 ? 1 : 0); return (Math.abs(v) < 1e-9 ? 0 : v).toFixed(n) + (l.p.unit === "%" ? "%" : l.p.unit === "°" ? "°" : l.p.unit ? " " + l.p.unit : "") }
            onMoved: (v) => l.put(v, false)
            onDone: (v) => l.put(v, true)
        }
    }
    Component { id: angle; SlideLine { name: l.name; nameW: Theme.px(84); from: Math.min(-180, l.p.value); to: Math.max(180, l.p.value); step: 1; bipolar: from === -180 && to === 180; resetTo: l.p["default"] || 0; value: l.p.value || 0; format: (v) => (Math.abs(v % 1) > 0.05 ? v.toFixed(1) : Math.round(v)) + "°"; onMoved: (v) => l.put(v, false); onDone: (v) => l.put(v, true) } }
    Component {
        id: point
        Item {
            id: pt
            height: Theme.px(28)
            readonly property var v: l.p.value || [0, 0]
            Txt { anchors.verticalCenter: parent.verticalCenter; text: l.name; font.pixelSize: Theme.fsSmall }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Repeater {
                    model: 2
                    delegate: Scrub { required property int index; label: index ? "Y" : "X"; name: l.name; value: pt.v[index]; onChanged: (n, last) => { const q = [pt.v[0], pt.v[1]]; q[index] = n; l.put(q, last) } }
                }
            }
        }
    }
    Component { id: onOff; SwitchLine { name: l.name; on: l.p.value === true; onToggled: (v) => l.put(v, true) } }
    Component { id: choice; Item { height: Theme.px(30); Txt { id: cn; anchors.verticalCenter: parent.verticalCenter; text: l.name; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Math.min(Theme.px(170), parent.width - cn.width - Theme.s2); implicitHeight: Theme.px(26); options: Array.from(l.p.choices || []).map((c, i) => ({ text: l.app.us(c), value: i })); current: l.app.us((l.p.choices || [])[l.p.value] || ""); onPicked: (i, v) => l.put(v, true) } } }
    Component { id: color; ColorLine { app: l.app; name: l.name; current: l.app.hexOf(l.p.value); onPicked: (v, last) => l.put(v, last) } }
    Component {
        id: words
        Item {
            height: Theme.px(32)
            Txt { id: wn; anchors.verticalCenter: parent.verticalCenter; text: l.name; font.pixelSize: Theme.fsSmall }
            Field { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width - wn.width - Theme.s2; implicitHeight: Theme.px(26); text: l.p.value || ""; onAccepted: { l.put(text, true); l.app.back(true) } input.onEditingFinished: if (text !== (l.p.value || "")) l.put(text, true) }
        }
    }
    Component { id: curve; Column { spacing: Theme.px(4); Label { name: l.name } Curve { around: l.p.hue === true; value: l.p.value; onChanged: (v, last) => l.put(v, last) } } }
    Component { id: wheel; Item { height: wd.height; Txt { text: l.name; font.pixelSize: Theme.fsSmall } Wheel { id: wd; anchors.right: parent.right; width: Theme.px(110); name: l.name; value: l.p.value; onChanged: (v, last) => l.put(v, last) } } }
}
