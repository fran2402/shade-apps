import QtQuick
import Shade
import ShadeDevelop

// Crop, straighten, turn, flip and transform. The frame itself is on the photo (CropOverlay).
Column {
    id: p
    required property var app
    required property var develop
    readonly property var c: develop.crop
    readonly property var o: develop.options
    component A: Adjust { width: p.width; develop: p.develop }
    readonly property var shapes: [["free", "free"], ["original", "original"], ["1x1", "1 : 1"], ["4x5", "4 : 5"], ["5x7", "5 : 7"], ["2x3", "2 : 3"], ["4x3", "4 : 3"], ["16x9", "16 : 9"], ["16x10", "16 : 10"]]
    // the frame's own shape, whichever way up
    readonly property string shape: {
        if (!c.locked || !c.aspect) return "free";
        const same = (a, b) => Math.abs(a / b - 1) < 0.004;
        const r = c.aspect[0] / c.aspect[1], o = c.width / c.height;
        for (const s of shapes.slice(2)) { const [a, b] = s[0].split("x").map(Number); if (same(r, a / b) || same(r, b / a)) return s[0]; }
        return same(r, o) || same(r, 1 / o) ? "original" : "";
    }
    spacing: Theme.s2

    Section {
        width: parent.width
        icon: "crop"; text: "crop"
        IconButton { compact: true; visible: p.c.touched === true; icon: "arrow-counter-clockwise"; tip: "reset crop"; onClicked: p.develop.run("crop.reset") }
    }
    Flow {
        width: parent.width
        spacing: Theme.px(6)
        Repeater {
            model: p.shapes
            delegate: Button {
                required property var modelData
                compact: true
                text: modelData[1]
                checked: p.shape === modelData[0]
                onClicked: p.develop.run("crop.aspect", { aspect: modelData[0] })
            }
        }
        Button { compact: true; icon: "arrow-clockwise"; text: "rotate crop"; tip: "swap width and height (X)"; onClicked: p.develop.run("crop.rotateAspect") }
    }
    Txt {
        x: Theme.px(6)
        readonly property var r: p.c.rect || [0, 0, 1, 1]
        text: Math.round((r[2] - r[0]) * (p.c.width || 0)) + " × " + Math.round((r[3] - r[1]) * (p.c.height || 0)) + " px"
        color: Theme.textFaint; font.pixelSize: Theme.fsSmall
    }

    Item { width: 1; height: Theme.s1 }
    Section {
        width: parent.width
        icon: "=straighten"; text: "straighten"
        Button { compact: true; icon: "magic-wand"; text: "auto"; tip: "level the horizon"; onClicked: p.develop.run("crop.autoStraighten") }
    }
    Knob {
        width: parent.width
        name: "angle"
        from: -45; to: 45; step: 0.1; decimals: 1; unit: "°"
        value: p.c.angle || 0
        property var start
        onBegan: { start = { rect: p.c.rect, angle: p.c.angle || 0 }; p.app.turning = true; p.develop.begin("Straighten") }
        onChanged: (v) => p.develop.run("crop.straighten", { angle: v, from: start })
        onEnded: { p.app.turning = false; p.develop.end() }
    }

    Item { width: 1; height: Theme.s1 }
    Section { width: parent.width; icon: "arrow-clockwise"; text: "rotate & flip" }
    Row {
        spacing: Theme.px(6)
        IconButton { icon: "arrow-counter-clockwise"; tip: "rotate left (Ctrl+[)"; onClicked: p.develop.run("photo.rotateLeft") }
        IconButton { icon: "arrow-clockwise"; tip: "rotate right (Ctrl+])"; onClicked: p.develop.run("photo.rotateRight") }
        IconButton { icon: "flip-horizontal"; tip: "flip horizontal"; onClicked: p.develop.run("photo.flipHorizontal") }
        IconButton { icon: "flip-vertical"; tip: "flip vertical"; onClicked: p.develop.run("photo.flipVertical") }
    }
    Item { width: 1; height: Theme.s1 }
    Section {
        id: tf
        readonly property var modes: ["off", "auto", "level", "vertical", "full"]
        readonly property bool off: (p.o.off || []).indexOf("geometry") >= 0
        readonly property bool changed: p.develop.touched.geometry === true || (p.o.upright !== undefined && p.o.upright !== "off")
        width: parent.width
        icon: "=perspectivewarp"; text: "transform"
        iconColor: off ? Theme.textFaint : Theme.primary
        IconButton { compact: true; visible: tf.changed; icon: "arrow-counter-clockwise"; tip: "reset"; onClicked: p.develop.run("develop.resetSection", { section: "geometry" }) }
        IconButton { compact: true; visible: tf.changed || tf.off; icon: tf.off ? "eye-slash" : "eye"; tip: tf.off ? "turn on" : "turn off"; onClicked: p.develop.run("develop.sectionEnabled", { section: "geometry", enabled: tf.off }) }
    }
    Seg {
        id: up
        width: parent.width
        height: Theme.controlSm
        fill: true
        opacity: tf.off ? 0.5 : 1
        model: tf.modes.map(m => ({ text: m }))
        onActivated: (i) => p.develop.run("geometry.upright", { mode: tf.modes[i] })
        Binding { target: up; property: "currentIndex"; value: Math.max(0, tf.modes.indexOf(p.o.upright)) }
    }
    Column {
        width: parent.width
        opacity: tf.off ? 0.5 : 1
        A { control: "geometry.vertical"; name: "vertical" }
        A { control: "geometry.horizontal"; name: "horizontal" }
        A { control: "geometry.rotate"; name: "rotate" }
        A { control: "geometry.aspect"; name: "aspect" }
        A { control: "geometry.scale"; name: "scale" }
        A { control: "geometry.offsetX"; name: "x offset" }
        A { control: "geometry.offsetY"; name: "y offset" }
        SwitchRow { width: parent.width; name: "constrain crop"; on: p.o.constrain === true; onToggled: (v) => p.develop.run("geometry.constrainCrop", { enabled: v }) }
    }
    Item { width: 1; height: Theme.s1 }
    Note { x: Theme.px(6); text: "Drag outside the frame to rotate. Hold Shift to keep the aspect ratio." }
}
