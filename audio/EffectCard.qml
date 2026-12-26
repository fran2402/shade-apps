import QtQuick
import Shade
import ShadeOffice

// One effect in a track's rack: on or off, its place, its settings, and what it does where that can be drawn.
Column {
    id: c
    required property var app
    property var t: null
    property var i: ({ slot: 0, plugin: "", params: {}, on: true, active: true, info: null })
    property int nth: 0
    property int count: 1
    readonly property var fx: app.fxOf(i.plugin, i.info)
    readonly property bool curved: /^eq_[17]band$/.test(fx.id)
    property bool open: !Store.flag("audio/shut/" + i.plugin, false)
    signal moveTo(int nth)
    function menu(x, y) {
        const a = app, slot = i.slot, id = t.id;
        a.menuAt(c, x, y, [
            { text: "reset", icon: "arrow-counter-clockwise", run: () => { const p = {}; for (const q of c.fx.params) p[q.id] = q["default"]; a.run("mix.insert_params", { track: id, slot: slot, params: p }) } },
            { text: "apply to selection", icon: "=audioconsolidate", enabled: c.fx.offline === true && c.t.kind === "audio", run: () => a.process(c.i.plugin, c.i.params) }, null,
            { text: "move up", icon: "arrow-up", enabled: nth > 0, run: () => c.moveTo(nth - 1) }, { text: "move down", icon: "arrow-down", enabled: nth < count - 1, run: () => c.moveTo(nth + 1) }, null,
            { text: "delete", icon: "trash", run: () => a.run("mix.insert_remove", { track: id, slot: slot }) }]);
    }
    width: parent ? parent.width : 0
    spacing: Theme.px(4)
    Rectangle { width: parent.width; height: 1; color: Theme.line; visible: c.nth > 0 }
    Item {
        width: parent.width; height: Theme.px(28)
        opacity: c.i.on ? 1 : 0.55
        Rectangle { visible: ha.containsMouse; anchors.fill: parent; anchors.leftMargin: -Theme.px(4); anchors.rightMargin: -Theme.px(4); radius: Theme.rControl; color: Theme.inner }
        Icon { id: ic; anchors.verticalCenter: parent.verticalCenter; name: c.app.fxIcon(c.fx); size: Theme.px(15); color: Theme.textMuted }
        Txt { x: ic.width + Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: tools.x - x - Theme.px(4); elide: Text.ElideRight; text: c.fx.name; textFormat: Text.PlainText; font.weight: Theme.wStrong }
        MouseArea { id: ha; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor; onClicked: (m) => { if (m.button === Qt.RightButton) c.menu(m.x, m.y); else { c.open = !c.open; Store.setValue("audio/shut/" + c.i.plugin, !c.open) } } }
        Row {
            id: tools
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            SmallButton { icon: "power"; on: c.i.on === true; tip: c.i.on ? "bypass" : "enable"; onClicked: c.app.run("mix.insert_bypass", { track: c.t.id, slot: c.i.slot, value: c.i.on }) }
            SmallButton { id: dots; icon: "dots-three"; tip: "more"; onClicked: c.menu(dots.x + tools.x, height) }
        }
    }
    Column {
        visible: c.open
        width: parent.width
        spacing: Theme.px(3)
        opacity: c.i.on ? 1 : 0.55
        Txt { visible: !!c.i.info && c.i.info.missing === true; width: parent.width; wrapMode: Text.Wrap; text: "This plug-in is not installed"; color: Theme.orange; font.pixelSize: Theme.fsSmall }
        Loader { width: parent.width; active: c.curved; visible: active; sourceComponent: EqCurve { app: c.app; fx: c.fx; params: c.i.params; onPut: (o, last) => c.app.live("mix.insert_params", { track: c.t.id, slot: c.i.slot, params: o }, last) } }
        Repeater { model: c.open && !c.curved ? c.fx.params.length : 0; delegate: ParamLine { required property int index; app: c.app; p: c.fx.params[index]; all: c.fx.params; value: c.i.params[p.id]; onPut: (v, last) => { const o = {}; o[p.id] = v; c.app.live("mix.insert_params", { track: c.t.id, slot: c.i.slot, params: o }, last) } } }
    }
}
