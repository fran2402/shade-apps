import QtQuick
import QtQuick.Shapes

// A Phosphor icon. weight: "bold" (controls), "fill" (states), "duotone" (titles, sections).
// inset: a second, smaller icon drawn inside it (a folder holding a GitLab repository). Pairs with
// their own drawing in Icons.art (the GitHub folder) draw that instead, in the glyph's own place.
Item {
    id: root
    property string name
    property string weight: "bold"
    property real size: 16
    property color color: Theme.textPrimary
    property string inset: ""
    readonly property var art: Icons.drawn(name, inset)

    implicitWidth: size
    implicitHeight: size

    Text {
        anchors.centerIn: parent
        visible: root.weight === "duotone" && !root.art
        text: Icons.back(root.name)
        font.family: "Phosphor-Duotone"
        font.pixelSize: root.size
        color: root.color
        opacity: 0.2
        renderType: Text.QtRendering
    }
    Text {
        id: main
        anchors.centerIn: parent
        text: root.weight === "duotone" ? Icons.front(root.name) : Icons.glyph(root.name)
        font.family: root.weight === "duotone" ? "Phosphor-Duotone"
                     : root.weight === "fill" ? "Phosphor-Fill" : "Phosphor-Bold"
        font.pixelSize: root.size
        color: root.art ? "transparent" : root.color      // with art: only its place
        renderType: Text.QtRendering
    }
    Text {
        visible: root.inset.length > 0 && !root.art
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.size * 0.07     // the folder's body sits below its tab
        text: visible ? Icons.glyph(root.inset) : ""
        font.family: "Phosphor-Bold"
        font.pixelSize: Math.round(root.size * 0.48)
        color: root.color
        renderType: Text.QtRendering
    }
    // the art from the glyph's origin: its pen position on the baseline
    Shape {
        visible: !!root.art
        x: main.x
        y: main.y + main.baselineOffset
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            scale: Qt.size(root.size, root.size)
            fillColor: root.weight === "duotone" ? Theme.soft(root.color, 0.2 * root.color.a) : "transparent"
            fillRule: ShapePath.OddEvenFill
            strokeColor: "transparent"
            PathSvg { path: root.art && root.weight === "duotone" ? root.art.back : "" }
        }
        ShapePath {
            scale: Qt.size(root.size, root.size)
            fillColor: root.color
            fillRule: ShapePath.OddEvenFill
            strokeColor: "transparent"
            PathSvg { path: root.art ? (root.weight === "duotone" ? root.art.front : root.art.bold) : "" }
        }
    }
}
