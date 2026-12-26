import QtQuick
import Shade

// The level of the mix, left over right, on one scale: the peak now, the loudest of the last seconds, and
// whether anything went over. A click forgets that.
Item {
    id: m
    required property var app
    readonly property var v: Array.from(app.meters.main || [0, 0])
    property var held: [0, 0]
    property var worst: [0, 0]
    onVChanged: { for (let i = 0; i < 2; i++) { if ((v[i] || 0) >= held[i]) { held = i ? [held[0], v[1]] : [v[0], held[1]]; fall.restart() } if ((v[i] || 0) > worst[i]) worst = i ? [worst[0], v[1]] : [v[0], worst[1]] } }
    Timer { id: fall; interval: 1600; onTriggered: m.held = [m.v[0] || 0, m.v[1] || 0] }
    readonly property real peak: Math.max(worst[0], worst[1])
    readonly property real barW: width - Theme.px(58)
    Accessible.role: Accessible.StaticText; Accessible.name: "Main level"
    Repeater {
        model: 2
        delegate: Item {
            id: b
            required property int index
            y: Theme.px(6) + index * Theme.px(11); width: m.barW; height: Theme.px(9)
            Rectangle { anchors.fill: parent; radius: Theme.px(2); color: Qt.rgba(0, 0, 0, 0.28) }
            Item { width: Math.round(parent.width * m.app.meterPos(m.v[b.index])); height: parent.height; clip: true
                Rectangle { width: m.barW; height: parent.height; radius: Theme.px(2); gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.soft(Theme.green, 0.75) } GradientStop { position: 0.68; color: Theme.green } GradientStop { position: 0.84; color: Theme.yellow } GradientStop { position: 0.96; color: Theme.red } } } }
            Rectangle { visible: m.held[b.index] > 0.001; x: Math.round(m.barW * m.app.meterPos(m.held[b.index])) - 1; width: Theme.px(2); height: parent.height; color: m.held[b.index] >= 1 ? Theme.red : Theme.textPrimary }
        }
    }
    Repeater {
        model: [-60, -48, -36, -24, -18, -12, -6, -3, 0]
        delegate: Item { required property int modelData; x: Math.round(m.barW * (1 + modelData / 60)); y: Theme.px(29); Rectangle { width: 1; height: Theme.px(3); color: Theme.tick } Txt { visible: m.barW > Theme.px(330) || (m.barW > Theme.px(240) ? modelData !== -3 : [-60, -36, -18, 0].indexOf(modelData) >= 0); x: modelData === -60 ? 0 : modelData === 0 ? -width : -width / 2; y: Theme.px(3); text: modelData === 0 ? "0" : "−" + -modelData; color: Theme.textFaint; font.pixelSize: Theme.fsMicro } }
    }
    Rectangle {
        anchors.right: parent.right; y: Theme.px(6); width: Theme.px(50); height: Theme.px(20); radius: Theme.rControl
        color: m.peak >= 1 ? Theme.red : Theme.inner
        Txt { anchors.centerIn: parent; text: m.app.dB(m.peak > 0 ? 20 * Math.log10(m.peak) : null); font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy; color: m.peak >= 1 ? Theme.base : Theme.textPrimary }
        MouseArea { id: ca; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { m.worst = [0, 0]; m.held = [0, 0] } }
        Tip { target: ca; text: "Peak level. Click to reset" }
    }
}
