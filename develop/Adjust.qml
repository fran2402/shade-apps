import QtQuick
import Shade
import ShadeDevelop

// One of the engine's controls, by its id there: its range and where it rests come from the engine.
// A drag is one undo step. (develop.now and .specs: see Main.)
// Its track shows what it does, or is a plain one: never decoration. A control of tone or colour has
// the photo itself on it, drawn by the engine as each value along the track would leave it; one that
// chooses a colour has the colours. The rest has the ordinary fill: what moves or bends the picture,
// takes out fringes, or belongs to a brush. Which it is goes by the control, never by the photo.
Knob {
    id: a
    required property var develop
    required property string control
    readonly property var spec: develop.specs[control] || [-100, 100, 0, 1, 0]
    from: spec[0]; to: spec[1]; rest: spec[2]; step: spec[3]; decimals: spec[4]
    value: develop.now[control] !== undefined ? develop.now[control] : rest
    property string group                   // for the history, where the name alone says little: "sharpening" radius
    onBegan: develop.begin(Theme.cap((group.length ? group + " " : "") + name), control)
    onChanged: (v) => develop.set(control, v)
    onEnded: develop.end()

    readonly property bool ofPhoto: /^(light|color|curve|channelMixer|negative|calibration|effects|detail|grain|vignette|lensBlur)\./.test(control)
        || /^(profile\.amount|grading\.(.*\.lum|balance|blending)|optics\.(vignetting|vignettingMidpoint|profileVignetting)|pointColor\.\d+\.\w+)$/.test(control)
        || /^mask\.(amount|exposure|contrast|highlights|shadows|whites|blacks|hue|saturation|texture|clarity|dehaze|sharpness|noise|lens_blur)$/.test(control)
    readonly property bool wanted: ofPhoto && visible && enabled
    property string asked: ""               // (kept, so that what was wanted is what is let go of)
    function want() {
        const now = wanted ? control : "";
        if (now === asked) return;
        if (asked.length) develop.wantTrack(asked, false);
        asked = now;
        if (now.length) develop.wantTrack(now, true);
    }
    onWantedChanged: if (develop) want()
    onControlChanged: if (develop) { stamp = develop.glimpseOf("track:" + control); want() }
    Component.onCompleted: { stamp = develop.glimpseOf("track:" + control); want() }
    Component.onDestruction: if (asked.length) develop.wantTrack(asked, false)
    property int stamp: 0
    Connections {
        target: a.ofPhoto ? a.develop : null
        function onGlimpsed(id, stamp) { if (id === "track:" + a.control) a.stamp = stamp }
    }
    Component {
        id: strip
        Image {
            source: "image://developpreset/" + encodeURIComponent("track:" + a.control) + "?" + a.stamp
            cache: false
            retainWhileLoading: true
        }
    }

    // colours chosen: along the whole circle, or from grey to the one that is
    property real hue: -1
    readonly property var colours: {
        if (/(^mask\.color_hue|^grading\..*\.hue)$/.test(control)) return [0, 60, 120, 180, 240, 300, 359.9].map(h => Qt.hsla(h / 360, 0.6, 0.52, 1));
        if (/(^mask\.color_sat|^grading\..*\.sat)$/.test(control)) return ["#77787a", Qt.hsla(((hue % 360) + 360) % 360 / 360, 0.75, 0.52, 1)];
        if (/^(wb|mask)\.temp$/.test(control)) return ["#4f7fc4", "#8a97a6", "#a39c84", "#c98f3a"];
        if (/^(wb|mask)\.tint$/.test(control)) return ["#5a9a58", "#8d968c", "#9a8d99", "#a9559f"];
        if (/^shape\.(lo|hi)$/.test(control)) return ["black", "white"];
        return [];
    }
    Component { id: ramp; Track { colours: a.colours } }
    slice: colours.length ? ramp : ofPhoto && stamp > 0 ? strip : null       // (plain for the moment it takes to draw)
}
