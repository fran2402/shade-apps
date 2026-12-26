import QtQuick
import Shade
import ShadeOffice

// How the picture is looked at: none of it changes the picture.
Popup {
    id: c
    required property var app
    required property var board
    width: Theme.px(288)
    padding: Theme.s3
    contentItem: Column {
        spacing: Theme.s2
        Section { width: parent.width; icon: "eye"; text: "View Options" }
        SlideLine { name: "Rotate"; from: -180; to: 180; resetTo: 0; bipolar: true; format: (v) => Math.round(v) + "°"; value: c.board.turn; onMoved: (v) => c.board.turnTo(Math.round(v)) }
        Choices {
            columns: 3
            model: [{ text: "Flip", tip: "Flips the view horizontally", on: c.board.flipped, run: () => c.board.flipped = !c.board.flipped }, { text: "Rotate 90°", tip: "Rotates the view 90° clockwise", run: () => c.board.turnTo((c.board.turn + 270) % 360 - 180) }, { text: "Reset View", enabled: c.board.turned, run: () => { c.board.flipped = false; c.board.turnTo(0) } }]
            onPicked: (i, m) => m.run()
        }
        SwitchLine { name: "Outline View"; on: c.app.outline; onToggled: (v) => c.app.outline = v }
        SwitchLine { name: "Isolate Vector Layers"; on: c.app.solo; onToggled: (v) => c.app.solo = v }
        SwitchLine { name: "Before / After"; on: c.board.before; onToggled: (v) => c.board.before = v }
        SwitchLine { name: "Navigator"; on: c.app.overview; onToggled: (v) => c.app.overview = v }
        SwitchLine { name: "Second Window"; on: c.app.second; onToggled: (v) => c.app.second = v }
        SwitchLine { name: "Rulers"; on: c.app.rulers; onToggled: (v) => c.app.rulers = v }
        SwitchLine { name: "Contextual Task Bar"; on: c.app.taskBar; onToggled: (v) => c.app.taskBar = v }
        SwitchLine { name: "Grid"; on: c.app.mesh; onToggled: (v) => c.app.mesh = v }
        SwitchLine { name: "Notes"; on: c.app.notes; onToggled: (v) => c.app.notes = v }
        Label { name: "Light" }
        Loader { width: parent.width; active: c.opened; height: Theme.px(84); sourceComponent: Histogram { app: c.app } }
    }
}
