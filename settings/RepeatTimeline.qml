import QtQuick
import Shade
import ShadeSettings

// Key repeat as what happens while you hold a key. Top: one second from the press; drag the
// marker to where repeating starts, and the repeats after it come at the chosen speed. Bottom:
// one second of repeats, a tick each; drag right for more. Left/right move the start, up/down the
// speed; double-click a lane resets it.
Vis {
    id: t
    property real delay: 300
    property real rate: 25
    property real delayFrom: 150
    property real delayTo: 800
    property real rateFrom: 10
    property real rateTo: 60
    signal delayDone(real v)
    signal rateDone(real v)
    readout: Math.round(delay) + " ms · " + Math.round(rate) + "/s"
    typed: (n) => { setDelay(n[0], true); if (n.length > 1) setRate(n[1], true) }
    stageH: Theme.px(76)
    Accessible.role: Accessible.Slider

    readonly property real span: 1000          // the top lane, ms
    function setDelay(v, finish) { v = Math.max(delayFrom, Math.min(delayTo, Math.round(v / 25) * 25)); if (v !== delay) delay = v; if (finish) delayDone(delay) }
    function setRate(v, finish) { v = Math.max(rateFrom, Math.min(rateTo, Math.round(v))); if (v !== rate) rate = v; if (finish) rateDone(rate) }
    Keys.onLeftPressed: setDelay(delay - 25, true)
    Keys.onRightPressed: setDelay(delay + 25, true)
    Keys.onDownPressed: setRate(rate - 1, true)
    Keys.onUpPressed: setRate(rate + 1, true)

    component Lane: Rectangle {
        width: parent.width; height: Theme.px(34)
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.16)
        border.width: 1; border.color: Theme.line
    }

    Column {
        anchors.fill: parent
        spacing: Theme.px(8)

        // ── hold: press, wait, repeats
        Lane {
            id: hold
            readonly property real x0: Theme.px(30)                     // the press
            readonly property real w: width - x0 - Theme.px(8)
            function px(ms) { return x0 + w * ms / t.span }
            // the press, as a key
            Rectangle {
                x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(20); height: Theme.px(22); radius: Theme.px(4)
                color: Theme.tertiary
                Txt { anchors.centerIn: parent; text: "a"; color: Theme.tertiaryInk; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsCaption }
            }
            // where the start may go
            Rectangle { x: hold.px(t.delayFrom); width: hold.px(t.delayTo) - x; y: parent.height - Theme.px(5); height: Theme.px(2); radius: 1; color: Qt.rgba(1, 1, 1, 0.10) }
            // the wait
            Rectangle { x: hold.x0; width: hold.px(t.delay) - x; y: Theme.px(21); height: 1; color: Theme.textFaint }
            Txt { visible: hold.px(t.delay) - hold.x0 > implicitWidth + Theme.px(12)
                  x: hold.x0 + (hold.px(t.delay) - hold.x0 - width) / 2; y: Theme.px(2)
                  text: "wait " + Math.round(t.delay) + " ms"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
            // the repeats
            Repeater {
                model: Math.max(0, Math.floor((t.span - t.delay) / (1000 / t.rate)))
                delegate: Rectangle {
                    required property int index
                    x: hold.px(t.delay + (index + 1) * 1000 / t.rate) - width / 2
                    y: Theme.px(16)
                    width: Math.max(2, Theme.px(2)); height: Theme.px(11); radius: 1
                    color: Theme.tertiary
                    opacity: 0.85 - 0.5 * index / Math.max(1, t.span / (1000 / t.rate))
                }
            }
            // the start marker
            Rectangle {
                x: hold.px(t.delay) - width / 2; anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(10); height: parent.height + Theme.px(4); radius: width / 2
                color: Theme.tertiary
                border.width: Math.max(2, Theme.px(2)); border.color: dm.pressed || t.activeFocus ? Theme.primary : Theme.textPrimary
            }
            MouseArea {
                id: dm
                anchors.fill: parent
                cursorShape: Qt.SizeHorCursor
                preventStealing: true
                function at(m) { return (m.x - hold.x0) / hold.w * t.span }
                onPressed: (m) => { t.forceActiveFocus(); t.setDelay(at(m), false) }
                onPositionChanged: (m) => { if (pressed) t.setDelay(at(m), false) }
                onReleased: t.delayDone(t.delay)
                onDoubleClicked: t.setDelay(300, true)
            }
        }

        // ── speed: one second of repeats
        Lane {
            id: comb
            readonly property real pad: Theme.px(8)
            readonly property real w: width - 2 * pad
            readonly property real f: (t.rate - t.rateFrom) / (t.rateTo - t.rateFrom)
            Repeater {
                model: Math.round(t.rate)
                delegate: Rectangle {
                    required property int index
                    x: comb.pad + comb.w * (index + 0.5) / t.rate - width / 2
                    y: Theme.px(16)
                    width: Math.max(1, Theme.px(2)); height: Theme.px(11); radius: 1
                    color: Theme.tertiary; opacity: 0.75
                }
            }
            Txt { x: comb.pad; y: Theme.px(2); text: "one second of repeats"; font.pixelSize: Theme.fsMicro; color: Theme.textFaint }
            Rectangle {
                x: comb.pad + comb.w * comb.f - width / 2; anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(10); height: parent.height + Theme.px(4); radius: width / 2
                color: Theme.tertiary
                border.width: Math.max(2, Theme.px(2)); border.color: rm.pressed || t.activeFocus ? Theme.primary : Theme.textPrimary
            }
            MouseArea {
                id: rm
                anchors.fill: parent
                cursorShape: Qt.SizeHorCursor
                preventStealing: true
                function at(m) { return t.rateFrom + (t.rateTo - t.rateFrom) * Math.max(0, Math.min(1, (m.x - comb.pad) / comb.w)) }
                onPressed: (m) => { t.forceActiveFocus(); t.setRate(at(m), false) }
                onPositionChanged: (m) => { if (pressed) t.setRate(at(m), false) }
                onReleased: t.rateDone(t.rate)
                onDoubleClicked: t.setRate(25, true)
            }
        }
    }
}
