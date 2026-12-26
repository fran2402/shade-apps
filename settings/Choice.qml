import QtQuick
import Shade

// A choice row: the options sit on the right, or under the name when `stacked`.
Box {
    id: r
    property var options: []
    property var current
    property bool stacked: false
    signal picked(var value)
    Loader { active: !r.stacked; sourceComponent: Opts { options: r.options; current: r.current; onPicked: (v) => r.picked(v) } }
    below: [ Loader { active: r.stacked; width: parent ? parent.width : 0
        sourceComponent: Opts { width: r.width - Theme.s3 * 2; fill: true; options: r.options; current: r.current; onPicked: (v) => r.picked(v) } } ]
}
