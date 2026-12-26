import QtQuick
import Shade
import ShadeSettings

// The color editor, in place (no popup): the color and its hex, the palette roles it can follow,
// a square for saturation (across) and lightness (up), a hue slider, and opacity. `edited(spec)`
// on every committed change ("#rrggbb", "#rrggbbaa" or "role:alpha"), so the desktop follows.
Column {
    id: ce
    property string spec: "#ffffff"
    property bool roles: true
    property bool alpha: true
    property string reset: ""                       // a spec to go back to ("" = none offered)
    signal edited(string spec)
    spacing: Theme.px(10)

    // working values (h in degrees, s l a in 0..1)
    property real h: 0
    property real s: 0
    property real l: 0
    property real a: 1
    property string role: ""
    property bool busy: false                       // dragging: don't reload from `spec`
    readonly property color cur: role.length ? Col.withAlpha(Col.role(role), a) : Col.fromHsl(h, s, l, a)
    readonly property color opaque: Col.withAlpha(cur, 1)

    function load(sp) {
        role = Col.roleOf(sp);
        const c = Col.resolve(sp), hh = Col.hsl(c);
        h = hh[0]; s = hh[1]; l = hh[2]; a = c.a;
    }
    onSpecChanged: if (!busy) load(spec)
    Component.onCompleted: load(spec)
    function out() {
        if (role.length) return role + (a < 0.999 ? ":" + a.toFixed(2) : "");
        return Col.hex(Col.fromHsl(h, s, l, alpha ? a : 1), alpha);
    }
    function commit() { busy = false; edited(out()) }
    // leave a role for a color of its own, starting from what the role looks like now
    function own() {
        busy = true;
        if (!role.length) return;
        const hh = Col.hsl(Col.role(role));
        h = hh[0]; s = hh[1]; l = hh[2]; role = "";
    }

    // ── the color, its hex, what it follows
    Row {
        width: parent.width
        spacing: Theme.s3
        Checker { width: Theme.px(36); height: width
            Rectangle { anchors.fill: parent; color: ce.cur; radius: Theme.px(3) } }
        Field {
            id: hexIn
            width: Theme.px(124)
            anchors.verticalCenter: parent.verticalCenter
            text: Col.hex(ce.cur, ce.alpha)
            onAccepted: { const t = text.trim(); if (/^#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(t)) { ce.load(t[0] === "#" ? t : "#" + t); ce.commit() } }
        }
        Txt { anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - (rs.visible ? rs.width + Theme.s3 : 0); elide: Text.ElideRight
              text: ce.role.length ? "follows " + ce.role : "your own color"; color: ce.role.length ? Theme.primary : Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Button { id: rs; visible: ce.reset.length > 0 && ce.out() !== ce.reset; compact: true; kind: "plain"; icon: "arrow-counter-clockwise"; text: "reset"
                 anchors.verticalCenter: parent.verticalCenter; onClicked: { ce.load(ce.reset); ce.commit() } }
    }
    // ── palette roles: the color keeps following the wallpaper
    Flow {
        visible: ce.roles
        width: parent.width
        spacing: Theme.px(6)
        Repeater {
            model: Col.roles
            Rectangle {
                id: rr
                required property var modelData
                readonly property bool on: ce.role === modelData[0]
                width: Theme.px(24); height: width; radius: width / 2
                color: Col.role(modelData[0])
                border.width: on ? 2 : 1; border.color: on ? Theme.textPrimary : Theme.hair
                MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { ce.role = rr.modelData[0]; ce.commit() } }
                Tip { target: rm; text: rr.modelData[0] + ": " + rr.modelData[1] }
            }
        }
    }
    // ── saturation across, lightness up
    Item {
        id: plane
        width: parent.width; height: Theme.px(132)
        Rectangle {
            anchors.fill: parent; radius: Theme.rControl
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Col.fromHsl(ce.h, 0, 0.5) }
                GradientStop { position: 1; color: Col.fromHsl(ce.h, 1, 0.5) } }
        }
        Rectangle {
            anchors.fill: parent; radius: Theme.rControl
            gradient: Gradient {
                GradientStop { position: 0; color: "white" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0) }
                GradientStop { position: 0.5001; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 1; color: "black" } }
        }
        Rectangle {
            x: ce.s * plane.width - width / 2; y: (1 - ce.l) * plane.height - height / 2
            width: Theme.px(16); height: width; radius: width / 2
            color: ce.opaque; border.width: 2; border.color: ce.l > 0.6 ? "#222" : "white"
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.CrossCursor; preventStealing: true
            function at(m) { ce.own(); ce.s = Math.max(0, Math.min(1, m.x / width)); ce.l = Math.max(0, Math.min(1, 1 - m.y / height)) }
            onPressed: (m) => at(m)
            onPositionChanged: (m) => { if (pressed) at(m) }
            onReleased: ce.commit()
        }
    }
    ColorTrack { width: parent.width; label: "hue"; most: 360; text: Math.round(ce.h) + "°"; value: ce.h / 360; knob: Col.fromHsl(ce.h, 1, 0.5)
        stops: [0, 1 / 6, 2 / 6, 3 / 6, 4 / 6, 5 / 6, 1].map(x => Col.fromHsl(x * 360, 1, 0.5))
        onMoved: (v) => { ce.own(); ce.h = v * 360 } onReleased: ce.commit() }
    ColorTrack { visible: ce.alpha; width: parent.width; label: "opacity"; text: Math.round(ce.a * 100) + " %"; value: ce.a; knob: ce.cur; checker: true
        stops: [Col.withAlpha(ce.opaque, 0), ce.opaque]
        onMoved: (v) => { ce.busy = true; ce.a = v } onReleased: ce.commit() }
}
