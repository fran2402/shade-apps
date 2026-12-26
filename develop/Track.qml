import QtQuick
import Shade

// A slider's track in colour, for the sliders that choose a colour or a brightness: what lies along
// the track is what they choose there. (The others show the photo itself, see Adjust, or nothing.)
Rectangle {
    id: t
    property var colours: []
    // at any place along it, between the colours given
    function at(p) {
        const n = colours.length - 1, i = Math.min(n - 1, Math.floor(p * n)), k = p * n - i;
        if (n < 1) return "transparent";
        const a = Qt.color(colours[i]), b = Qt.color(colours[i + 1]);
        return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1);
    }
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: t.at(0) }
        GradientStop { position: 1 / 6; color: t.at(1 / 6) }
        GradientStop { position: 2 / 6; color: t.at(2 / 6) }
        GradientStop { position: 3 / 6; color: t.at(3 / 6) }
        GradientStop { position: 4 / 6; color: t.at(4 / 6) }
        GradientStop { position: 5 / 6; color: t.at(5 / 6) }
        GradientStop { position: 1; color: t.at(1) }
    }
}
