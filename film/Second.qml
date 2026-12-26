import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// The film, or all its cameras, filling another screen. Esc or a double-click takes it away.
Window {
    id: s
    required property var app
    readonly property bool cams: app.away === "cameras"
    readonly property real ratio: app.hasSeq && app.seq.h ? app.seq.w / app.seq.h : 16 / 9
    screen: app.awayScreen || Qt.application.screens[0]
    x: screen.virtualX; y: screen.virtualY
    width: screen.width; height: screen.height
    title: "Video Editor: " + (cams ? "multicam view" : "program")
    color: "black"
    visibility: Window.FullScreen
    onClosing: app.away = ""
    Shot {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height * s.ratio); height: width / s.ratio
        office: s.app.engine
        key: s.app.away                     // the same picture as in the window, as large as it is here
        arg: ({ draw: s.cams ? "cameras" : "program", w: Math.round(width * Screen.devicePixelRatio), h: Math.round(height * Screen.devicePixelRatio) })
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.BlankCursor; onDoubleClicked: s.app.away = "" }
    Item { focus: true; Keys.onEscapePressed: s.app.away = "" }
}
