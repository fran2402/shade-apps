import QtQuick
import Shade
import ShadeOffice

// Choosing a color: how rich and how light in the field, which one on the track, or typed.
// show(item, "#rrggbb", none, (value, last) => …): beside the item; "" is no color at all.
Popup {
    id: c
    property real h: 0
    property real s: 0
    property real v: 0
    property bool canBeNone: false
    property bool none: false
    property var tell: null
    property var recent: Store.list("studio/colors")
    readonly property string hex: String(Qt.hsva(h, s, v, 1))
    width: Theme.px(252)
    padding: Theme.s3
    function take(t) {
        if (String(t).indexOf("#") !== 0) return;      // (none, a gradient or a pattern: the last color stays)
        const q = Qt.color(t);
        // (gray has no hue, black no richness: they stay what they were)
        if (q.hsvHue >= 0 && q.hsvSaturation > 0) h = q.hsvHue;
        if (q.hsvValue > 0) s = q.hsvSaturation;
        v = q.hsvValue;
    }
    function show(item, now, noneToo, then) {
        tell = null;
        canBeNone = noneToo;
        none = !now.length;
        if (now.length) take(now);
        tell = then;
        const p = item.mapToItem(parent, 0, 0), left = p.x > parent.width / 2;
        x = left ? p.x - width - Theme.s3 : p.x + item.width + Theme.s2;
        y = Math.max(Theme.s2, Math.min(parent.height - implicitHeight - Theme.s2, p.y - Theme.s4));
        open();
    }
    function say(last) { none = false; if (tell) tell(hex, last) }
    onClosed: { if (!none) recent = Store.pushRecent("studio/colors", hex, 16); tell = null }
    contentItem: Column {
        spacing: Theme.s2
        Item {
            id: field
            width: parent.width
            height: Theme.px(150)
            activeFocusOnTab: true
            Accessible.role: Accessible.ColorChooser
            Accessible.name: "Saturation and brightness"
            Keys.onPressed: (e) => {
                const d = e.modifiers & Qt.ShiftModifier ? 0.1 : 0.01;
                if (e.key === Qt.Key_Left) c.s = Math.max(0, c.s - d); else if (e.key === Qt.Key_Right) c.s = Math.min(1, c.s + d);
                else if (e.key === Qt.Key_Up) c.v = Math.min(1, c.v + d); else if (e.key === Qt.Key_Down) c.v = Math.max(0, c.v - d);
                else return;
                e.accepted = true;
                c.say(true);
            }
            Rectangle { anchors.fill: parent; radius: Theme.rControl; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "white" } GradientStop { position: 1; color: Qt.hsva(c.h, 1, 1, 1) } } }
            Rectangle { anchors.fill: parent; radius: Theme.rControl; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "black" } } }
            Rectangle { visible: field.activeFocus; anchors.fill: parent; radius: Theme.rControl; color: "transparent"; border.width: Theme.selOutline; border.color: Theme.primary }
            Rectangle {
                x: c.s * parent.width - width / 2; y: (1 - c.v) * parent.height - height / 2
                width: Theme.px(14); height: width; radius: width / 2
                color: c.hex
                border.width: Theme.px(2); border.color: "white"
                Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.6) }
            }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.CrossCursor
                function go(m, last) { c.s = Math.max(0, Math.min(1, m.x / width)); c.v = 1 - Math.max(0, Math.min(1, m.y / height)); c.say(last) }
                onPressed: (m) => go(m, false)
                onPositionChanged: (m) => go(m, false)
                onReleased: (m) => go(m, true)
            }
        }
        Slide {
            id: hue
            width: parent.width
            bare: true
            wheel: false
            discrete: false
            text: "hue"
            trackH: Theme.px(24)
            from: 0; to: 360; step: 1
            slices: 36
            slice: Component { Rectangle { color: Qt.hsva(((parent.v || 0) % 360) / 360, 1, 1, 1) } }
            format: (v) => Math.round(v) + "°"
            onMoved: (v) => { c.h = v / 360; c.say(false) }
            onDone: (v) => { c.h = v / 360; c.say(true) }
            Binding { target: hue; property: "value"; value: c.h * 360; when: !hue.pressed }
        }
        Column {
            id: codes
            width: parent.width
            spacing: Theme.px(4)
            property string way: Store.value("studio/way", "Hex")
            readonly property color q: c.hex
            // (what it is made of, as each way says it; CMYK without a paper's profile)
            readonly property var parts: {
                const r = q.r, g = q.g, b = q.b, k = 1 - Math.max(r, g, b), p = (v) => Math.round(v * 100);
                return way === "RGB" ? [["R", Math.round(r * 255)], ["G", Math.round(g * 255)], ["B", Math.round(b * 255)]]
                     : way === "HSL" ? [["H", Math.round(c.h * 360)], ["S", p(q.hslSaturation)], ["L", p(q.hslLightness)]]
                     : way === "CMYK" ? [["C", k < 1 ? p((1 - r - k) / (1 - k)) : 0], ["M", k < 1 ? p((1 - g - k) / (1 - k)) : 0], ["Y", k < 1 ? p((1 - b - k) / (1 - k)) : 0], ["K", p(k)]] : [];
            }
            function put(i, v) {
                const n = parts.map(a => a[1]), cap = (x, m) => Math.max(0, Math.min(m, x));
                n[i] = v;
                if (way === "RGB") c.take(Qt.rgba(cap(n[0], 255) / 255, cap(n[1], 255) / 255, cap(n[2], 255) / 255, 1));
                else if (way === "HSL") { c.take(Qt.hsla(cap(n[0], 360) % 360 / 360, cap(n[1], 100) / 100, cap(n[2], 100) / 100, 1)); if (i === 0) c.h = cap(v, 360) / 360 }
                else { const f = (x) => (1 - cap(x, 100) / 100) * (1 - cap(n[3], 100) / 100); c.take(Qt.rgba(f(n[0]), f(n[1]), f(n[2]), 1)) }
                c.say(true);
            }
            Seg { width: parent.width; fill: true; raw: true; implicitHeight: Theme.px(26); model: ["Hex", "RGB", "HSL", "CMYK"].map(t => ({ text: t })); currentIndex: ["Hex", "RGB", "HSL", "CMYK"].indexOf(codes.way); onActivated: (i) => { codes.way = ["Hex", "RGB", "HSL", "CMYK"][i]; Store.setValue("studio/way", codes.way) } }
            Pairs { visible: codes.parts.length > 0; columns: Math.max(1, codes.parts.length); model: codes.parts.map(p => ({ name: p[0], value: p[1] })); onTyped: (i, v) => codes.put(i, v) }
            Field {
                id: hexField
                visible: codes.way === "Hex"
                width: parent.width; implicitHeight: Theme.px(26)
                Accessible.name: "The color as a hex code"
                Binding { target: hexField; property: "text"; value: c.none ? "" : c.hex.toUpperCase(); when: !hexField.input.activeFocus }
                onAccepted: { let t = text.trim().replace(/^#?/, "#"); if (/^#[0-9a-f]{3}$/i.test(t)) t = "#" + t[1] + t[1] + t[2] + t[2] + t[3] + t[3]; if (/^#[0-9a-f]{6}$/i.test(t)) { c.take(t); c.say(true) } text = c.hex.toUpperCase() }
            }
        }
        Inks {
            custom: false
            colors: c.recent.length ? c.recent : ["#ffffff", "#d7dae0", "#5c6370", "#000000", "#e06c75", "#d19a66", "#e5c07b", "#98c379", "#56b6c2", "#61afef", "#4a5596", "#c678dd", "#8f3f70", "#7d4c1a", "#1f7a62", "#23758f"]
            current: c.none ? "" : c.hex
            none: c.canBeNone ? "none" : ""
            onPicked: (t) => { if (t.length) { c.take(t); c.say(true) } else { c.none = true; if (c.tell) c.tell("", true) } }
        }
    }
}
