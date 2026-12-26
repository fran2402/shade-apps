import QtQuick
import Shade
import ShadeOffice

// An outline in detail: its ends and corners, where it lies, dashes, arrowheads and how its width runs.
// Nothing chosen: what the next object is drawn with.
Column {
    id: s
    required property var app
    readonly property var line: app.art.line || ({})
    readonly property var mixed: line.mixed || ({})
    readonly property var dashes: line.dashes || []
    readonly property bool some: app.art.count > 0
    spacing: Theme.px(6)
    function put(p, last) { app.live("vec:stroke.set", p, last === undefined ? true : last) }
    function list(l) { return l.map(o => ({ value: o[0], text: o[1] })) }
    readonly property var heads: list([["", "none"], ["Arrow", "arrow"], ["NotchedArrow", "Notched Arrow"], ["ArrowOpen", "Open Arrow"], ["LineArrow", "Line Arrow"], ["Barbed", "barbed"], ["Concave", "Concave"], ["DoubleArrow", "Double Arrow"], ["HalfArrowLeft", "Half Arrow Left"], ["HalfArrowRight", "Half Arrow Right"], ["Chevron", "chevron"], ["Feather", "feather"], ["Swallowtail", "swallowtail"], ["Triangle", "triangle"], ["TriangleOpen", "Open Triangle"], ["TriangleReverse", "Reversed Triangle"], ["TriangleBar", "Triangle and Bar"], ["Kite", "kite"], ["Leaf", "leaf"], ["Drop", "drop"], ["Circle", "circle"], ["CircleOpen", "Open Circle"], ["HalfCircle", "Half Circle"], ["Oval", "oval"], ["Target", "target"], ["Square", "square"], ["SquareOpen", "Open Square"], ["Tag", "Tag"], ["TagOpen", "Open Tag"], ["Diamond", "diamond"], ["DiamondOpen", "Open Diamond"], ["Hexagon", "hexagon"], ["HexagonOpen", "Open Hexagon"], ["Star", "star"], ["Cross", "cross"], ["Plus", "plus"], ["Bar", "bar"], ["DoubleBar", "Double Bar"], ["DotOnBar", "Dot on Bar"], ["Slash", "slash"], ["DoubleSlash", "Double Slash"], ["Bracket", "bracket"], ["Fork", "fork"]])
    // a name, and its choices as icons at the end of the line
    component Pick: Item {
        id: p
        property string name
        property var of: []
        signal picked(var m)
        width: parent.width; height: Theme.px(30)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(p.name); font.pixelSize: Theme.fsSmall }
        Acts { anchors.right: parent.right; width: Theme.px(34) * columns; columns: Math.max(1, p.of.length); of: p.of; onPicked: (i, m) => p.picked(m) }
    }
    Pick { name: "Cap"; of: [["butt", "Butt Cap"], ["round", "Round Cap"], ["square", "Projecting Cap"]].map(a => ({ v: a[0], text: a[1], on: !s.mixed.cap && s.line.cap === a[0] })); onPicked: (m) => s.put({ cap: m.v }) }
    Pick { name: "Corner"; of: [["miter", "Miter Join"], ["round", "Round Join"], ["bevel", "Bevel Join"]].map(a => ({ v: a[0], text: a[1], on: !s.mixed.join && s.line.join === a[0] })); onPicked: (m) => s.put({ join: m.v }) }
    SlideLine { visible: s.line.join === "miter"; app: s.app; name: "Limit"; from: 1; to: 50; resetTo: 10; format: (v) => (+v.toFixed(1)) + "×"; value: s.line.miter || 10; act: (v) => ["vec:stroke.set", { miterLimit: v }] }
    Pick { name: "Align Stroke"; of: [["center", "Align Stroke to Center"], ["inside", "Align Stroke to Inside"], ["outside", "Align Stroke to Outside"]].map(a => ({ v: a[0], text: a[1], tip: s.line.canAlign === false && a[0] !== "center" ? "For closed paths only" : "", enabled: s.line.canAlign !== false || a[0] === "center", on: !s.mixed.align && s.line.align === a[0] })); onPicked: (m) => s.put({ align: m.v }) }

    SwitchLine { name: "Dashed Line"; on: s.dashes.length > 0; onToggled: (v) => s.put({ dash: v ? [12] : null }) }
    Pairs {
        visible: s.dashes.length > 0
        columns: 3
        model: [0, 1, 2, 3, 4, 5].map(i => ({ name: i % 2 ? "gap" : "dash", value: s.dashes[i] === undefined ? "–" : +Number(s.dashes[i]).toFixed(1) }))
        onTyped: (i, v) => { const d = Array.from(s.dashes); while (d.length < i) d.push(d.length ? d[d.length - 1] : v); d[i] = Math.max(0, v); s.put({ dash: d }) }
    }
    Choices {
        visible: s.dashes.length > 0
        columns: 3
        readonly property real w: s.line.width || 1
        model: [["Dashed", [w * 3, w * 2], "butt"], ["Dotted", [0, w * 2], "round"], ["Dash-Dot", [w * 4, w * 2, 0, w * 2], "round"]].map(a => ({ text: a[0], d: a[1], cap: a[2], on: JSON.stringify(a[1]) === JSON.stringify(s.dashes) }))
        onPicked: (i, m) => s.app.vec("stroke.set", { dash: m.d, cap: m.cap })
    }
    Pick { visible: s.dashes.length > 0; name: "Dash Alignment"; of: [["", "Exact Dashes", "Preserves exact dash and gap lengths"], ["fit", "Align Dashes to Corners", "Adjusts lengths to fit corners and path ends"]].map(a => ({ v: a[0], text: a[1], tip: a[2], on: (s.line.dashFit === true) === (a[0] === "fit") })); onPicked: (m) => s.put({ alignDashes: m.v === "fit" }) }
    SlideLine { visible: s.dashes.length > 0 && !s.line.dashFit; app: s.app; name: "Offset"; from: 0; to: 200; resetTo: 0; format: (v) => (+v.toFixed(1)) + " px"; value: s.line.dashOffset || 0; act: (v) => ["vec:stroke.set", { dashOffset: v }] }

    Label { name: "Arrowheads" }
    Offer {
        id: ends
        app: s.app
        readonly property bool any: !!s.line.start || !!s.line.end
        property bool tied: true
        set: [{ key: "startArrow", name: "start", kind: "list", options: s.heads }, { key: "endArrow", name: "end", kind: "list", options: s.heads }]
            .concat(any ? [{ key: "first", name: "Start scale", from: 10, to: 400, rest: 100, unit: "%" }, { key: "second", name: "End scale", from: 10, to: 400, rest: 100, unit: "%" }] : [])
        values: ({ startArrow: s.line.start || "", endArrow: s.line.end || "", first: (s.line.arrowScale || [100])[0], second: (s.line.arrowScale || [100, 100])[1] })
        onChanged: (k, v, last) => {
            const z = s.line.arrowScale || [100, 100];
            if (k === "first" || k === "second") s.app.live("vec:stroke.setAdvanced", { arrowScale: tied ? [v, v] : k === "first" ? [v, z[1]] : [z[0], v] }, last);
            else s.put({ [k]: v === "" ? null : v });
        }
    }
    Pick {
        visible: ends.any
        name: "Tip"
        of: [{ text: "Extend Tip", tip: "Extends the arrow tip beyond the end of the path", on: s.line.tip !== "tip", run: () => s.put({ arrowAlign: "extend" }) }, { text: "Tip at End", tip: "Places the arrow tip at the end of the path", on: s.line.tip === "tip", run: () => s.put({ arrowAlign: "tip" }) },
             { text: "Swap Arrowheads", run: () => s.app.vec("stroke.setAdvanced", { swapArrows: true }) }, { text: "Link Scales", mark: "Link Layers", tip: "Scales both arrowheads together", on: ends.tied, run: () => ends.tied = !ends.tied }]
        onPicked: (m) => m.run()
    }

    Label { name: "Width Profile" }
    Offer {
        id: runs
        app: s.app
        property var own: []
        function look() { s.app.engine.ask("peek", { id: "stroke.widthProfile.list" }, (v, e) => { if (!e.length) own = v.profiles.filter(p => !p.builtIn) }) }
        Component.onCompleted: look()
        readonly property string now: String(s.line.profile || "uniform")
        readonly property bool saved: own.some(p => String(p.id) === now)
        set: [{ key: "profile", name: "Profile", kind: "list", options: s.list([["uniform", "Uniform"], ["lens", "Tapered at Both Ends"], ["taperStart", "Taper Start"], ["taperEnd", "Taper End"], ["pinch", "Pinched"], ["teardrop", "Teardrop"], ["wave", "Wave"]].concat(own.map(p => [String(p.id), p.label]))).concat(now === "custom" ? [{ value: "custom", text: "Custom" }] : []) }]
        values: ({ profile: now })
        onChanged: (k, v) => { if (v !== "custom") s.put({ profile: v }) }
    }
    Acts {
        of: [{ text: "Flip Along", p: { flipProfile: "along" }, enabled: runs.now !== "uniform" }, { text: "Flip Across", p: { flipProfile: "across" }, enabled: runs.now !== "uniform" },
             { text: "Add to Profiles", tip: "Saves the variable width of the selected stroke", id: "stroke.widthProfile.add", enabled: s.some && runs.now === "custom" }, { text: "Delete Profile", id: "stroke.widthProfile.delete", enabled: runs.saved },
             { text: "Edit with Width Tool", mark: "tool width", tip: "Drag along the stroke to vary its width", run: () => s.app.setTool("width") }]
        onPicked: (i, m) => { if (m.run) m.run(); else s.app.vec(m.id || "stroke.setAdvanced", m.p || {}, () => runs.look()) }
    }
}
