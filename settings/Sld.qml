import QtQuick
import Shade
import ShadeSettings

// The settings slider: the shared Slide as it is (the look lives there), named by `title`. A range
// across zero fills from zero. The wheel is left to the page, so scrolling past a slider never
// changes it. Double-click resets (when `resetTo` is set); arrow keys step.
Slide {
    property string title
    text: title
    wheel: false
    bipolar: from < 0 && to > 0
    ink: Qt.colorEqual(fill, Theme.tertiary) ? Theme.tertiaryInk : Col.ink(fill)
    width: parent ? (parent.cell !== undefined ? parent.cell : parent.width) : 0
    height: implicitHeight
}
