import QtQuick

// A time, as a button showing HH:MM; a click opens a clock face (a phone's time picker): pick the
// hour on the dial (outer ring 1–12, inner 13–00), then the minute. picked(minutes since 00:00).
Rectangle {
    id: cp
    property int minutes: 0
    property string tip
    signal picked(int minutes)

    function two(n) { return (n < 10 ? "0" : "") + n }
    function label(m) { return two(Math.floor(m / 60) % 24) + ":" + two(m % 60) }

    implicitWidth: Theme.px(78)
    implicitHeight: Theme.control
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    radius: Theme.rControl
    color: area.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.18)
    border.width: 1
    border.color: pop.opened ? Theme.primary : Theme.line
    opacity: enabled ? 1 : 0.45
    Row {
        anchors.centerIn: parent
        spacing: Theme.px(6)
        Icon { name: "clock"; size: Theme.px(14); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Txt { text: cp.label(cp.minutes); font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { pop.h = Math.floor(cp.minutes / 60) % 24; pop.m = cp.minutes % 60; pop.mode = "hour"; pop.open() }
    }
    Tip { target: area; text: cp.tip }

    Popup {
        id: pop
        property int h: 0
        property int m: 0
        property string mode: "hour"
        y: cp.height + Theme.px(4)
        x: Math.min(0, cp.width - width)
        width: Theme.px(236)
        contentItem: Column {
            spacing: Theme.s3
            // the time; click a half to go back to it
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.px(2)
                Repeater {
                    model: [["hour", pop.h], [":", -1], ["minute", pop.m]]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sep: modelData[1] < 0
                        width: sep ? Theme.px(12) : Theme.px(56)
                        height: Theme.px(44)
                        radius: Theme.rControl
                        color: !sep && pop.mode === modelData[0] ? Theme.selBg : "transparent"
                        Txt {
                            anchors.centerIn: parent
                            text: parent.sep ? ":" : cp.two(modelData[1])
                            color: !parent.sep && pop.mode === modelData[0] ? Theme.primary : Theme.textPrimary
                            font.pixelSize: Theme.fs(26); font.weight: Theme.wHeavy
                        }
                        MouseArea { anchors.fill: parent; enabled: !parent.sep; cursorShape: Qt.PointingHandCursor; onClicked: pop.mode = modelData[0] }
                    }
                }
            }
            Item {
                id: dial
                width: Theme.px(200)
                height: width
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property real r: width / 2
                readonly property real outer: r - Theme.px(18)
                readonly property real inner: r - Theme.px(46)
                // the hand's end, for the hour (24 h: two rings) or the minute
                readonly property real angle: pop.mode === "hour" ? (pop.h % 12) / 12 * 2 * Math.PI : pop.m / 60 * 2 * Math.PI
                readonly property real len: pop.mode === "hour" && (pop.h === 0 || pop.h > 12) ? inner : outer
                Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.rgba(0, 0, 0, 0.22) }
                Canvas {
                    id: hand
                    anchors.fill: parent
                    onPaint: {
                        const c = getContext("2d"); c.reset();
                        const x = dial.r + Math.sin(dial.angle) * dial.len, y = dial.r - Math.cos(dial.angle) * dial.len;
                        c.strokeStyle = String(Theme.primary); c.lineWidth = Math.max(2, Theme.px(2));
                        c.beginPath(); c.moveTo(dial.r, dial.r); c.lineTo(x, y); c.stroke();
                        c.fillStyle = String(Theme.primary);
                        c.beginPath(); c.arc(dial.r, dial.r, Theme.px(3), 0, 2 * Math.PI); c.fill();
                        c.beginPath(); c.arc(x, y, Theme.px(15), 0, 2 * Math.PI); c.fill();
                    }
                    Connections { target: dial; function onAngleChanged() { hand.requestPaint() } function onLenChanged() { hand.requestPaint() } }
                    Connections { target: Theme; function onPrimaryChanged() { hand.requestPaint() } }
                }
                Repeater {
                    // hours: 1–12 outside, 13–00 inside; minutes: every 5 outside
                    model: pop.mode === "hour" ? 24 : 12
                    delegate: Txt {
                        required property int index
                        readonly property bool inside: pop.mode === "hour" && index >= 12
                        readonly property int val: pop.mode === "hour" ? (inside ? (index === 23 ? 0 : index + 1) : index + 1) : index * 5
                        readonly property real a: pop.mode === "hour" ? ((index % 12) + 1) / 12 * 2 * Math.PI : index / 12 * 2 * Math.PI
                        readonly property real rr: inside ? dial.inner : dial.outer
                        readonly property bool here: pop.mode === "hour" ? pop.h === val : pop.m === val
                        x: dial.r + Math.sin(a) * rr - width / 2
                        y: dial.r - Math.cos(a) * rr - height / 2
                        text: inside || pop.mode === "minute" ? cp.two(val) : val
                        color: here ? Theme.primaryInk : inside ? Theme.textMuted : Theme.textPrimary
                        font.pixelSize: inside ? Theme.fsCaption : Theme.fsBody
                        font.weight: here ? Theme.wHeavy : Theme.wStrong
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    function pick(mx, my, final) {
                        const dx = mx - dial.r, dy = my - dial.r;
                        let a = Math.atan2(dx, -dy); if (a < 0) a += 2 * Math.PI;
                        const d = Math.sqrt(dx * dx + dy * dy);
                        if (pop.mode === "hour") {
                            let k = Math.round(a / (2 * Math.PI) * 12) % 12;        // 0 = the 12 position
                            const inside = d < (dial.inner + dial.outer) / 2;
                            pop.h = inside ? (k === 0 ? 0 : k + 12) : (k === 0 ? 12 : k);
                        } else {
                            pop.m = Math.round(a / (2 * Math.PI) * 60) % 60;
                        }
                    }
                    onPressed: (e) => pick(e.x, e.y)
                    onPositionChanged: (e) => { if (pressed) pick(e.x, e.y) }
                    onReleased: { if (pop.mode === "hour") pop.mode = "minute" }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.s2
                Button { compact: true; text: "cancel"; onClicked: pop.close() }
                Button { compact: true; kind: "primary"; text: "set"; onClicked: { cp.minutes = pop.h * 60 + pop.m; cp.picked(cp.minutes); pop.close() } }
            }
        }
    }
}
