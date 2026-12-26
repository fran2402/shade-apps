import QtQuick
import QtQuick.Window
import QtQuick.Shapes

// A Phosphor icon. weight: "bold" (controls), "fill" (states), "duotone" (titles, sections).
// inset: a second, smaller icon drawn inside it (a folder holding a GitLab repository). Pairs with
// their own drawing in Icons.art (the GitHub folder) draw that instead, in the glyph's own place.
// A name that starts with "=" is one of our own, drawn in lines (Signs).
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
    // one of the app's own: its box is a little larger than the glyphs', which fill theirs. (An image, not a
    // Shape: there can be a hundred of them in a panel, and each is made once for all that look alike.)
    Loader {
        readonly property var mark: root.name.charAt(0) === "=" ? Signs.all[root.name] || null : null
        active: mark !== null
        anchors.centerIn: parent
        sourceComponent: Image {
            readonly property var m: parent.mark || ["", "", ""]
            readonly property string ink: Qt.rgba(root.color.r, root.color.g, root.color.b, 1).toString()
            readonly property real side: Math.round(root.size * 1.22)
            width: side; height: side
            sourceSize: Qt.size(side * Screen.devicePixelRatio, side * Screen.devicePixelRatio)
            opacity: root.color.a
            retainWhileLoading: true
            function path(d, how) { return d.length ? '<path d="' + d + '"' + how + '/>' : "" }
            source: "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + ink + '" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">' + path(m[1], ' stroke-opacity="0.5"') + path(m[0], "") + path(m[2], ' fill="' + ink + '" fill-rule="evenodd" stroke="none"') + "</svg>")
        }
    }
}
