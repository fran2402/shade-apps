import QtQuick
import Shade
import ShadeVideo

// Speed: the shared slider, 0.25× to 4× in steps of 0.05, a mark at normal; double click (or
// Backspace) goes back to 1×, [ and ] step by 0.25. mpv keeps the pitch as it speeds up.
Menu {
    id: menu
    required property var player
    required property var app
    icon: "gauge"
    title: "speed"
    context: "double click: 1×"
    width: Theme.px(320)

    Slide {
        id: sp
        width: parent.width
        icon: "gauge"
        from: 0.25; to: 4; step: 0.05; discrete: false
        resetTo: 1
        marks: [1]
        Binding on value { value: menu.player.speed; when: !sp.pressed }
        format: (v) => menu.app.speedText(v)
        onMoved: (v) => menu.player.speed = Math.round(v * 100) / 100
        onDone: (v) => menu.player.speed = Math.round(v * 100) / 100
    }
}
