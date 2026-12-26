import QtQuick
import Shade
import ShadeDevelop

// Eight colours, each its hue, saturation or luminance; in black and white, how bright each turns out.
Column {
    id: m
    required property var app
    required property var develop
    readonly property bool bw: develop.options.bw === true
    property int kind: 0
    readonly property var kinds: ["hue", "sat", "lum"]
    // name, and the colour before it, itself and the one after on the way round
    readonly property var colours: [["red", "#b0508a", "#c4504a", "#c07a3c"], ["orange", "#c4504a", "#c07a3c", "#b8a23e"], ["yellow", "#c07a3c", "#b8a23e", "#6fa04c"],
                                    ["green", "#b8a23e", "#6fa04c", "#4aa39a"], ["aqua", "#6fa04c", "#4aa39a", "#4f7fc4"], ["blue", "#4aa39a", "#4f7fc4", "#7c62bd"],
                                    ["purple", "#4f7fc4", "#7c62bd", "#b0508a"], ["magenta", "#7c62bd", "#b0508a", "#c4504a"]]
    spacing: Theme.s1

    Seg {
        id: seg
        visible: !m.bw
        width: parent.width
        height: Theme.controlSm
        fill: true
        model: [{ text: "hue" }, { text: "saturation" }, { text: "luminance" }]
        onActivated: (i) => { m.kind = i; if (["hue", "sat", "lum"].indexOf(m.app.pick) >= 0) m.app.pick = m.kinds[i] }
        Binding { target: seg; property: "currentIndex"; value: m.kind }
    }
    Column {
        width: parent.width
        Repeater {
            model: m.colours
            delegate: Adjust {
                required property var modelData
                width: m.width
                develop: m.develop
                control: m.bw ? "bw." + modelData[0] : "mixer." + modelData[0] + "." + m.kinds[m.kind]
                name: modelData[0]; group: m.bw ? "B&W" : seg.model[m.kind].text
                readonly property color me: modelData[2]
                slice: Rectangle {
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: !m.bw && m.kind === 0 ? modelData[1] : !m.bw && m.kind === 1 ? "#77787a" : Qt.darker(me, 2.4) }
                        GradientStop { position: 0.5; color: !m.bw && m.kind === 1 ? Qt.tint("#77787a", Theme.soft(me, 0.5)) : me }
                        GradientStop { position: 1; color: !m.bw && m.kind === 0 ? modelData[3] : !m.bw && m.kind === 1 ? me : Qt.lighter(me, 1.6) }
                    }
                }
            }
        }
    }
}
