import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// How the chosen objects blend with what is below them, and their opacity mask.
Part {
    icon: "=paneltransparency"
    text: "Transparency"
    key: "studio-mixing"
    id: mixing
    required property var app
    readonly property var art: app.art
    readonly property var m: art.mixing || ({})
    readonly property bool some: art.count > 0
    Txt { visible: !mixing.some; width: parent.width; wrapMode: Text.Wrap; text: "Select an object to edit its blending mode and opacity. Those of a layer are in the Layers panel."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    SlideLine { visible: mixing.some && !mixing.fold; app: mixing.app; name: "Opacity"; from: 0; to: 100; resetTo: 100; format: (v) => Math.round(v) + "%"; value: mixing.art.opacity === undefined ? 100 : mixing.art.opacity; act: (v) => ["vec:transparency.set", { opacity: v }] }
    Drop {
        visible: mixing.some
        width: parent.width; implicitHeight: Theme.px(28)
        anchors.verticalCenter: undefined
        readonly property var all: ["Normal", "Darken", "Multiply", "ColorBurn", "Lighten", "Screen", "ColorDodge", "Overlay", "SoftLight", "HardLight", "Difference", "Exclusion", "Hue", "Saturation", "Color", "Luminosity"].map(b => ({ value: b, text: Theme.cap(b.replace(/([a-z])([A-Z])/g, "$1 $2").toLowerCase()) }))
        options: all
        current: { const o = all.find(o => o.value.toLowerCase() === String(mixing.art.blend || "Normal").replace(/[ _-]/g, "").toLowerCase()); return o ? o.text : "" }
        onPicked: (i, v) => mixing.app.vec("transparency.set", { blend: v })
    }
    SwitchLine { visible: mixing.some; name: "Isolate Blending"; on: mixing.m.isolate === true; onToggled: (v) => mixing.app.vec("transparency.set", { isolate: v }) }
    SwitchLine { visible: mixing.some; name: "Knockout Group"; on: mixing.m.knockout === "on"; onToggled: (v) => mixing.app.vec("transparency.set", { knockout: v }) }
    Label { visible: !!mixing.m.mask; name: "Opacity Mask" }
    SwitchLine { visible: !!mixing.m.mask; name: "Enable Mask"; on: !!mixing.m.mask && !mixing.m.mask.disabled; onToggled: (v) => mixing.app.vec("transparency.setOpacityMask", { disabled: !v }) }
    SwitchLine { visible: !!mixing.m.mask; name: "Clip"; on: !!mixing.m.mask && mixing.m.mask.clip === true; onToggled: (v) => mixing.app.vec("transparency.setOpacityMask", { clip: v }) }
    SwitchLine { visible: !!mixing.m.mask; name: "Invert Mask"; on: !!mixing.m.mask && mixing.m.mask.invert === true; onToggled: (v) => mixing.app.vec("transparency.setOpacityMask", { invert: v }) }
    SwitchLine { visible: !!mixing.m.mask; name: "Link Mask to Object"; on: !!mixing.m.mask && mixing.m.mask.linked === true; onToggled: (v) => mixing.app.vec("transparency.setOpacityMask", { linked: v }) }
    Acts {
        visible: mixing.some && !mixing.fold
        of: [{ text: "Make Opacity Mask", tip: "Dark areas of the topmost object hide the artwork below", id: "transparency.makeOpacityMask", enabled: mixing.art.count > 1 }, { text: "Release Opacity Mask", id: "transparency.releaseOpacityMask", enabled: !!mixing.m.mask }]
        onPicked: (i, m) => mixing.app.vec(m.id)
    }
}
