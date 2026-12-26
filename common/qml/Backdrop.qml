import QtQuick
import QtQuick.Effects
import QtQuick.Window
import QtQuick.Controls.Basic as T

// Frosted glass inside the window: a Gaussian blur of what lies behind the item it fills, cut to
// `radius`. Lay a translucent tint over it (Theme.panelFrost). Where the window itself is clear,
// the capture is clear too and the compositor's own blur shows through, so the two read as one.
//   source: what to blur (the video player's bar blurs the picture). Default: the whole window
//           but its popup overlay (popups live there: capturing it, a popup would capture itself).
//   follow: the popup it is on (only for its fade: the capture follows every move by itself).
// Never give a `source` that contains the Backdrop itself: it would sample its own last frame.
Item {
    id: bd
    property Item source: null
    property QtObject follow: null
    property real radius: Theme.rounding
    property real amount: 1
    property int blurMax: 64                // MultiEffect's most
    // and wider still: what's behind is captured at 1/coarse of its size, so the same blur reaches
    // `coarse` times as far on screen (blurMultiplier instead leaves sharp text showing through)
    property real coarse: 4
    anchors.fill: parent

    // what the area is measured in: the source, or the window's root. Read through the Window
    // attached property, which is null until the item is in a window and notifies when it gets one
    // (a popup's background is made before it is shown).
    readonly property Item src: source ? source : (bd.Window.contentItem || null)
    // what is captured: the source; or, for a popup, each of the root's children but the overlay.
    // (In Qt 6 the overlay is a child of the root: a popup capturing the root captured itself, which
    // Qt can't keep live, so its blur froze, dark, whatever played behind it.)
    readonly property Item overlay: T.Overlay.overlay
    readonly property var layers: source ? [source]
        : src ? Array.prototype.filter.call(src.children, c => c !== bd.overlay) : []
    readonly property int pad: blurMax * coarse
    // the area under this item in the source's coordinates, a blur's reach wider on each side so
    // the edges blur from real pixels. Kept up as anything moves it: every item from here up to the
    // window, and from the source up, is listened to (a popup moving or growing in, a bar sliding
    // into place, a card in a view that scrolls), so the blur always samples what is under it right now. What is
    // drawn there changing is the capture's own business (live).
    property rect area: Qt.rect(0, 0, 0, 0)
    function place() {
        if (!wanted) return;
        if (!src) { area = Qt.rect(0, 0, 0, 0); return; }
        const p = bd.mapToItem(src, -pad, -pad);
        const r = Qt.rect(p.x, p.y, width + pad * 2, height + pad * 2);
        if (r.x !== area.x || r.y !== area.y || r.width !== area.width || r.height !== area.height) area = r;
    }
    // (a popup that is closed follows nothing: there are many, and each would hear every scroll)
    readonly property bool wanted: !follow || follow.visible !== false
    onWantedChanged: rewire()
    property var wired: []
    // what moves an item on screen: its place, and its scale or turn about an origin that its size
    // shifts (a menu growing out of its corner animates scale: missing it left the blur off by a few %)
    readonly property var moves: ["xChanged", "yChanged", "widthChanged", "heightChanged", "scaleChanged",
                                  "rotationChanged", "transformOriginChanged"]
    function unwire() {
        for (const o of wired) {
            for (const sig of moves) o[sig].disconnect(place);
            o.parentChanged.disconnect(rewire);
        }
        wired = [];
    }
    function rewire() {
        unwire();
        if (!wanted) return;
        const list = [];
        const up = (it) => {
            for (let o = it; o; o = o.parent) {
                if (list.indexOf(o) >= 0) break;
                list.push(o);
                for (const sig of moves) o[sig].connect(place);
                o.parentChanged.connect(rewire);
            }
        };
        up(bd);
        if (src) up(src);
        wired = list;
        place();
    }
    onSrcChanged: rewire()
    onWidthChanged: place()
    onHeightChanged: place()
    onPadChanged: place()
    Connections { target: bd.src; ignoreUnknownSignals: true; function onWidthChanged() { bd.place() } function onHeightChanged() { bd.place() } }
    Component.onCompleted: rewire()
    Component.onDestruction: unwire()

    // the capture: what's under the area (and a blur's reach around it), each layer from its own
    // place, in their order, drawn small (1/coarse) into one texture. Live: a picture playing, a
    // page scrolling under it, and the blur changes with it.
    Item {
        id: cap
        width: bd.area.width; height: bd.area.height
        visible: false
        layer.enabled: bd.shows
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(bd.area.width / bd.coarse)), Math.max(1, Math.ceil(bd.area.height / bd.coarse)))
        layer.smooth: true
        Repeater {
            model: bd.shows ? bd.layers : []
            ShaderEffectSource {
                required property Item modelData
                readonly property bool rooted: modelData !== bd.source        // a child of the root: offset by its place
                z: rooted ? modelData.z : 0
                width: bd.area.width; height: bd.area.height
                sourceItem: modelData
                sourceRect: Qt.rect(bd.area.x - (rooted ? modelData.x : 0), bd.area.y - (rooted ? modelData.y : 0), bd.area.width, bd.area.height)
                textureSize: Qt.size(Math.max(1, Math.ceil(bd.area.width / bd.coarse)), Math.max(1, Math.ceil(bd.area.height / bd.coarse)))
                visible: modelData.visible
                smooth: true
                live: true
                hideSource: false
            }
        }
    }
    // the blurred copy, cut to this item, drawn into a texture (not on screen by itself)
    Item {
        id: blurred
        anchors.fill: parent
        visible: false
        clip: true
        layer.enabled: bd.shows
        MultiEffect {
            x: -bd.pad; y: -bd.pad
            width: cap.width; height: cap.height
            source: cap
            autoPaddingEnabled: false
            blurEnabled: true
            blur: bd.amount
            blurMax: bd.blurMax
            // ×0.72, as Hyprland's blur brightness: bright things behind stay readable under text,
            // dark ones keep their colour (an additive brightness would crush them to black)
            colorization: 0.28
            colorizationColor: "black"
            saturation: 0.15
        }
    }
    readonly property bool shows: wanted && !!bd.src && bd.width > 0 && bd.height > 0
    // how faded it is: a popup's own fade, or the card's
    readonly property real fade: (follow && follow.opacity !== undefined ? follow.opacity : 1) * (parent ? parent.opacity : 1)
    // ...and put in place of what's under it, not over it: blending off, the copy's pixels (alpha
    // too) replace the window's. Where the content behind is clear, the window is left clear there,
    // and the compositor's own blur of the desktop shows through; the sharp original is never left
    // showing under the tint (a dark-mode page is only its light text over clear glass, and a blurred
    // copy laid over it covered nothing). While fading it blends as usual: replacing at part strength
    // would open a see-through hole in the window.
    ShaderEffect {
        anchors.fill: parent
        visible: bd.shows
        property var source: blurred
        blending: bd.fade < 0.999
    }
}
