import QtQuick
import Shade
import ShadeOffice

// Where a strip is heard in a room with speakers around: the point pulled between them, the middle
// speaker's share and what goes to the deep one.
Column {
    id: a
    required property var app
    property string strip
    property real track: 0
    property var v: [0, 100, 100, -96]      // left to right, back to front, middle, deep
    property var held: null
    readonly property var now: held || v
    function put(o) { let n = Object.keys(o).length; for (const k in o) app.run("mixer.setValue", { strip: strip, lane: "pan51." + k, value: o[k] }, () => { if (!--n) a.held = null }) }
    width: parent ? parent.width : 0; spacing: Theme.px(6)
    Rectangle {
        id: room
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, Theme.px(190)); height: width
        radius: Theme.rControl; color: Theme.inner
        Repeater { model: [[0.08, 0.06, "L"], [0.5, 0.06, "C"], [0.92, 0.06, "R"], [0.08, 0.94, "Ls"], [0.92, 0.94, "Rs"]]; delegate: Txt { required property var modelData; x: modelData[0] * room.width - width / 2; y: modelData[1] * room.height - height / 2; text: modelData[2]; color: Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong } }
        Rectangle { anchors.centerIn: parent; width: parent.width * 0.68; height: width; color: "transparent"; border.width: 1; border.color: Theme.line; radius: Theme.px(3) }
        Rectangle { id: puck; readonly property real r: room.width * 0.34; x: room.width / 2 + a.now[0] / 100 * r - width / 2; y: room.height / 2 - a.now[1] / 100 * r - height / 2; width: Theme.px(16); height: width; radius: width / 2; color: Theme.primary; border.width: Theme.px(2); border.color: Theme.primaryInk }
        Accessible.role: Accessible.Slider; Accessible.name: "Surround position"
        MouseArea {
            anchors.fill: parent; preventStealing: true; cursorShape: Qt.SizeAllCursor
            function go(e) { const c = (n) => Math.max(-100, Math.min(100, Math.abs(n) < 4 ? 0 : Math.round(n))); a.held = [c((e.x - room.width / 2) / puck.r * 100), c((room.height / 2 - e.y) / puck.r * 100), a.v[2], a.v[3]]; a.app.ask("hold", { track: a.track, lane: "pan51.x", value: a.held[0] }); a.app.ask("hold", { track: a.track, lane: "pan51.y", value: a.held[1] }) }
            onPressed: (e) => go(e); onPositionChanged: (e) => go(e)
            onReleased: { a.app.ask("hold", { track: a.track, lane: "pan51.x" }); a.app.ask("hold", { track: a.track, lane: "pan51.y" }, () => a.held = null) }
        }
    }
    SlideLine { name: "center level"; from: 0; to: 100; resetTo: 100; value: a.v[2]; format: (v) => Math.round(v) + "%"; onDone: (v) => a.put({ center: v }) }
    SlideLine { name: "LFE level"; from: -96; to: 15; resetTo: -96; value: a.v[3]; format: (v) => v <= -95 ? "none" : v.toFixed(1) + " dB"; onDone: (v) => a.put({ lfe: v }) }
}
