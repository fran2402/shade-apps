import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// A clip on the timeline: a strip of its name, under it its frames or its sound. Drawn only as far
// as it is seen; what the mouse does to it is the timeline's business.
Item {
    id: c
    required property var app
    required property var line
    property var row: ({ kind: "video", n: 1 })      // its track
    property var k: ({ id: 0, name: "", s: 0, d: 0, color: "", kind: "", vol: null })
    property bool video: true
    property bool on: false                 // chosen
    readonly property real head: height >= Theme.px(34) ? Theme.px(16) : height
    readonly property color tone: k.color ? app.tone(k.color) : line.inkOf(row)
    // what is seen of it
    property real lx: 0                     // where it lies in the lanes
    readonly property real from: Math.max(0, -lx)
    readonly property real till: Math.min(width, line.lanesW - lx)
    readonly property real perPx: line.perPx                          // ticks a pixel
    readonly property real speed: Math.abs(k.speed || 1) || 1
    opacity: k.on === false ? 0.42 : 1
    Rectangle {
        anchors.fill: parent; anchors.rightMargin: c.width > 3 ? 1 : 0
        radius: c.width > Theme.px(8) ? Theme.px(3) : 0
        color: c.app.blend(Theme.base, c.tone, 0.2)
        clip: true
        // its frames
        Item {
            id: film
            visible: c.video && c.height > c.head && !c.k.offline
            y: c.head; width: parent.width; height: parent.height - y
            readonly property bool still: c.k.kind === "still" || c.k.hold !== null && c.k.hold !== undefined
            readonly property real tw: Math.max(8, height * (c.k.kind === "title" || !c.app.seq ? 16 / 9 : c.app.seq.w / c.app.seq.h))
            readonly property real span: tw * c.perPx * c.speed
            // times come in steps, so that the same few pictures do while it is zoomed and moved
            readonly property real grain: still ? 1e18 : Math.max(c.app.fd, c.app.second * Math.pow(2, Math.floor(Math.log2(Math.max(1e-3, span / c.app.second)))))
            readonly property int first: Math.floor(Math.max(0, c.from) / tw)
            readonly property int count: visible && c.till > c.from && c.width > 6 ? Math.min(80, Math.ceil(c.till / tw) - first) : 0
            readonly property bool pictured: /^(video|still|generated|sequence|multicam)$/.test(c.k.kind)
            readonly property int tall: height > Theme.px(70) ? 144 : 72
            Repeater {
                model: film.pictured ? film.count : 0
                delegate: Shot {
                    required property int index
                    readonly property int n: film.first + ((index - film.first) % film.count + film.count) % film.count
                    readonly property real into: (n + 0.5) * film.span
                    readonly property real at: film.still ? c.k.hold || c.k["in"] || 0 : Math.max(0, Math.round((c.k["in"] + (c.k.rev ? c.k.d * c.speed - into : into)) / film.grain) * film.grain)
                    x: n * film.tw; width: Math.ceil(film.tw); height: film.height
                    office: c.app.engine
                    key: "thumb/" + c.k.item + (c.k.cam ? "." + c.k.angle : "") + "/" + Math.round(at) + "/" + film.tall
                    arg: ({ draw: "thumb", item: c.k.item, t: Math.round(at), h: film.tall, angle: c.k.cam ? c.k.angle : null })
                }
            }
            Icon { visible: !film.pictured && c.width > Theme.px(30); x: c.from + Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: c.k.kind === "title" ? "text-t" : c.k.kind === "adjustment" ? "circle-half-tilt" : "film-slate"; size: Theme.px(16); color: Theme.soft(Theme.textPrimary, 0.55) }
        }
        // its sound
        Wave {
            visible: !c.video && !c.k.offline && c.till > c.from
            x: c.from; width: Math.max(1, c.till - c.from)
            y: c.height > c.head ? c.head + Theme.px(2) : Theme.px(2); height: Math.max(2, parent.height - y - Theme.px(2))
            office: visible ? c.app.engine : null
            item: c.k.item; stream: c.k.stream || 0
            from: (c.k["in"] + (c.k.rev ? (c.width - c.till) : c.from) * c.perPx * c.speed) / c.app.second
            span: width * c.perPx * c.speed / c.app.second
            backwards: c.k.rev === true
            gain: Math.pow(10, ((c.k.gain || 0) + (c.k.vol && !c.k.vol.keys.length ? c.k.vol.db : 0)) / 20)
            color: c.tone
        }
        // its name
        Rectangle {
            width: parent.width; height: Math.min(parent.height, c.head)
            color: c.app.blend(Theme.base, c.tone, 0.4)
            Row {
                visible: c.width > Theme.px(26)
                x: c.from + Theme.px(6); height: parent.height
                spacing: Theme.px(4)
                Icon { visible: c.k.offline === true; anchors.verticalCenter: parent.verticalCenter; name: "link-break"; size: Theme.px(11); color: Theme.red }
                Icon { visible: c.k.cam === true; anchors.verticalCenter: parent.verticalCenter; name: "squares-four"; size: Theme.px(11); color: Theme.textPrimary }
                Txt {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, c.till - c.from - Theme.px(12) - (extra.visible ? extra.width + Theme.px(4) : 0)))
                    elide: Text.ElideRight
                    text: c.k.name; textFormat: Text.PlainText
                    font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong; color: Theme.textPrimary
                }
                Txt {
                    id: extra
                    readonly property string speed_: Math.abs(c.speed - 1) > 0.001 || c.k.rev ? (c.k.rev ? "−" : "") + Math.round(c.speed * 100) + "%" : ""
                    visible: text.length > 0 && c.width > Theme.px(90)
                    anchors.verticalCenter: parent.verticalCenter
                    text: [c.k.fx ? "fx" : "", speed_, c.k.hold !== null && c.k.hold !== undefined ? "held" : ""].filter(s => s.length).join("  ")
                    font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy; color: Theme.textPrimary; opacity: 0.75
                }
            }
        }
        // how loud: a line, bent where there are keys
        Loader {
            active: !c.video && c.k.vol && c.height > c.head + Theme.px(8) && c.width > Theme.px(10)
            y: c.head; width: parent.width; height: parent.height - y
            sourceComponent: Item {
                id: vl
                readonly property var keys: c.line.draggedKeys(c.k)
                readonly property color ink: c.on ? Theme.textPrimary : Theme.soft(Theme.textPrimary, 0.55)
                function px(t) { const v = (t - c.k["in"]) / c.speed / c.perPx; return c.k.rev ? c.width - v : v }
                Rectangle { visible: !vl.keys.length; x: c.from; width: Math.max(0, c.till - c.from); height: Math.max(1, Theme.px(1)); y: Math.round(c.line.levelY(c.line.draggedLevel(c.k), vl.height)); color: vl.ink }
                Shape {
                    visible: vl.keys.length > 0
                    anchors.fill: parent
                    ShapePath {
                        strokeColor: vl.ink; strokeWidth: Math.max(1, Theme.px(1)); fillColor: "transparent"
                        PathPolyline { path: { const p = vl.keys.map(q => Qt.point(vl.px(q[0]), c.line.levelY(q[1], vl.height))).sort((a, b) => a.x - b.x); return p.length ? [Qt.point(0, p[0].y)].concat(p, [Qt.point(c.width, p[p.length - 1].y)]) : [] } }
                    }
                }
                Repeater { model: vl.keys.length; delegate: Rectangle { required property int index; readonly property var q: vl.keys[index] || [0, 0]; x: vl.px(q[0]) - width / 2; y: c.line.levelY(q[1], vl.height) - height / 2; width: Theme.px(7); height: width; rotation: 45; color: Theme.primary; border.width: 1; border.color: Theme.base } }
            }
        }
        Repeater { model: c.k.marks || []; delegate: Rectangle { required property var modelData; x: ((modelData[0] - c.k["in"]) / c.speed) / c.perPx - width / 2; y: Theme.px(3); width: Theme.px(5); height: Theme.px(9); radius: Theme.px(1); color: c.app.tone(modelData[1]); border.width: 1; border.color: Theme.base } }
    }
    Rectangle { visible: c.on; anchors.fill: parent; anchors.rightMargin: c.width > 3 ? 1 : 0; color: "transparent"; radius: Theme.px(3); border.width: Theme.selOutline; border.color: Theme.primary }
    Accessible.role: Accessible.ListItem
    Accessible.name: c.k.name
    Accessible.selected: c.on
    Accessible.onPressAction: c.app.run("timeline.select", { clips: [c.k.id] })
}
