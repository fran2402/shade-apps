import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeStudio

// Actions as a grid of their own icons (see Signs), each named by its tip. of: [{ text, tip, mark, on, enabled, … }];
// `mark`: the icon of another name. picked(index, entry), as Choices. An entry with a command (`vec`, or `id`) that
// can't be used now is dimmed, and its tip says why.
Choices {
    id: a
    property var of: []
    readonly property var app: Window.window
    readonly property var list: Array.from(of || []).filter(m => !!m)      // (null: an action that isn't for this)
    readonly property var asked: list.map(m => m.vec ? "vec:" + m.vec : String(m.id || "")).filter(i => i.indexOf(".") > 0)
    readonly property string now: visible && app && app.moment !== undefined && asked.length ? app.moment + asked.join() : ""
    onNowChanged: if (now.length) app.askCan(asked)
    Component.onCompleted: if (now.length) app.askCan(asked)
    readonly property var cannot: app && app.cannot ? app.cannot : ({})
    flat: true
    columns: 6
    model: Signs.of(list.map(m => { const why = cannot[m.vec ? "vec:" + m.vec : m.id]; return why === undefined || m.enabled === false ? m : Object.assign({}, m, { enabled: false, tip: why.length ? app.plain(why) : m.tip }) }))
}
