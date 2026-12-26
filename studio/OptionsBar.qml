import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The options bar, under the window's title: what the tool in hand can be set to, and what is done
// most with what is chosen. What does not fit is behind the button at its end.
Item {
    id: o
    required property var app
    readonly property string tool: app.tool
    readonly property var t: Tools.all[tool] || ({ text: "", icon: "cursor" })
    readonly property var art: app.art
    readonly property bool some: art.count > 0 && (tool === "move" || t.art === true)
    readonly property bool picks: ["rect", "oval", "row", "column", "lasso", "poly", "magnet", "object", "quick", "selbrush", "wand"].indexOf(tool) >= 0
    readonly property bool draws: t.art === true || tool === "move" && (some || app.drawing)
    readonly property bool writes: ["text", "areatext", "pathtext", "uptext"].indexOf(tool) >= 0 || some && !!art.text
    // (a chosen rectangle, polygon or star has its own numbers in Properties)
    readonly property var set: some && ["rectangle", "polygon", "star"].indexOf(tool) >= 0 ? [] : t.set || []
    readonly property var values: app.options
    readonly property var full: set.concat(t.more || [])
    height: Theme.px(40)
    Quicks { id: quicks; app: o.app; wanted: o.visible }
    // what the Magic Wand for objects goes by
    property var wand: ({})
    onToolChanged: if (tool === "pickalike") app.engine.ask("peek", { id: "magicWand.options" }, (v, e) => { if (!e.length) o.wand = v })
    function setWand(p) { app.vec("magicWand.set", p, (v) => o.wand = v) }
    // the styles of the font in hand
    property var styles: []
    readonly property string face: writes && art.text ? String(art.text.font_family || "") : ""
    onFaceChanged: { const f = face; if (!f.length) styles = []; else app.engine.ask("peek", { id: "text.fontList", params: { family: f, style: String(art.text.font_style || "Regular") } }, (v, e) => { if (f === o.face) o.styles = e.length ? [] : v.styles || [] }) }
    function put(k, v) { app.engine.ask("opt", { key: k, value: v }) }

    component Gap: Rectangle { width: 1; height: Theme.px(28); color: "transparent"; Rectangle { width: 1; height: Theme.px(18); anchors.centerIn: parent; color: Theme.line } }
    component Act: SmallButton { width: Theme.px(28); height: Theme.px(28) }
    component Pick: Row {
        property string name
        property alias options: d.options
        property alias current: d.current
        property alias searchable: d.searchable
        property real boxW: Theme.px(120)
        signal picked(int index, var value)
        height: Theme.px(28)
        spacing: Theme.px(6)
        Txt { visible: text.length > 0; anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(parent.name); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Drop { id: d; width: parent.boxW; implicitWidth: 0; implicitHeight: Theme.px(28); onPicked: (i, v) => parent.picked(i, v) }
    }
    component Check: Item {
        id: ck
        property string name
        property bool on: false
        signal toggled(bool on)
        width: ckRow.width; height: Theme.px(28)
        Accessible.role: Accessible.CheckBox
        Accessible.name: name
        Accessible.checked: on
        Row {
            id: ckRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(6)
            Rectangle {
                width: Theme.px(15); height: width; radius: Theme.px(3)
                anchors.verticalCenter: parent.verticalCenter
                color: ck.on ? Theme.primary : Qt.rgba(0, 0, 0, 0.22)
                border.width: ck.on ? 0 : 1; border.color: cka.containsMouse ? Theme.textFaint : Theme.line
                Icon { visible: ck.on; anchors.centerIn: parent; name: "check"; size: Theme.px(11); color: Theme.primaryInk }
            }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(ck.name); font.pixelSize: Theme.fsSmall; color: Theme.textBody }
        }
        MouseArea { id: cka; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ck.toggled(!ck.on) }
        KeyTarget { onGo: ck.toggled(!ck.on) }
    }

    Icon { id: face; x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; name: o.t.icon; size: Theme.px(18); color: Theme.primary }
    // (what has no room wraps into a line that is not seen)
    Flow {
        id: line
        anchors.left: face.right; anchors.leftMargin: Theme.s3
        anchors.right: ends.left; anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.px(28)
        clip: true
        spacing: Theme.px(10)
        readonly property bool over: childrenRect.height > height + 1

        // ── a brush tip
        Rectangle {
            id: tipBtn
            visible: o.t.tips === true
            width: Theme.px(108); height: Theme.px(28)
            radius: Theme.rControl
            color: ta.containsMouse || brushes.visible ? Theme.hoverBg : Theme.inner
            Accessible.role: Accessible.Button
            Accessible.name: "Brush Presets"
            Shot { anchors.fill: parent; anchors.margins: Theme.px(3); anchors.rightMargin: Theme.px(20); visible: !!o.values.preset; office: o.app.engine; key: visible ? "tip:" + o.values.preset + Theme.textPrimary : ""; arg: ({ color: String(Theme.textPrimary), name: o.values.preset || "", w: Math.round(width * 1.5), h: Math.round(height * 1.5) }) }
            Txt { visible: !o.values.preset; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; text: Number(o.values.hardness) > 50 ? "Hard Round" : "Soft Round"; font.pixelSize: Theme.fsSmall }
            Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(5); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(11); color: Theme.textMuted }
            MouseArea { id: ta; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: brushes.open() }
            KeyTarget { onGo: brushes.open() }
            Tip { target: ta; text: brushes.visible ? "" : "Brush Presets" }
            Popup { id: brushes; y: tipBtn.height + Theme.px(8); width: Theme.px(320); padding: Theme.s3; onClosed: o.app.back(true); contentItem: Tips { app: o.app } }
        }

        // ── selections: what a new one does with the one there is
        Row {
            visible: o.picks
            Repeater {
                model: [["", "selection", "New Selection"], ["add", "unite", "Add to Selection (Shift)"], ["subtract", "subtract", "Subtract from Selection (Alt)"], ["intersect", "intersect", "Intersect with Selection (Shift and Alt)"]]
                delegate: Act { required property var modelData; icon: modelData[1]; tip: modelData[2]; on: o.app.picking === modelData[0]; onClicked: o.app.picking = modelData[0] }
            }
        }

        Act { visible: o.picks || o.app.doc.masking === true; icon: "=quickmask"; tip: "Quick Mask (Shift+Q)\nPaint the selection: black adds to the mask, white selects"; on: o.app.doc.masking === true; onClicked: o.app.quickMask() }
        Repeater {
            model: o.tool === "pickalike" ? [["fillColor", "Fill Color"], ["strokeColor", "Stroke Color"], ["strokeWeight", "Stroke Weight"], ["opacity", "Opacity"], ["blendingMode", "Blending Mode"]] : []
            delegate: Check { required property var modelData; name: modelData[1]; on: o.wand[modelData[0]] === true; onToggled: (v) => o.setWand({ [modelData[0]]: v }) }
        }
        BarValue { visible: o.tool === "pickalike"; name: "Tolerance"; from: 0; to: 255; value: Number(o.wand.fillTolerance) || 0; onMoved: (v, last) => { if (last) o.setWand({ fillTolerance: v, strokeTolerance: v }) } }

        // ── crop
        Pick {
            readonly property var kinds: [["Unconstrained", 0], ["Original Ratio", o.app.doc.w / Math.max(1, o.app.doc.h)], ["1 : 1 (Square)", 1], ["4 : 5", 4 / 5], ["5 : 7", 5 / 7], ["2 : 3", 2 / 3], ["3 : 2", 3 / 2], ["4 : 3", 4 / 3], ["16 : 9", 16 / 9], ["9 : 16", 9 / 16]]
            visible: o.tool === "crop"
            name: "Ratio"
            searchable: false
            options: kinds.map(k => k[0])
            current: { const k = kinds.find(k => Math.abs(o.app.cropRatio - k[1]) < 1e-6); return k ? k[0] : "Custom" }
            onPicked: (i) => o.app.setCropRatio(kinds[i][1])
        }
        Repeater {
            model: o.tool === "crop" ? 2 : 0
            delegate: BarValue {
                required property int index
                name: index ? "H" : "W"; from: 1; to: 30000; boxW: Theme.px(64)
                value: Math.round(index ? o.app.crop.h : o.app.crop.w)
                onMoved: (v) => { const r = o.app.crop; o.app.cropRatio = 0; o.app.setCrop({ x: r.x, y: r.y, w: index ? r.w : v, h: index ? v : r.h }) }
            }
        }
        Button { visible: o.tool === "crop"; compact: true; text: "Cancel"; tip: "Esc"; onClicked: o.app.setTool("move") }
        Button { visible: o.tool === "crop"; compact: true; kind: "primary"; icon: "check"; text: "Commit Crop"; tip: "Enter"; onClicked: o.app.keepCrop() }

        // ── artboards
        Row {
            visible: o.tool === "board"
            spacing: Theme.px(8)
            readonly property var m: (o.app.doc.boards || []).find(b => b.id === o.app.doc.board) || null
            id: bd
            Txt { visible: !bd.m; anchors.verticalCenter: parent.verticalCenter; text: (o.app.doc.boards || []).length ? "No artboard selected" : "Drag on the canvas to create an artboard"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: bd.m ? 4 : 0
                delegate: BarValue {
                    required property int index
                    name: ["X", "Y", "W", "H"][index]; from: index < 2 ? -300000 : 0.01; to: 300000; step: o.app.unit === "px" ? 1 : 0.01; boxW: Theme.px(58)
                    value: bd.m ? o.app.said(bd.m.box[index]) : 0
                    onMoved: (v, last) => { if (last) o.app.sizeBoard(bd.m, index, v) }
                }
            }
            Pick {
                visible: !!bd.m
                name: "Preset"
                searchable: false
                options: Tools.boardSizes.slice(1).map(z => z[0])
                current: { const z = bd.m ? Tools.boardSizes.find(z => z[1] === bd.m.box[2] && z[2] === bd.m.box[3]) : null; return z ? z[0] : "Custom" }
                onPicked: (i) => { const z = Tools.boardSizes[i + 1]; o.app.ask("board", { op: "set", id: bd.m.id, stay: true, box: [bd.m.box[0], bd.m.box[1], z[1], z[2]] }) }
            }
            Act { icon: "=toolboard"; tip: "New Artboard"; onClicked: o.app.ask("board", { op: "add" }) }
            Act { icon: "copy"; tip: "Duplicate Artboard"; enabled: !!bd.m; onClicked: o.app.ask("board", { op: "copy", id: bd.m.id }) }
            Act { icon: "trash"; tip: "Delete Artboard"; enabled: !!bd.m; onClicked: o.app.dropBoard(bd.m.id) }
        }

        // ── color and stroke of what is drawn
        Txt { visible: o.draws && o.tool === "move" || o.some; height: Theme.px(28); verticalAlignment: Text.AlignVCenter; text: !o.some ? "No Selection" : o.art.count > 1 ? o.art.count + " Objects" : Theme.cap(String(o.art.kind || "Object").replace(/[<>]/g, "")); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Row {
            visible: o.t.art === true && o.tool !== "measure" && o.tool !== "pickalike" || o.tool === "move" && o.app.colorsArt
            height: Theme.px(28); spacing: Theme.px(6)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Fill"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Ink { id: fi; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(24); height: Theme.px(22); ink: o.app.fill; tip: "Fill color"; Accessible.name: tip; onClicked: o.app.pickColor(fi, o.app.fill, true, (v, last) => o.app.setColor("fill", v, last)) }
            Item { width: Theme.px(4); height: 1 }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Stroke"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Ink { id: st; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(24); height: Theme.px(22); ink: o.app.stroke; line: true; tip: "Stroke color"; Accessible.name: tip; onClicked: o.app.pickColor(st, o.app.stroke, true, (v, last) => o.app.setColor("stroke", v, last)) }
        }
        BarValue { visible: o.some && o.app.stroke.length > 0; name: "Weight"; unit: " px"; from: 0.1; to: 1000; step: 0.1; value: o.art.line ? o.art.line.width : 1; onMoved: (v, last) => o.app.live("vec:stroke.set", { weight: v }, last) }

        // ── type
        Pick {
            visible: o.writes
            boxW: Theme.px(160)
            searchable: true
            options: visible ? Qt.fontFamilies() : []
            current: String((o.art.text || {}).font_family || o.values.font || "")
            onPicked: (i, v) => o.app.vec("text.setStyle", { font: v })
        }
        Pick {
            visible: o.writes && o.styles.length > 1
            boxW: Theme.px(110)
            searchable: false
            options: o.styles
            current: String((o.art.text || {}).font_style || "Regular")
            onPicked: (i, v) => o.app.vec("text.setStyle", { style: v })
        }
        BarValue { visible: o.writes; name: "Size"; unit: " px"; from: 1; to: 2000; step: 0.1; value: Number((o.art.text || {}).size || o.values.size) || 0; known: value > 0; onMoved: (v, last) => o.app.live("vec:text.setStyle", { size: v }, last) }
        Row {
            visible: o.writes && !!o.art.text
            readonly property string how: String(o.art.para ? o.art.para.justify : "").toLowerCase()
            id: lies
            Repeater {
                model: [["left", "text-align-left", "Align Left"], ["center", "text-align-center", "Align Center"], ["right", "text-align-right", "Align Right"]]
                delegate: Act { required property var modelData; icon: modelData[1]; tip: modelData[2]; on: lies.how === modelData[0]; onClicked: o.app.vec("text.setStyle", { justify: modelData[0] }) }
            }
        }

        BarValue { visible: o.writes && !!o.art.text; name: "Leading"; unit: " px"; from: 1; to: 5000; step: 0.1; known: value > 0; value: { const t = o.art.text || {}; return Number(t.leading) || Number(t.size) * 1.2 || 0 } onMoved: (v, last) => o.app.live("vec:text.setStyle", { leading: v }, last) }
        BarValue { visible: o.writes && !!o.art.text; name: "Tracking"; from: -1000; to: 10000; value: Number((o.art.text || {}).tracking) || 0; onMoved: (v, last) => o.app.live("vec:text.setStyle", { tracking: v }, last) }

        // ── a layer of pixels
        Pick {
            visible: o.tool === "move" && !o.some && o.app.together === null && quicks.sheet !== null && !o.app.drawing
            name: "Mode"
            searchable: false
            options: visible ? o.app.blendModes : []
            current: o.app.layer ? o.app.layer.blend : ""
            onPicked: (i, v) => o.app.run("layer.setProps", { blend: v })
        }
        BarValue { visible: o.tool === "move" && !o.some && o.app.together === null && quicks.sheet !== null && !o.app.drawing; name: "Opacity"; unit: "%"; value: o.app.layer ? o.app.layer.opacity : 100; onMoved: (v, last) => o.app.live("layer.setProps", { opacity: v / 100 }, last) }

        // ── what was measured
        Txt {
            visible: o.tool === "measure"
            height: Theme.px(28); verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.fsSmall
            readonly property var r: o.app.doc.ruler || null
            readonly property real dx: r ? r[2] - r[0] : 0
            readonly property real dy: r ? r[3] - r[1] : 0
            color: r ? Theme.textPrimary : Theme.textMuted
            text: !r ? "Drag to measure" : ["X " + o.app.said(r[0]), "Y " + o.app.said(r[1]), "W " + o.app.said(Math.abs(dx)), "H " + o.app.said(Math.abs(dy)), "A " + (Math.atan2(-dy, dx) * 180 / Math.PI).toFixed(1) + "°", "L " + o.app.said(Math.hypot(dx, dy)) + " " + o.app.unit].join("    ")
        }
        Txt {
            visible: o.tool === "count" || o.tool === "sampler"
            height: Theme.px(28); verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.fsSmall
            text: o.tool === "count" ? "Count: " + (o.app.doc.counts || []).reduce((n, g) => n + g.at.length, 0) : "Samplers: " + (o.app.doc.samplers || []).length + " of 10"
        }

        // ── the foreground color, for what paints with it
        Ink { id: fore; visible: o.t.front === true && o.tool !== "gradient"; width: Theme.px(24); height: Theme.px(28); ink: o.app.colors.front; tip: "Foreground color"; Accessible.name: tip; onClicked: o.app.pickColor(fore, o.app.colors.front, false, (v, last) => o.app.setColor("front", v, last)) }
        Rectangle {
            id: gr
            visible: o.tool === "gradient"
            readonly property var stops: o.values.stops && o.values.stops.length ? o.values.stops : [[0, o.app.colors.front], [1, o.app.colors.back]]
            width: Theme.px(120); height: Theme.px(28); radius: Theme.rControl
            color: ga.containsMouse || ramp.visible ? Theme.hoverBg : Theme.inner
            Accessible.role: Accessible.Button; Accessible.name: "Gradient Editor"
            Rectangle {
                anchors.fill: parent; anchors.margins: Theme.px(4); anchors.rightMargin: Theme.px(20); radius: Theme.px(2)
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: gr.stops[0][1] } GradientStop { position: 1; color: gr.stops[gr.stops.length - 1][1] } }
            }
            Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(5); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(11); color: Theme.textMuted }
            MouseArea { id: ga; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ramp.open() }
            KeyTarget { onGo: ramp.open() }
            Tip { target: ga; text: ramp.visible ? "" : "Gradient Editor" }
            Popup {
                id: ramp
                y: gr.height + Theme.px(8); width: Theme.px(320); padding: Theme.s3
                onClosed: o.app.back(true)
                contentItem: Column {
                    spacing: Theme.s2
                    Ramp { app: o.app; stops: gr.stops; onChanged: (st) => o.put("stops", st) }
                    Choices { visible: !!o.values.stops; columns: 1; list: true; model: [{ text: "Reset to Foreground / Background", icon: "arrow-counter-clockwise" }]; onPicked: o.put("stops", null) }
                }
            }
        }

        // ── the tool's own
        Repeater {
            model: o.set.length
            delegate: Loader {
                id: one
                required property int index
                readonly property var c: o.set[index] || ({})
                readonly property var v: { const v = o.values ? o.values[c.key] : undefined; return v === undefined || v === null ? c.rest : v }
                sourceComponent: ({ "switch": check, choice: list, list: list, pattern: pattern })[c.kind] || number
                Component { id: number; BarValue { name: one.c.name; unit: one.c.unit || (one.c.kind === "size" ? " px" : ""); from: one.c.kind === "size" ? 1 : one.c.from; to: one.c.kind === "size" ? 5000 : one.c.to; step: one.c.step || 1; value: Number(one.v) || 0; onMoved: (v) => o.put(one.c.key, v) } }
                Component { id: check; Check { name: one.c.name; on: one.v === true; onToggled: (v) => o.put(one.c.key, v) } }
                Component { id: list; Pick { name: one.c.name; searchable: false; options: (one.c.options || []).map(p => Theme.cap(p.text)); current: { const p = (one.c.options || []).find(p => p.value === one.v); return p ? Theme.cap(p.text) : "" } onPicked: (i) => o.put(one.c.key, (one.c.options || [])[i].value) } }
                Component { id: pattern; Pick { name: one.c.name; options: o.app.patterns.map(p => p.name); current: { const p = o.app.patterns.find(p => p.id === one.v || p.name === one.v); return p ? p.name : o.app.patterns.length ? o.app.patterns[0].name : "" } onPicked: (i) => o.put(one.c.key, o.app.patterns[i].id) } }
            }
        }
        Button { visible: o.picks; compact: true; icon: "=subject"; text: "Select Subject"; enabled: ["pixels", "smart"].indexOf(o.app.kind) >= 0; onClicked: o.app.run("select.subject") }
        Button { visible: o.picks; compact: true; text: "Select and Mask…"; enabled: o.app.picked !== null; onClicked: o.app.refine() }

        // ── the view
        Button { visible: o.tool === "hand" || o.tool === "zoom"; compact: true; text: "100%"; onClicked: o.app.board_.zoomTo(1) }
        Button { visible: o.tool === "hand" || o.tool === "zoom"; compact: true; text: "Fit on Screen"; onClicked: o.app.board_.fit() }
        Button { visible: (o.tool === "hand" || o.tool === "zoom") && (o.app.doc.boards || []).length > 0; compact: true; text: "Fit Artboard"; onClicked: o.app.board_.fit(true) }

        // ── what is chosen
        BarValue { visible: o.some; name: "Opacity"; unit: "%"; value: o.art.opacity === undefined ? 100 : o.art.opacity; onMoved: (v, last) => o.app.live("vec:transparency.set", { opacity: v }, last) }
        Row {
            visible: o.tool === "move" && (o.some || o.app.together !== null || quicks.sheet !== null && o.app.kind !== "adjustment" && !o.app.drawing)
            Repeater {
                model: [["horizontal", "left", "align-left", "Align Left Edges"], ["horizontal", "center", "align-center-horizontal", "Align Horizontal Centers"], ["horizontal", "right", "align-right", "Align Right Edges"],
                        ["vertical", "top", "align-top", "Align Top Edges"], ["vertical", "center", "align-center-vertical", "Align Vertical Centers"], ["vertical", "bottom", "align-bottom", "Align Bottom Edges"]]
                delegate: Act { required property var modelData; icon: modelData[2]; tip: modelData[3]; onClicked: o.app.align(modelData[0], modelData[1]) }
            }
        }
        Pick {
            visible: o.tool === "move" && o.app.several
            name: "Align To"
            searchable: false
            options: ["Selection", "Key Object", "Artboard"]
            current: o.app.keyOne !== null ? "Key Object" : o.app.alignTo === "artboard" ? "Artboard" : "Selection"
            onPicked: (i) => {
                if (i !== 1) { o.app.alignTo = i ? "artboard" : "selection"; if (o.app.keyOne !== null) o.app.setKey(null) }
                else if (o.app.keyOne === null) o.app.setKey(o.app.together ? o.app.layer.id : o.art.id);
            }
        }
        // ── the actions wanted most now, a hairline between their groups
        Repeater {
            model: quicks.groups.length
            delegate: Row {
                id: pack
                required property int index
                readonly property var g: quicks.groups[index] || ({ name: "", acts: [] })
                readonly property bool out: y > 1          // no room: it is in the card at the end
                enabled: !out
                height: Theme.px(28)
                Gap { width: Theme.px(9) }
                Repeater {
                    model: pack.g.acts.length
                    delegate: Act {
                        required property int index
                        readonly property var m: pack.g.acts[index] || ({ text: "", tip: "" })
                        icon: quicks.face(m); tip: quicks.tip(m); on: m.on === true; enabled: quicks.can(m)
                        onClicked: quicks.use(m)
                    }
                }
            }
        }
        Repeater {
            model: o.tool === "move" && o.some && o.art.box ? 4 : 0
            delegate: BarValue {
                required property int index
                name: ["X", "Y", "W", "H"][index]; from: index < 2 ? -300000 : 0.01; to: 300000; step: 0.01; boxW: Theme.px(60)
                value: o.art.box ? o.app.said(o.art.box[index]) : 0
                onMoved: (v, last) => { if (last) o.app.placeArt(index, v) }
            }
        }
    }
    Row {
        id: ends
        anchors.right: parent.right; anchors.rightMargin: Theme.px(6)
        anchors.verticalCenter: parent.verticalCenter
        Act {
            id: more
            visible: o.full.length > 0 && !!o.t.more || line.over
            icon: "sliders"; tip: pop.visible ? "" : o.t.tips ? "Brush Settings" : "All Options"
            on: pop.visible
            onClicked: pop.open()
            Popup {
                id: pop
                x: more.width - width; y: more.height + Theme.px(8); width: Theme.px(320); padding: Theme.s3
                onClosed: o.app.back(true)
                contentItem: Column {
                    spacing: Theme.s2
                    Section { width: parent.width; icon: o.t.icon; text: o.t.text }
                    Loader { width: parent.width; active: pop.visible && o.full.length > 0; visible: active; sourceComponent: Offer { app: o.app; set: o.full; values: o.values; onChanged: (k, v) => o.put(k, v) } }
                    Repeater {
                        model: pop.visible ? quicks.groups.length : 0
                        delegate: Column {
                            id: also
                            required property int index
                            readonly property var g: quicks.groups[index] || ({ name: "", acts: [] })
                            width: parent.width
                            spacing: Theme.px(4)
                            Label { name: also.g.name }
                            Choices { flat: true; columns: 8; model: also.g.acts.map(m => Object.assign({}, m, { icon: quicks.face(m), tip: quicks.tip(m), enabled: quicks.can(m) })); onPicked: (i) => quicks.use(also.g.acts[i]) }
                        }
                    }
                }
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
}
