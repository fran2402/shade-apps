import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The whole picture, small, and how close and which way up it is seen.
PanelPage {
    id: page
    required property var app
    readonly property var board: app.board_
    Part {
        icon: "=panelnavigator"
        text: "Navigator"
        Item {
            width: parent.width; height: map.height
            Overview { id: map; anchors.horizontalCenter: parent.horizontalCenter; app: page.app; board: page.board }
        }
        SlideLine { name: "Zoom"; from: Math.log2(0.02); to: 6; step: 0.01; format: (v) => page.app.percent(Math.pow(2, v)); value: Math.log2(page.board.zoom); onMoved: (v) => page.board.zoomTo(Math.pow(2, v)) }
        SlideLine { name: "Rotate View"; from: -180; to: 180; resetTo: 0; bipolar: true; format: (v) => Math.round(v) + "°"; value: page.board.turn; onMoved: (v) => page.board.turnTo(Math.round(v)) }
        Choices {
            columns: 3
            model: [{ text: "Fit", tip: "Fit on Screen", on: page.board.fitted, run: () => page.board.fit() }, { text: "100%", run: () => page.board.zoomTo(1) }, { text: "Flip", tip: "Flips the view horizontally", on: page.board.flipped, run: () => page.board.flipped = !page.board.flipped }]
            onPicked: (i, m) => m.run()
        }
    }
}
