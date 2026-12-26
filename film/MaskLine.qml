import QtQuick
import Shade
import ShadeOffice

// Where an effect is let through: drawn in the picture while it is chosen here.
Column {
    id: k
    required property var app
    property int effect: 0
    property var m: ({ i: 0, name: "", feather: {}, opacity: {}, expansion: {} })
    readonly property bool on: !!app.sel.mask && app.sel.mask.clip === app.clip.id && app.sel.mask.effect === effect && app.sel.mask.mask === m.i
    function say(o, last) { app.live("masks.set", Object.assign({ clip: app.clip.id, effect: effect, mask: m.i }, o), last !== false) }
    width: parent ? parent.width : 0
    spacing: Theme.px(3)
    ListRow {
        icon: "=quickmask"; text: k.m.name || "Mask"; on: k.on; boxed: true
        onClicked: k.app.look("masks.select", k.on ? { none: true } : { clip: k.app.clip.id, effect: k.effect, mask: k.m.i })
        tools: Row {
            SmallButton { icon: "=inverse"; on: k.m.inverted === true; tip: "invert mask"; onClicked: k.say({ inverted: !k.m.inverted }) }
            SmallButton { icon: "crosshair"; tip: "track mask forward"; onClicked: k.app.run("masks.track", { clip: k.app.clip.id, effect: k.effect, mask: k.m.i, direction: "forward", wait: false }) }
            SmallButton { id: rc; icon: "=converttoshape"; tip: "round corners"; onClicked: k.app.menuAt(rc, 0, height, [["slightly rounded", 20], ["more", 60], ["fully rounded", 160]].map(x => ({ text: x[0], icon: "=converttoshape", run: () => k.app.run("masks.roundCorners", { clip: k.app.clip.id, effect: k.effect, mask: k.m.i, radius: x[1] }) }))) }
            SmallButton { icon: "trash"; tip: "delete"; onClicked: k.app.run("masks.remove", { clip: k.app.clip.id, effect: k.effect, mask: k.m.i }) }
        }
    }
    Column {
        visible: k.on
        x: Theme.s2; width: parent.width - x
        spacing: Theme.px(3)
        SlideLine { name: "feather"; from: 0; to: 400; resetTo: 0; value: k.m.feather.value || 0; onMoved: (v) => k.say({ feather: v }, false); onDone: (v) => k.say({ feather: v }) }
        SlideLine { name: "opacity"; from: 0; to: 100; resetTo: 100; value: k.m.opacity.value === undefined ? 100 : k.m.opacity.value; format: (v) => Math.round(v) + "%"; onMoved: (v) => k.say({ opacity: v }, false); onDone: (v) => k.say({ opacity: v }) }
        SlideLine { name: "expansion"; from: -200; to: 200; bipolar: true; value: k.m.expansion.value || 0; onMoved: (v) => k.say({ expansion: v }, false); onDone: (v) => k.say({ expansion: v }) }
        Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Mask mode"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(150); implicitHeight: Theme.px(26); options: ["none", "add", "subtract", "intersect", "lighten", "darken", "difference"].map(t => ({ text: Theme.cap(t), value: t })); current: Theme.cap(String(k.m.mode || "").toLowerCase()); onPicked: (i, v) => k.say({ mode: v }) } }
    }
}
