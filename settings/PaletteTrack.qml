import QtQuick
import Shade
import ShadeSettings

// A Slide whose slices are your accent colors (primary, secondary, tertiary, in bands) as
// each value would make them: `tone(lch, v)` turns a color's OKLCH [L, C, h] (as it is now) into
// the one it gets at v.
Slide {
    id: p
    property var roles: [Theme.primary, Theme.secondary, Theme.tertiary]
    property var tone: (lch, v) => lch
    readonly property var now: roles.map(c => Col.oklch(c))
    slice: Component {
        Column {
            id: sc
            readonly property real v: parent.v
            anchors.fill: parent
            Repeater {
                model: p.now.length
                Rectangle {
                    required property int index
                    width: sc.width; height: sc.height / p.now.length
                    color: { const t = p.tone(p.now[index], sc.v); return Col.fromOklch(Math.max(0, Math.min(1, t[0])), Math.max(0, t[1]), t[2]) }
                }
            }
        }
    }
}
