import QtQuick

// Text in the shade apps' font (Settings → Appearance): its family with no style name (qt6ct's
// "Regular" would otherwise pin every weight to Regular) and SemiBold, the lightest weight shade
// uses. Set font.weight to Theme.wStrong / wHeavy for more, font.pixelSize to a Theme.fs* size.
Text {
    color: Theme.textPrimary
    font.family: Theme.font
    font.styleName: ""
    font.weight: Theme.wBody
    font.pixelSize: Theme.fsBody
}
