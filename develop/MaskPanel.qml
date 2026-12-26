import QtQuick
import Shade
import ShadeDevelop

// Edits for a part of the photo: the masks there are, what the chosen one is made of, and its sliders.
Column {
    id: p
    required property var app
    required property var develop
    readonly property var m: develop.masks.find(q => q.id === develop.mask) || null
    readonly property var kinds: [["subject", "subject", "=subject"], ["sky", "sky", "=sky"], ["background", "background", "selection-background"], ["brush", "brush", "=toolselbrush"],
                                  ["linear", "linear", "gradient"], ["radial", "radial", "circle-dashed"], ["luminanceRange", "luminance", "=tonalrange"], ["colorRange", "color", "eyedropper"]]
    function kindOf(k) { return kinds.find(q => q[0] === k) || [k, k, "selection"] }
    function has(kind) { return m !== null && m.parts.some(q => q.kind === kind) }
    spacing: Theme.s2

    // how the next one joins the chosen mask; "" makes a new one
    property string op: ""                 // ("new": the same, asked for)
    readonly property bool choosing: develop.masks.length === 0 || op.length > 0 || app.making !== null
    function add(kind) {
        const how = op === "new" ? "" : op;
        op = "";
        if (kind === "linear" || kind === "radial") { app.making = { kind: kind, op: how }; return; }       // drawn on the photo
        const what = { kind: kind };
        if (how.length) { what.op = how; what.id = m.id; }
        develop.run(how.length ? "mask.addComponent" : "mask.add", what);
        if (kind === "colorRange") app.pick = "maskColour";
    }

    // ── the masks
    topPadding: Theme.px(3)                 // (the buttons' outline)
    Section {
        visible: p.develop.masks.length > 0
        width: parent.width
        icon: "=quickmask"; text: "masks"
        Button { compact: true; icon: "plus"; text: "new"; checked: p.op === "new"; tip: "new mask"; onClicked: p.op = p.op === "new" ? "" : "new" }
        Button { compact: true; icon: "eye"; text: "overlay"; checked: p.app.maskShown; tip: "mask overlay (O)"; onClicked: p.app.maskOverlay = !p.app.maskShown }
    }
    Column {
        width: parent.width
        spacing: Theme.px(2)
        Repeater {
            model: p.develop.masks
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool on: modelData.id === p.develop.mask
                width: p.width
                height: Theme.px(46)
                radius: Theme.rControl
                color: on ? Theme.selBg : rm.containsMouse ? Theme.inner : "transparent"
                MouseArea {
                    id: rm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: p.develop.run("mask.select", { id: row.modelData.id })
                    onDoubleClicked: { name.text = row.modelData.name; name.visible = true; name.input.forceActiveFocus(); name.input.selectAll() }
                }
                // where it works: white
                Rectangle {
                    id: ic
                    anchors.left: parent.left; anchors.leftMargin: Theme.px(5)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(52); height: Theme.px(36)
                    radius: Theme.px(3)
                    color: "black"
                    clip: true
                    Glimpse { anchors.fill: parent; develop: p.develop; what: "mask:" + row.modelData.id; fillMode: Image.PreserveAspectFit; opacity: row.modelData.visible ? 1 : 0.4 }
                    Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: row.on ? Theme.selOutline : 1; border.color: row.on ? Theme.primary : Theme.line }
                }
                Column {
                    anchors.left: ic.right; anchors.leftMargin: Theme.px(10)
                    anchors.right: acts.left
                    anchors.verticalCenter: parent.verticalCenter
                    Txt {
                        width: parent.width
                        text: row.modelData.name
                        elide: Text.ElideRight
                        font.weight: row.on ? Theme.wStrong : Theme.wBody
                        color: row.modelData.visible ? Theme.textPrimary : Theme.textFaint
                    }
                    Txt {
                        width: parent.width
                        text: row.modelData.parts.length ? Theme.cap(p.kindOf(row.modelData.parts[0].kind)[1]) + (row.modelData.parts.length > 1 ? " + " + (row.modelData.parts.length - 1) : "") : ""
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fsCaption
                        color: Theme.textMuted
                    }
                }
                Row {
                    id: acts
                    anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
                    anchors.verticalCenter: parent.verticalCenter
                    IconButton { compact: true; visible: row.on; icon: "=inverse"; checked: row.modelData.invert; tip: "invert mask"; onClicked: p.develop.run("mask.invert", { id: row.modelData.id }) }
                    IconButton { compact: true; visible: row.on; icon: "copy"; tip: "duplicate mask"; onClicked: p.develop.run("mask.duplicate", { id: row.modelData.id }) }
                    IconButton { compact: true; visible: row.on; icon: "trash"; tip: "delete mask (Delete)"; onClicked: p.develop.run("mask.delete", { id: row.modelData.id }) }
                    IconButton { compact: true; icon: row.modelData.visible ? "eye" : "eye-slash"; tip: row.modelData.visible ? "hide mask" : "show mask"; onClicked: p.develop.run("mask.visible", { id: row.modelData.id, visible: !row.modelData.visible }) }
                }
                Field {
                    id: name
                    visible: false
                    anchors.fill: parent
                    onAccepted: { visible = false; if (text.trim().length) p.develop.run("mask.rename", { id: row.modelData.id, name: text.trim() }) }
                    onEscaped: visible = false
                }
            }
        }
    }

    // ── what the chosen one is made of
    Column {
        visible: p.m !== null
        width: parent.width
        spacing: Theme.px(2)
        Repeater {
            model: p.m && p.m.parts.length > 1 ? p.m.parts : []
            delegate: Item {
                id: part
                required property var modelData
                required property int index
                width: p.width
                height: Theme.px(30)
                Row {
                    anchors.left: parent.left; anchors.leftMargin: Theme.px(24)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s2
                    Icon {
                        name: part.index === 0 ? p.kindOf(part.modelData.kind)[2] : part.modelData.op === "subtract" ? "subtract" : part.modelData.op === "intersect" ? "intersect" : "plus"
                        size: Theme.px(14); color: Theme.textFaint
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt { text: Theme.cap(p.kindOf(part.modelData.kind)[1]); color: Theme.textBody; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
                    anchors.verticalCenter: parent.verticalCenter
                    IconButton { compact: true; icon: "=inverse"; checked: part.modelData.invert; tip: "invert part"; onClicked: p.develop.run("mask.component", { id: p.m.id, component: part.index, action: "invert" }) }
                    IconButton { compact: true; icon: "x"; tip: "delete part"; onClicked: p.develop.run("mask.component", { id: p.m.id, component: part.index, action: "delete" }) }
                }
            }
        }
        Row {
            topPadding: Theme.px(4)
            spacing: Theme.px(6)
            Button { compact: true; icon: "plus"; text: "add"; checked: p.op === "add"; onClicked: p.op = p.op === "add" ? "" : "add" }
            Button { compact: true; icon: "subtract"; text: "subtract"; checked: p.op === "subtract"; onClicked: p.op = p.op === "subtract" ? "" : "subtract" }
            Button { compact: true; icon: "intersect"; text: "intersect"; checked: p.op === "intersect"; onClicked: p.op = p.op === "intersect" ? "" : "intersect" }
        }
    }

    // ── what kind: for the first one, a new one, or a part to join
    Section {
        visible: p.choosing
        width: parent.width
        icon: "selection"; text: p.op === "add" ? "add to mask" : p.op === "subtract" ? "subtract from mask" : p.op === "intersect" ? "intersect with mask" : "new mask"
        IconButton { compact: true; visible: p.op.length > 0 || p.app.making !== null; icon: "x"; tip: "cancel"; onClicked: { p.op = ""; p.app.making = null } }
    }
    Grid {
        visible: p.choosing
        width: parent.width
        columns: 4
        spacing: Theme.px(6)
        Repeater {
            model: p.kinds
            delegate: Rectangle {
                id: tile
                required property var modelData
                readonly property bool on: p.app.making !== null && p.app.making.kind === modelData[0]
                width: (p.width - Theme.px(18)) / 4
                height: Theme.px(56)
                radius: Theme.rControl
                color: tm.containsMouse ? Theme.hoverBg : Theme.inner
                border.width: on || tm.activeFocus ? Theme.selOutline : 0
                border.color: Theme.primary
                Column {
                    anchors.centerIn: parent
                    spacing: Theme.px(4)
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: tile.modelData[2]; size: Theme.px(17); color: tile.on ? Theme.primary : Theme.textPrimary }
                    Txt { anchors.horizontalCenter: parent.horizontalCenter; text: Theme.cap(tile.modelData[1]); font.pixelSize: Theme.fsCaption; color: Theme.textMuted
                          width: Math.min(implicitWidth, tile.width - Theme.px(4)); elide: Text.ElideRight }
                }
                MouseArea {
                    id: tm
                    anchors.fill: parent
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: p.add(tile.modelData[0])
                    Keys.onReturnPressed: p.add(tile.modelData[0])
                }
            }
        }
    }
    Txt {
        x: Theme.px(6); width: parent.width - x
        visible: text.length > 0
        wrapMode: Text.WordWrap
        color: Theme.textMuted
        text: p.app.making ? (p.app.making.kind === "linear" ? "Drag across the photo. The effect is full at the start and fades out toward the end." : "Drag from the center outward.")
              : p.app.pick === "maskColour" ? "Click a color in the photo. Shift-click to add more."
              : !p.develop.masks.length ? "A mask limits edits to part of the photo." : ""
    }

    // ── its shape
    component M: Adjust { width: p.width; develop: p.develop; group: "mask"; hue: p.develop.now["mask.color_hue"] || 0 }
    Column {
        visible: p.has("brush")
        width: parent.width
        Section {
            width: parent.width
            icon: "paint-brush"; text: "brush"
            Button { compact: true; icon: "eraser"; text: "erase"; checked: p.app.brush.erase; tip: "hold Alt while painting to erase"; onClicked: p.app.setBrush("erase", !p.app.brush.erase) }
        }
        Item { width: 1; height: Theme.s1 }
        Repeater {
            model: [["size", 2, 300, 50], ["feather", 0, 100, 50], ["flow", 1, 100, 100], ["density", 1, 100, 100]]
            delegate: Knob {
                required property var modelData
                readonly property real k: modelData[0] === "size" ? 1000 : 1
                width: p.width
                name: modelData[0]; from: modelData[1]; to: modelData[2]; rest: modelData[3]
                value: p.app.brush[modelData[0]] * k
                onChanged: (v) => p.app.setBrush(modelData[0], v / k)
            }
        }
        SwitchRow { width: p.width; name: "auto mask"; on: p.app.brush.autoMask; onToggled: (v) => p.app.setBrush("autoMask", v) }
    }
    Column {
        visible: p.m !== null
        width: parent.width
        M { visible: p.has("radial"); control: "shape.feather"; name: "feather"; from: 0; rest: 50 }
        M { visible: p.has("luminanceRange"); control: "shape.lo"; name: "minimum"; from: 0; rest: 0 }
        M { visible: p.has("luminanceRange"); control: "shape.hi"; name: "maximum"; from: 0; rest: 100 }
        M { visible: p.has("colorRange"); control: "shape.range"; name: "tolerance"; from: 0; rest: 50 }
        M { visible: p.has("subject") || p.has("sky") || p.has("background"); control: "mask.refine"; name: "refine edge"; from: 0; rest: 0 }
        M { control: "mask.amount"; name: "amount"; from: 0; to: 200; rest: 100; unit: " %" }
        Button {
            visible: p.has("colorRange")
            compact: true; icon: "eyedropper"; text: "pick color"; checked: p.app.pick === "maskColour"
            onClicked: p.app.pick = checked ? "" : "maskColour"
        }
    }

    // ── its edits
    component F: Fold { width: p.width; develop: p.develop }
    Column {
        visible: p.m !== null
        width: parent.width
        F {
            key: "mask-light"; icon: "sun"; text: "light"; startOpen: true
            body: Column {
                M { control: "mask.exposure"; name: "exposure"; from: -4; to: 4; step: 0.05; decimals: 2 }
                Repeater { model: ["contrast", "highlights", "shadows", "whites", "blacks"]; delegate: M { required property string modelData; control: "mask." + modelData; name: modelData } }
            }
        }
        F {
            key: "mask-colour"; icon: "palette"; text: "color"; startOpen: true
            body: Column {
                Repeater { model: [["temp", "temperature"], ["tint", "tint"], ["hue", "hue"], ["saturation", "saturation"]]
                           delegate: M { required property var modelData; control: "mask." + modelData[0]; name: modelData[1] } }
                M { control: "mask.color_sat"; name: "colorize"; from: 0; rest: 0 }
                M { control: "mask.color_hue"; name: "colorize hue"; from: 0; to: 360; rest: 0; unit: "°"; visible: p.develop.now["mask.color_sat"] > 0 }
            }
        }
        F {
            key: "mask-detail"; icon: "sparkle"; text: "presence & detail"
            body: Column {
                Repeater { model: [["texture", "texture"], ["clarity", "clarity"], ["dehaze", "dehaze"], ["sharpness", "sharpness"], ["noise", "noise"], ["moire", "Moiré"], ["defringe", "defringe"]]
                           delegate: M { required property var modelData; control: "mask." + modelData[0]; name: modelData[1] } }
                M { control: "mask.lens_blur"; name: "lens blur"; from: 0; rest: 0 }
            }
        }
    }
}
