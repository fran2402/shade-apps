import QtQuick
import Shade
import ShadeOffice

// Drawing in perspective: a grid with a left and a right side and a floor; what is drawn on one lies in it.
Part {
    id: n
    required property var app
    icon: "=twopoint"
    text: "Perspective Grid"
    fold: true
    key: "studio-net"
    property string side: "left"
    Acts { of: [[1, "One Point"], [2, "Two Point"], [3, "Three Point"]].map(k => ({ text: k[1], kind: k[0], tip: ["One vanishing point", "Two vanishing points", "Three vanishing points"][k[0] - 1] })); onPicked: (i, m) => n.app.vec("perspective.grid.preset", { kind: m.kind }, () => n.app.setTool("ground")) }
    Label { name: "Active plane" }
    Choices { columns: 4; model: [["left", "left"], ["right", "right"], ["ground", "Horizontal"], ["none", "none"]].map(p => ({ text: p[1], id: p[0], on: n.side === p[0] })); onPicked: (i, m) => { n.side = m.id; n.app.vec("perspective.plane.set", { plane: m.id }) } }
    Acts {
        of: [{ text: "Attach to Active Plane", enabled: n.app.art.count > 0 && n.side !== "none", run: () => n.app.vec("perspective.attach", { plane: n.side }) }, { text: "Release with Perspective", tip: "Keeps its current appearance", enabled: n.app.art.count > 0, run: () => n.app.vec("perspective.release") },
                { text: "Perspective Selection Tool", mark: "tool onground", run: () => n.app.setTool("onground") }, { text: "Hide Grid", run: () => { n.app.vec("perspective.grid.show", { visible: false }); n.app.setTool("move") } }]
        onPicked: (i, m) => m.run()
    }
}
