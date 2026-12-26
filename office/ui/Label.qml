import QtQuick
import Shade

// What a group of controls inside a part is called.
Txt {
    property string name
    text: name.toUpperCase()
    topPadding: Theme.px(4)
    color: Theme.textFaint
    font.pixelSize: Theme.fsCaption
    font.weight: Theme.wStrong
    font.letterSpacing: Theme.fsCaption * 0.14
}
