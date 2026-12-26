import QtQuick
import Shade

// A country's flag (ISO code, "HR") from OpenMoji's colour font (~/.local/share/shade/fonts,
// fetched by install.sh): regional indicator letters, which the font draws as the flag.
Text {
    id: fg
    property string cc
    property real size: Theme.px(18)
    FontLoader { id: openmoji; source: "file://" + Os.home + "/.local/share/shade/fonts/OpenMoji-color-glyf_colr_0.ttf" }
    text: cc.length === 2 ? String.fromCodePoint(0x1F1E6 + cc.charCodeAt(0) - 65, 0x1F1E6 + cc.charCodeAt(1) - 65) : ""
    font.family: openmoji.status === FontLoader.Ready ? openmoji.name : "OpenMoji Color"
    font.pixelSize: size
}
