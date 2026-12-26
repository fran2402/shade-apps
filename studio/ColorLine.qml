import QtQuick
import Shade
import ShadeOffice

// A color by its name: the swatch opens the card to choose another.
Item {
    id: l
    required property var app
    property string name
    property string current                 // "#rrggbb", or "" for none
    property bool canBeNone: false
    signal picked(string value, bool last)
    function open() { well.clicked() }
    width: parent ? parent.width : 0
    height: Theme.px(28)
    Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(l.name); font.pixelSize: Theme.fsSmall }
    Txt { anchors.right: well.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: l.current.charAt(0) === "#" ? l.current.toUpperCase() : l.current.length ? Theme.cap(l.current) : "None"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    Ink {
        id: well
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(44); height: Theme.px(22)
        ink: l.current
        Accessible.name: Theme.cap(l.name)
        onClicked: l.app.pickColor(well, l.current.charAt(0) === "#" ? l.current : "", l.canBeNone, (v, last) => l.picked(v, last))
    }
}
