import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Where the chosen shapes are: numbers, lining up, even gaps, turning, order, and what is locked or hidden.
PanelPage {
    id: page
    required property var app
    readonly property var art: app.art
    readonly property bool some: art.count > 0
    property bool strokes: Store.flag("studio/scaleStrokes", true)
    property bool corners: Store.flag("studio/scaleCorners", true)
    property bool ratio: Store.flag("studio/keepRatio", true)
    property int from: 4                    // the point of the box that is meant, 0 to 8 by rows
    readonly property var b: art.box || [0, 0, 0, 0]
    readonly property var spot: { const x = from % 3 / 2 * b[2], y = Math.floor(from / 3) / 2 * b[3], a = (art.angle || 0) * Math.PI / 180; return [b[0] + x * Math.cos(a) + y * Math.sin(a), b[1] - x * Math.sin(a) + y * Math.cos(a)] }
    function n(v) { return Math.round(v * 100) / 100 }

    Trial { app: page.app }
    Txt { visible: !page.some && page.app.together === null; width: parent.width; wrapMode: Text.Wrap; text: "Select objects to transform, align and distribute them."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    AlignParts { visible: page.some || page.app.together !== null; app: page.app }
    Part {
        visible: page.some && !!page.art.box
        icon: "=freetransform"
        text: "Transform"
        Row {
            width: parent.width
            spacing: Theme.s2
            // which point of it the numbers are about
            Grid {
                id: nine
                columns: 3
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: 9
                    delegate: Item {
                        id: dot
                        required property int index
                        readonly property bool on: page.from === index
                        width: Theme.px(18); height: width
                        Accessible.role: Accessible.RadioButton
                        Accessible.checked: on
                        Accessible.name: Theme.cap(["top left", "top", "top right", "left", "middle", "right", "bottom left", "bottom", "bottom right"][index])
                        Accessible.onPressAction: page.from = index
                        Rectangle { anchors.centerIn: parent; width: Theme.px(dot.on ? 10 : 7); height: width; radius: Theme.px(2); color: dot.on ? Theme.primary : hot.containsMouse ? Theme.textPrimary : Theme.textFaint }
                        MouseArea { id: hot; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.from = dot.index }
                        KeyTarget { onGo: page.from = dot.index }
                    }
                }
            }
            Pairs {
                width: parent.width - nine.width - Theme.s2
                model: [{ name: "x", value: page.app.said(page.spot[0]) }, { name: "y", value: page.app.said(page.spot[1]) }, { name: "W", value: page.app.said(page.b[2]) }, { name: "H", value: page.app.said(page.b[3]) }]
                onTyped: (i, t) => {
                    const v = page.app.meant(t);
                    if (i < 2) page.app.vec("object.move", { dx: i ? 0 : v - page.spot[0], dy: i ? v - page.spot[1] : 0 });
                    else if (v > 0) page.app.vec("object.setBounds", { [i === 2 ? "width" : "height"]: v, reference: page.from, proportional: page.ratio, strokes: page.strokes, corners: page.corners });
                }
            }
        }
        SlideLine { app: page.app; name: "Rotate"; from: -180; to: 180; resetTo: 0; bipolar: true; format: (v) => Math.round(v * 10) / 10 + "°"; value: page.art.angle || 0; act: (v) => ["vec:object.rotate", { angle: v, absolute: true }] }
        Pairs {
            columns: 3
            model: [{ name: "Scale, %", value: "–" }, { name: "Rotate, °", value: "–" }, { name: "Shear, °", value: "–" }]
            onTyped: (i, v) => { if (i === 0) { if (v) page.app.vec("object.scale", { sx: v, sy: v, strokes: page.strokes, corners: page.corners }) } else page.app.vec(i === 1 ? "object.rotate" : "object.shear", { angle: v }) }
        }
        SwitchLine { name: "Constrain proportions"; on: page.ratio; onToggled: (v) => { page.ratio = v; Store.setValue("studio/keepRatio", v) } }
        SwitchLine { name: "Scale Strokes & Effects"; on: page.strokes; onToggled: (v) => { page.strokes = v; Store.setValue("studio/scaleStrokes", v) } }
        SwitchLine { name: "Scale Corners"; on: page.corners; onToggled: (v) => { page.corners = v; Store.setValue("studio/scaleCorners", v) } }
    }
    Part {
        visible: page.art.points > 0
        icon: "=panelpaths"
        text: "Anchor Points"
        context: page.art.points > 0 ? page.art.points + " selected" : ""
        Acts {
            of: [["path.average", "Align Horizontally", { axis: "horizontal" }], ["path.average", "Align Vertically", { axis: "vertical" }], ["path.average", "Average Both Axes", { axis: "both" }], ["path.join", "Join"], ["path.convertAnchors", "Convert to Corner", { to: "corner" }], ["path.convertAnchors", "Convert to Smooth", { to: "smooth" }], ["path.cutAtAnchors", "Cut Path at Anchor Points"], ["path.deleteAnchors", "Remove Anchor Points"]].map(a => ({ id: a[0], text: a[1], p: a[2] || {} }))
            onPicked: (i, m) => page.app.vec(m.id, m.p)
        }
    }
    Part {
        visible: page.some
        icon: "=transformeach"
        text: "Transform Again & Each"
        Choices {
            flat: true
            columns: 5
            model: [{ icon: "flip-horizontal", tip: "Flip Horizontal", id: "object.reflect", p: { axis: "vertical" } }, { icon: "flip-vertical", tip: "Flip Vertical", id: "object.reflect", p: { axis: "horizontal" } }, { icon: "arrow-counter-clockwise", tip: "Rotate 90° Counter Clockwise", id: "object.rotate", p: { angle: 90 } }, { icon: "arrow-clockwise", tip: "Rotate 90° Clockwise", id: "object.rotate", p: { angle: -90 } }, { icon: "repeat", tip: "Transform Again", id: "object.transformAgain", p: {} }]
            onPicked: (i, m) => page.app.vec(m.id, m.p)
        }
        Acts {
            of: [
                { text: "Transform Each", tip: "Transforms each object about its own center", id: "vec:object.transformEach", start: { relative: true, strokes: page.strokes, corners: page.corners }, set: [{ key: "scaleH", name: "Width", from: 1, to: 300, rest: 100, unit: "%" }, { key: "scaleV", name: "height", from: 1, to: 300, rest: 100, unit: "%" }, { key: "rotate", name: "Rotate", from: -180, to: 180, rest: 0, unit: "°" }, { key: "moveH", name: "Horizontal", from: -500, to: 500, rest: 0, unit: " px" }, { key: "moveV", name: "Vertical", from: -500, to: 500, rest: 0, unit: " px" }, { key: "reflectX", name: "mirror", kind: "switch", rest: false }, { key: "reflectY", name: "Rotate 180°", kind: "switch", rest: false }, { key: "random", name: "Random", kind: "switch", rest: false }, { key: "copy", name: "Copy", kind: "switch", rest: false }] },
                { text: "Step and Repeat", id: "vec:object.stepAndRepeat", set: [{ key: "columns", name: "Horizontal", from: 1, to: 30, rest: 3 }, { key: "rows", name: "Vertical", from: 1, to: 30, rest: 1 }, { key: "gapX", name: "Horizontal spacing", from: -200, to: 300, rest: 10, unit: " px" }, { key: "gapY", name: "Vertical spacing", from: -200, to: 300, rest: 10, unit: " px" }] },
                { text: "Reset Bounding Box", tip: "Realigns the bounding box to the page", vec: "object.resetBoundingBox" },
                { text: "Align to Pixel Grid", tip: "Keeps straight edges crisp", vec: "object.setPixelAligned" }
            ]
            onPicked: (i, m) => { if (m.vec) page.app.vec(m.vec); else page.app.tryOut(m, Object.assign(page.app.rests(m.set), m.start || {})) }
        }
    }
    NetParts { width: parent.width; app: page.app }
    Part {
        icon: "=swapobjects"
        text: "Arrange & Group"
        Choices {
            visible: page.some
            flat: true
            columns: 6
            model: [["arrange.bringToFront", "arrow-line-up", "Bring to Front"], ["arrange.bringForward", "arrow-up", "Bring Forward (Ctrl+])"], ["arrange.sendBackward", "arrow-down", "Send Backward (Ctrl+[)"], ["arrange.sendToBack", "arrow-line-down", "Send to Back"], ["group", "selection-all", "Group (Ctrl+G)"], ["ungroup", "exclude", "Ungroup (Ctrl+Shift+G)"]].map((a, i) => ({ id: a[0], icon: a[1], tip: a[2], enabled: i === 4 ? page.several : i === 5 ? page.art.group === true : true }))
            onPicked: (i, m) => page.app.vec("object." + m.id)
        }
        Acts {
            of: [["lock", "Lock", true], ["lock.unselected", "Lock Others", true], ["lock.above", "Lock Artwork Above", true], ["hide", "Hide", true], ["hide.unselected", "Hide Others", true], ["hide.above", "Hide Artwork Above", true], ["unlockAll", "Unlock All"], ["showAll", "Show All"]].filter(a => !a[2] || page.some).map(a => ({ id: a[0], text: a[1] }))
            onPicked: (i, m) => page.app.vec("object." + m.id)
        }
    }
    Commands { app: page.app; group: "arrange" }
}
