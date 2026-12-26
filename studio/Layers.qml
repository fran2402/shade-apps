import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The stack, the topmost first: pixels, shapes, adjustments and groups in one list, laid out as in
// Photoshop: blending and locks above, the actions below. The shapes of the
// vector layer in hand stand under it. Drag to reorder; Shift or Ctrl chooses several.
Item {
    id: l
    required property var app
    readonly property var chosen: app.layer
    // only those whose name has the words in it, or that are of one kind
    property bool finding: false
    property string words: ""
    property string only: ""
    readonly property bool sifted: finding && (words.length > 0 || only.length > 0)
    readonly property var kinds: [["pixels", "Pixel Layers", "image"], ["vector", "Vector Layers", "bezier-curve"], ["smart", "Smart Objects", "cube"], ["adjustment", "Adjustments", "circle-half-tilt"], ["group", "Groups", "folder"], ["marked", "Labeled", "tag"], ["hidden", "Hidden", "eye-slash"]]
    function fits(x) { return (!words.length || String(x.name).toLowerCase().indexOf(words.toLowerCase()) >= 0) && (!only.length || (only === "hidden" ? x.visible === false : only === "marked" ? !!x.label && x.label !== "none" : x.kind === only)) }
    readonly property var rows: {
        const out = [];
        if (sifted) return app.layers.filter(fits);
        for (const x of app.layers) {
            out.push(x);
            if (x.active && x.kind === "vector" && l.shapesOpen) for (const o of app.objects) out.push({ object: o, id: o.id, deep: x.deep + 1 + o.deep, name: String(o.name).replace(/[<>]/g, ""), kind: "object", on: o.on, visible: o.visible });
        }
        return out;
    }
    property bool shapesOpen: true
    readonly property var marks: app.marks
    readonly property var blends: app.blendModes

    Item {
        id: head
        x: Theme.s3; y: Theme.s2; width: parent.width - 2 * Theme.s3; height: Theme.px(28) * 2 + Theme.px(6)
        enabled: l.chosen !== null
        opacity: enabled ? 1 : 0.4
        Drop {
            id: blending
            anchors.verticalCenter: undefined
            width: parent.width - op.width - Theme.px(10); implicitHeight: Theme.px(28); implicitWidth: 0
            searchable: false
            options: l.chosen && l.chosen.kind === "group" ? ["Pass Through"].concat(l.blends) : l.blends
            current: l.chosen ? l.chosen.blend : ""
            Accessible.name: "Blending mode"
            onPicked: (i, v) => l.app.run("layer.setProps", { blend: v })
        }
        BarValue { id: op; anchors.right: parent.right; name: "Opacity"; unit: "%"; boxW: Theme.px(46); value: l.chosen ? l.chosen.opacity : 100; onMoved: (v, last) => l.app.live("layer.setProps", { opacity: v / 100 }, last) }
        Row {
            y: Theme.px(34)
            height: Theme.px(28)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Lock"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; rightPadding: Theme.px(4) }
            Repeater {
                model: [["transparency", "checkerboard", "Lock Transparent Pixels"], ["pixels", "paint-brush", "Lock Image Pixels"], ["position", "arrows-out-cardinal", "Lock Position"]]
                delegate: SmallButton { required property var modelData; anchors.verticalCenter: parent.verticalCenter; icon: modelData[1]; tip: modelData[2]; on: !!l.chosen && (l.chosen.locks || {})[modelData[0]] === true; onClicked: l.app.run("layer.setProps", { locks: { [modelData[0]]: !on } }) }
            }
            SmallButton { anchors.verticalCenter: parent.verticalCenter; icon: "lock-simple"; tip: "Lock All"; on: !!l.chosen && l.chosen.locked === true; onClicked: l.app.run("layer.setProps", { layer: l.chosen.id, locked: !on }) }
        }
        BarValue { anchors.right: parent.right; y: Theme.px(34); name: "Fill"; unit: "%"; boxW: Theme.px(46); value: l.chosen && l.chosen.fill !== undefined ? l.chosen.fill : 100; onMoved: (v, last) => l.app.live("layer.setProps", { fill: v / 100 }, last) }
    }
    Item {
        id: foot
        anchors.bottom: parent.bottom
        width: parent.width; height: Theme.px(34)
        Rectangle { width: parent.width; height: 1; color: Theme.line }
        Row {
            anchors.centerIn: parent
            spacing: Theme.px(6)
            SmallButton { icon: "=filterlayers"; tip: "Filter Layers"; on: l.finding; onClicked: { l.finding = !l.finding; if (!l.finding) l.app.back(true) } }
            SmallButton { id: fxs; icon: "=addlayerstyle"; tip: "Add Layer Style"; enabled: l.chosen !== null; onClicked: l.app.offerStyles(fxs) }
            SmallButton { icon: l.chosen && l.chosen.mask ? "=releaseopacitymask" : "=addlayermask"; tip: l.chosen && l.chosen.mask ? "Delete Layer Mask" : l.app.picked ? "Add Mask from Selection" : "Add Layer Mask"; enabled: l.chosen !== null; onClicked: l.app.toggleMask() }
            SmallButton { id: fills; icon: "=newfilloradjustmentlayer"; tip: "New Fill or Adjustment Layer"; onClicked: l.app.offerFills(fills) }
            SmallButton { icon: "=newgroup"; tip: "New Group (Ctrl+G)"; enabled: l.chosen !== null; onClicked: l.app.group() }
            SmallButton { icon: "=newvectorlayer"; tip: "New Vector Layer"; onClicked: l.app.ask("fresh") }
            SmallButton { icon: "=newlayer"; tip: "New Layer (Ctrl+Shift+N)"; onClicked: l.app.run("layer.new.layer") }
            SmallButton { icon: "trash"; tip: "Delete Layer (Delete)"; enabled: l.chosen !== null; onClicked: l.app.run("layer.delete") }
        }
    }
    Loader {
        id: seek
        active: l.finding
        anchors.top: head.bottom; anchors.topMargin: Theme.s2
        x: Theme.s3; width: parent.width - 2 * Theme.s3
        sourceComponent: Column {
            spacing: Theme.px(4)
            Field { width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Layer name"; Accessible.name: "Filter layers by name"; text: l.words; Component.onCompleted: input.forceActiveFocus(); input.onTextEdited: l.words = text.trim(); onEscaped: { l.finding = false; l.words = l.only = ""; l.app.back(true) } }
            Choices { flat: true; columns: 7; model: l.kinds.map(k => ({ icon: k[2], tip: "Show " + k[1], id: k[0], on: l.only === k[0] })); onPicked: (i, m) => l.only = l.only === m.id ? "" : m.id }
        }
    }
    ListView {
        id: list
        anchors.top: seek.active ? seek.bottom : head.bottom; anchors.bottom: foot.top
        anchors.topMargin: Theme.s2
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: Theme.px(6); anchors.rightMargin: Theme.px(6)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        model: l.rows.length
        SmoothScroll { flickable: list }
        // the chosen layer is in sight, however it was chosen
        readonly property int chosenId: l.chosen ? l.chosen.id : -1
        onChosenIdChanged: Qt.callLater(() => { const i = l.rows.findIndex(r => r.id === chosenId && r.kind !== "object"); if (i >= 0) positionViewAtIndex(i, ListView.Contain) })
        C.ScrollBar.vertical: Scroll {}
        // where what is dragged would go: [row, above | below | into]
        property int dragged: -1
        property var to: null
        function aim(y) {
            const at = Math.max(0, Math.min(contentHeight - 1, y + contentY)), i = indexAt(1, at), r = l.rows[i], it = itemAtIndex(i);
            if (!r || !it || i === dragged || r.kind === "object") { to = null; return }
            const f = (at - it.y) / it.height, last = i === count - 1 && r.locked;     // (nothing goes under the background)
            to = [i, r.kind === "group" && f > 0.28 && f < 0.72 ? "into" : f < 0.5 || last ? "above" : "below"];
        }
        function drop() {
            const from = l.rows[dragged], t = to ? l.rows[to[0]] : null;
            if (from && t) l.app.run("layer.moveTo", from.on ? { layers: l.rows.filter(r => r.on && r.kind !== "object").map(r => r.id), target: t.id, position: to[1] } : { layer: from.id, target: t.id, position: to[1] });
            dragged = -1; to = null;
        }
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var m: l.rows[index] || ({ kind: "", name: "", deep: 0 })
            readonly property bool object: m.kind === "object"
            readonly property bool drawn: m.kind === "pixels" || m.kind === "vector" || m.kind === "smart" || m.kind === "text" || m.kind === "shape" || m.kind === "fill"
            readonly property bool hovered: hover.hovered
            property bool naming: false
            width: list.width
            height: Theme.px(object ? 28 : 36)
            radius: Theme.rControl
            color: m.active || (object && m.on) ? Theme.selBg : m.on ? Theme.inner : hovered ? Theme.inner : "transparent"
            opacity: list.dragged === index ? 0.5 : 1
            Accessible.role: Accessible.ListItem
            Accessible.name: m.name + ", " + m.kind
            Accessible.selected: m.on === true
            HoverHandler { id: hover }
            Rectangle { visible: !!row.m.label; anchors.right: parent.right; y: Theme.px(6); width: Theme.px(3); height: parent.height - 2 * y; radius: width / 2; color: l.marks[row.m.label] || "transparent" }
            Rectangle { visible: list.to !== null && list.to[0] === row.index; x: list.to && list.to[1] === "into" ? 0 : what.x; width: parent.width - x; y: !list.to || list.to[1] !== "below" ? 0 : parent.height - height; height: list.to && list.to[1] === "into" ? parent.height : Theme.px(2)
                        color: list.to && list.to[1] === "into" ? "transparent" : Theme.primary; border.width: list.to && list.to[1] === "into" ? Theme.selOutline : 0; border.color: Theme.primary; radius: Theme.rControl }
            MouseArea {
                id: press
                anchors.fill: parent
                enabled: !row.naming
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                preventStealing: true
                property real from
                onPressed: (e) => from = e.y
                onPositionChanged: (e) => {
                    if (list.dragged < 0 && !row.object && !l.sifted && (pressedButtons & Qt.LeftButton) && Math.abs(e.y - from) > Theme.px(6)) list.dragged = row.index;
                    if (list.dragged >= 0) list.aim(mapToItem(list, 0, e.y).y);
                }
                onReleased: if (list.dragged >= 0) list.drop()
                onCanceled: { list.dragged = -1; list.to = null }
                onClicked: (e) => {
                    const more = !!(e.modifiers & (Qt.ShiftModifier | Qt.ControlModifier));
                    if (e.button === Qt.RightButton && !row.object && !row.m.on) l.app.ask("choose", { id: row.m.id });
                    else if (e.button === Qt.LeftButton) l.app.ask(row.object ? "object" : "choose", { id: row.m.id, more: more });
                    if (e.button === Qt.RightButton && !row.object) l.app.layerMenu(row, e.x, e.y, row.m, () => row.naming = true);
                }
                onDoubleClicked: if (!row.object) row.naming = true
            }
            KeyTarget { onGo: l.app.ask(row.object ? "object" : "choose", { id: row.m.id }) }
            SmallButton { visible: !row.object; x: Theme.px(3); anchors.verticalCenter: parent.verticalCenter; opacity: row.m.visible === false && !row.hovered && !activeFocus ? 0.45 : 1; icon: row.m.visible === false ? "eye-slash" : "eye"; tip: row.m.visible === false ? "Show Layer" : "Hide Layer"; onClicked: l.app.run("layer.setProps", { layer: row.m.id, visible: row.m.visible === false }) }
            Item {
                id: what
                x: Theme.px(30) + row.m.deep * Theme.px(14)
                width: Theme.px(row.object ? 18 : 28); height: parent.height
                Rectangle {
                    visible: row.drawn
                    anchors.centerIn: parent
                    width: Theme.px(28); height: width
                    radius: Theme.px(3)
                    color: Qt.rgba(1, 1, 1, 0.14)
                    border.width: row.m.active && l.chosen && !l.chosen.maskAimed && row.m.mask ? Theme.selOutline : 1
                    border.color: row.m.active && l.chosen && !l.chosen.maskAimed && row.m.mask ? Theme.primary : Theme.hair
                    Loader {
                        anchors.fill: parent; anchors.margins: Theme.px(2)
                        active: row.drawn
                        sourceComponent: Shot { office: l.app.engine; key: "thumb:" + row.m.id; arg: ({ id: row.m.id, size: Math.round(Theme.px(24) * Screen.devicePixelRatio) }) }
                    }
                }
                Icon {
                    visible: !row.drawn
                    anchors.centerIn: parent
                    name: row.m.kind === "group" ? (row.m.open ? "folder-open" : "folder") : row.object ? (row.m.object.group ? "=group" : "shapes") : row.m.kind === "adjustment" ? "=paneladjustments" : "=panelfilters"
                    size: Theme.px(row.object ? 13 : 17)
                    color: row.m.kind === "adjustment" || row.m.on ? Theme.primary : Theme.textMuted
                }
                MouseArea { anchors.fill: parent; enabled: row.m.kind === "group" || row.m.mask === true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (row.m.kind === "group") l.app.ask("fold", { id: row.m.id }); else { l.app.ask("choose", { id: row.m.id }); l.app.ask("mask", { on: false }) } }
            }
            Rectangle {
                id: mask
                visible: row.m.mask === true
                readonly property bool aimed: row.m.active === true && l.chosen !== null && l.chosen.maskAimed === true
                x: what.x + what.width + Theme.px(4); anchors.verticalCenter: parent.verticalCenter
                width: visible ? Theme.px(28) : 0; height: Theme.px(28)
                radius: Theme.px(3)
                color: "black"
                border.width: aimed ? Theme.selOutline : 1; border.color: aimed ? Theme.primary : Theme.hair
                Loader { anchors.fill: parent; anchors.margins: Theme.px(2); active: mask.visible; sourceComponent: Shot { office: l.app.engine; key: "thumb:mask" + row.m.id; arg: ({ id: row.m.id, mask: true, size: Math.round(Theme.px(24) * Screen.devicePixelRatio) }) } }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { l.app.ask("choose", { id: row.m.id }); l.app.ask("mask", { on: true }) } }
                Tip { target: ma; text: "Layer mask: paint black to hide, white to reveal" }
            }
            Txt {
                visible: !row.naming
                x: mask.visible ? mask.x + mask.width + Theme.s2 : what.x + what.width + Theme.s2
                width: marks.x - x - Theme.px(4)
                anchors.verticalCenter: parent.verticalCenter
                text: row.m.name; textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.m.visible === false ? Theme.textFaint : row.m.active || row.m.on ? Theme.textPrimary : Theme.textBody
                font.pixelSize: Theme.fsSmall
                font.weight: row.m.active ? Theme.wStrong : Theme.wBody
            }
            Loader {
                active: row.naming
                x: what.x + what.width + Theme.px(4); width: parent.width - x - Theme.px(4)
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: Field {
                    id: f
                    implicitHeight: Theme.px(28)
                    Accessible.name: "Name of the layer"
                    Component.onCompleted: { text = row.m.name; input.forceActiveFocus(); input.selectAll() }
                    function done(take) { if (!row.naming) return; const t = text.trim(); row.naming = false; if (take && t.length && t !== row.m.name) l.app.run("layer.setProps", { layer: row.m.id, name: t }); l.app.back(true) }
                    onAccepted: done(true)
                    onEscaped: done(false)
                    Connections { target: f.input; function onActiveFocusChanged() { if (!f.input.activeFocus) Qt.callLater(f.done, true) } }
                }
            }
            Row {
                id: marks
                visible: !row.naming
                anchors.right: parent.right; anchors.rightMargin: Theme.px(2)
                anchors.verticalCenter: parent.verticalCenter
                Icon { visible: row.m.linked === true; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(18); name: "link"; size: Theme.px(12); color: Theme.textFaint }
                Icon { visible: row.m.clipped === true; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(18); name: "arrow-elbow-left"; rotation: -90; size: Theme.px(12); color: Theme.textFaint }
                Icon { visible: (row.m.effects || 0) > 0; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(18); name: "sparkle"; size: Theme.px(12); color: Theme.textFaint }
                SmallButton { visible: row.m.active === true && row.m.kind === "vector" && l.app.objects.length > 0; icon: l.shapesOpen ? "caret-down" : "caret-right"; tip: l.shapesOpen ? "Collapse Objects" : "Show Objects"; onClicked: l.shapesOpen = !l.shapesOpen }
                SmallButton { visible: !row.object && row.m.locked === true; icon: "lock-simple"; tip: "Unlock"; onClicked: l.app.run("layer.setProps", { layer: row.m.id, locked: false }) }
            }
        }
    }
    Txt { visible: !l.rows.length; anchors.centerIn: list; text: l.sifted ? "No matching layers" : "No layers"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
}
