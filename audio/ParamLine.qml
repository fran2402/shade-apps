import QtQuick
import Shade
import ShadeOffice

// One setting of an effect, as the control for what it is. `p` as the engine tells it.
Item {
    id: l
    required property var app
    property var p: ({ id: "", name: "", min: 0, max: 1, "default": 0, unit: "None", taper: "Linear", choices: [] })
    property var all: [p]                   // the settings it stands among: their names are given the same room
    readonly property real nameW: { let n = 6; for (const q of all) if (q.unit !== "Toggle") n = Math.max(n, q.name.length); return metrics.advanceWidth * n + Theme.px(8) }
    TextMetrics { id: metrics; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wBody; text: "n" }
    property var value                      // undefined: as it is by itself
    readonly property real v: value === undefined ? p["default"] : value
    signal put(real v, bool last)
    width: parent ? parent.width : 0
    height: it.item ? it.item.height : 0
    Loader { id: it; width: parent.width; sourceComponent: l.p.unit === "Toggle" ? onOff : l.p.unit === "Choice" ? choice : slider }
    Component { id: onOff; SwitchLine { name: l.p.name; on: l.v >= 0.5; onToggled: (v) => l.put(v ? 1 : 0, true) } }
    Component {
        id: choice
        Item {
            height: Theme.px(30)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: l.p.name; font.pixelSize: Theme.fsSmall }
            Drop { anchors.right: parent.right; width: parent.width - l.nameW; implicitWidth: 0; implicitHeight: Theme.px(26); options: Array.from(l.p.choices); current: l.p.choices[Math.round(l.v)] || ""; onPicked: (i) => l.put(i, true) }
        }
    }
    Component {
        id: slider
        SlideLine {
            readonly property bool two: l.p.taper !== "Log" && l.p.min === -l.p.max
            name: l.p.name; nameW: l.nameW
            from: 0; to: 1; step: 0.0005; resetTo: l.app.parPos(l.p, l.p["default"])
            value: l.app.parPos(l.p, l.v)
            format: (k) => l.app.parText(l.p, l.app.parVal(l.p, k)); parse: (n, t) => l.app.parRead(l.p, n, t)
            onMoved: (k) => l.put(l.app.parVal(l.p, k), false)
            onDone: (k) => l.put(l.app.parVal(l.p, k), true)
        }
    }
}
