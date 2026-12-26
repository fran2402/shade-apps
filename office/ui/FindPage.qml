import QtQuick
import Shade

// Finding and replacing, the same in every office app.
PanelPage {
    id: page
    required property var app
    property int count: -1
    property bool exact: false
    property bool whole: false
    readonly property var how: ({ matchCase: exact, wholeWord: whole })
    function start() { what.input.forceActiveFocus(); what.input.selectAll(); if (what.text.length) look() }
    function look() { if (what.text.length) app.finder.find(what.text, how, (n) => page.count = n); else { count = -1; app.finder.find("", how, () => {}) } }
    onHowChanged: if (what.text.length) look()
    Component.onDestruction: app.finder.find("", how, () => {})
    Part {
        icon: "magnifying-glass"
        text: "find"
        context: page.count < 0 ? "" : page.count === 0 ? "no matches" : page.count + (page.count === 1 ? " match" : " matches")
        Field {
            id: what
            width: parent.width
            icon: "magnifying-glass"
            placeholder: "Find"
            onTextChanged: soon.restart()
            onAccepted: { if (soon.running) { soon.stop(); page.look() } else page.app.finder.step(1) }
            onEscaped: page.app.back()
            Timer { id: soon; interval: 180; onTriggered: page.look() }
        }
        Choices {
            columns: 2
            model: [{ text: "previous", icon: "", tip: "Shift+F3", enabled: page.count > 0 }, { text: "next", tip: "F3", enabled: page.count > 0 }]
            onPicked: (i) => page.app.finder.step(i ? 1 : -1)
        }
        SwitchLine { name: "match case"; on: page.exact; onToggled: (v) => page.exact = v }
        SwitchLine { name: page.app.finder.whole || "whole words"; on: page.whole; onToggled: (v) => page.whole = v }
    }
    Part {
        icon: "swap"
        text: "replace"
        Field { id: by; width: parent.width; placeholder: "Replace with"; onAccepted: one(); onEscaped: page.app.back(); function one() { page.app.finder.replace(what.text, text, false, page.how, () => page.look()) } }
        Choices {
            columns: 2
            model: [{ text: "replace", enabled: page.count > 0 }, { text: "replace all", enabled: page.count > 0 }]
            onPicked: (i) => { if (!i) by.one(); else page.app.finder.replace(what.text, by.text, true, page.how, (n) => { page.app.say(n + (n === 1 ? " match" : " matches") + " replaced", "done"); page.look() }) }
        }
    }
}
