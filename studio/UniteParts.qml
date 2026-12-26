import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The chosen shapes made into one, or cut by each other.
Part {
    id: u
    required property var app
    readonly property bool can: app.art.count > 1
    icon: "=panelpathfinder"
    text: "Pathfinder"
    Txt { visible: !u.can; width: parent.width; wrapMode: Text.Wrap; text: "Select two or more objects to combine them."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Acts {
        enabled: u.can
        opacity: enabled ? 1 : 0.4
        columns: 5
        of: [["unite", "Unite", "Traces the outline of all objects as one"], ["minusFront", "Minus Front", "Subtracts the front objects from the back object"], ["intersect", "Intersect", "Keeps the area all objects share"], ["exclude", "Exclude", "Keeps the areas that do not overlap"], ["minusBack", "Minus Back", "Subtracts the back objects from the front object"],
             ["divide", "Divide", "Separates the artwork into its faces"], ["trim", "Trim", "Removes hidden parts of filled objects"], ["merge", "Merge", "Trims, then merges objects of the same fill"], ["crop", "Crop", "Crops artwork to the topmost object"], ["outline", "Outline", "Divides objects into line segments"]].map(a => ({ id: a[0], vec: "object.pathfinder." + a[0], text: a[1], tip: a[2] }))
        onPicked: (i, m) => u.app.vec("object.pathfinder." + m.id)
    }
}
