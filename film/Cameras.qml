import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The cameras of the clip at the playhead, side by side: click one to cut to it there, with Ctrl to
// use it for the whole piece.
Item {
    id: c
    required property var app
    property var grid: ({ cells: [], cols: 2, rows: 2, page: 0, pages: 1 })
    readonly property int side: grid.cols || 2
    function read() { app.look("multicam.grid", {}, (v) => c.grid = v || c.grid) }
    Component.onCompleted: { read(); readSt() }
    Component.onDestruction: if (taking) app.run("multicam.recordStop", { time: Math.round(app.now) })
    Connections { target: c.app; function onNowChanged() { if (!c.app.playing) c.read() } }
    Rectangle { anchors.fill: parent; color: "black" }
    Shot { anchors.fill: parent; office: c.app.engine; key: "cameras"; arg: ({ draw: "cameras", w: Math.round(parent.width * Screen.devicePixelRatio), h: Math.round(parent.height * Screen.devicePixelRatio) }) }
    Repeater {
        model: c.grid.cells || []
        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property int n: modelData.cell !== undefined ? modelData.cell : index
            x: n % c.side * width; y: Math.floor(n / c.side) * height
            width: c.width / c.side; height: c.height / (c.grid.rows || c.side)
            Rectangle { anchors.fill: parent; anchors.margins: Theme.px(1); color: "transparent"; border.width: cell.modelData.active ? Theme.px(3) : ma.containsMouse ? 1 : 0; border.color: cell.modelData.active ? Theme.primary : "white" }
            Rectangle { x: Theme.px(6); y: Theme.px(6); width: nm.width + Theme.s2; height: Theme.px(18); radius: Theme.px(3); color: Qt.rgba(0, 0, 0, 0.6); Txt { id: nm; anchors.centerIn: parent; text: cell.modelData.camera + (cell.modelData.name ? "  " + cell.modelData.name : ""); color: "white"; font.pixelSize: Theme.fsCaption } }
            Accessible.role: Accessible.Button
            Accessible.name: "Camera " + cell.modelData.camera
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: (e) => c.app.run(e.modifiers & Qt.ControlModifier ? "multicam.switchAngle" : "multicam.cutToCamera", { camera: cell.modelData.camera }, c.read) }
        }
    }
    property var st: ({ audioFollowsVideo: false, recorder: ({ recording: false }) })
    function readSt() { app.look("multicam.inspect", {}, (v) => { if (c) c.st = v }) }
    readonly property bool taking: st.recorder && st.recorder.recording === true
    function take() {
        const a = app, t = Math.round(a.now);
        if (taking) { a.stop(); a.run("multicam.recordStop", { time: t }, () => { c.readSt(); c.read() }) }
        else a.run("multicam.recordStart", { time: t }, () => { c.readSt(); a.play("program", 1, { at: t }) });
    }
    Row {
        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: Theme.px(6); spacing: Theme.px(4)
        Button { compact: true; icon: c.taking ? "stop" : "record"; kind: c.taking ? "danger" : "plain"; text: c.taking ? "stop" : "record multicam cuts"; tip: "click a camera or press 1 to 9 to cut to it"; onClicked: c.take() }
        Button {
            id: opt
            compact: true; icon: "gear-six"; tip: "multicam options"
            onClicked: { const a = c.app, L = a.switches.multicam; a.menuAt(opt, 0, 0, [["auto", "automatic grid"], ["2x2", "2 × 2 grid"], ["3x3", "3 × 3 grid"], ["4x4", "4 × 4 grid"]].map(x => ({ text: x[1], icon: String(L).toLowerCase() === x[0] ? "check" : "squares-four", run: () => a.run("multicam.gridLayout", { layout: x[0] }, c.read) })).concat([null,
                { text: "audio follows video", icon: a.switches.audioFollows ? "check" : "", run: () => a.run("multicam.audioFollowsVideo", { enabled: !a.switches.audioFollows }, c.readSt) },
                { text: "use topmost selected clip", icon: a.switches.topDown ? "check" : "", run: () => a.run("multicam.selectionTopDown", { enabled: !a.switches.topDown }, c.read) },
                { text: "adjust playback quality automatically", icon: "gauge", run: () => a.run("multicam.autoAdjustQuality", {}, (v) => a.say(v.enabled ? "automatic playback quality on" : "automatic playback quality off", "done")) },
                { text: "edit cameras…", icon: "sliders-horizontal", run: () => a.fill("multicam.editCameras") }])) }
        }
    }
    SmallButton { visible: (c.grid.pages || 1) > 1; anchors.right: parent.right; anchors.rightMargin: Theme.px(26); anchors.bottom: parent.bottom; icon: "caret-left"; tip: "previous cameras"; onClicked: c.app.run("multicam.page", { page: c.grid.page > 0 ? "prev" : c.grid.pages - 1 }, c.read) }
    SmallButton { visible: (c.grid.pages || 1) > 1; anchors.right: parent.right; anchors.bottom: parent.bottom; icon: "caret-right"; tip: "next cameras"; onClicked: c.app.run("multicam.page", { page: (c.grid.page || 0) + 1 >= c.grid.pages ? 0 : "next" }, c.read) }
}
