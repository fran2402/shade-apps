import QtQuick
import QtQuick.Shapes
import Shade

// A line that is seen on any picture: the accent on a dark one.
Shape {
    id: o
    property string path
    preferredRendererType: Shape.CurveRenderer
    ShapePath { strokeColor: Qt.rgba(0, 0, 0, 0.6); strokeWidth: Theme.px(3.5); fillColor: "transparent"; PathSvg { path: o.path } }
    ShapePath { strokeColor: Theme.primary; strokeWidth: Theme.px(1.5); fillColor: "transparent"; PathSvg { path: o.path } }
}
