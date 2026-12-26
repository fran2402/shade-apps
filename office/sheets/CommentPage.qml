import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var all: office.state.comments || []
    readonly property var here: all.find(c => c.at === app.sel.cell) || null
    function send() { const t = words.text.trim(); if (!t.length) return; app.run(here ? "review.replyComment" : "review.newComment", { cell: app.sel.cell, text: t }, () => { words.text = ""; app.back() }) }
    Component.onCompleted: words.input.forceActiveFocus()
    Part {
        icon: "chat-circle-text"
        text: page.here ? "comment" : "new comment"
        context: page.app.sel.cell
        Repeater {
            model: page.here ? [{ author: page.here.author, text: page.here.text }].concat((page.here.replies || []).map(r => ({ author: r.author || page.here.author, text: r.text === undefined ? String(r) : r.text }))) : []
            delegate: Column {
                required property var modelData
                width: parent.width
                spacing: Theme.px(2)
                Txt { text: modelData.author || "Someone"; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy }
                Txt { width: parent.width; wrapMode: Text.Wrap; text: modelData.text; textFormat: Text.PlainText; color: Theme.textBody; font.pixelSize: Theme.fsSmall; bottomPadding: Theme.px(4) }
            }
        }
        Field { id: words; width: parent.width; placeholder: page.here ? "Reply" : "Comment on " + page.app.sel.cell; onAccepted: page.send(); onEscaped: page.app.back() }
        Choices {
            visible: page.here !== null
            columns: 2
            model: [{ text: page.here && page.here.resolved ? "reopen" : "resolve" }, { text: "delete" }]
            onPicked: (i) => { if (i) page.app.run("review.deleteComment", { cell: page.app.sel.cell }); else page.app.run("review.resolveComment", { cell: page.app.sel.cell, resolved: !page.here.resolved }); page.app.back() }
        }
    }
    Part {
        icon: "list-bullets"
        text: "all comments"
        context: String(page.all.length || "")
        Txt { visible: !page.all.length; text: "No comments yet"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater { model: page.all; delegate: ListRow { required property var modelData; on: modelData.at === page.app.sel.cell; ink: modelData.resolved ? Theme.textFaint : Theme.textPrimary; text: modelData.text; note: (modelData.author || "Someone") + (modelData.resolved ? ", resolved" : ""); sub: modelData.at; onClicked: page.app.goTo(modelData.at) } }
    }
    Part {
        id: spell
        icon: "check-circle"
        text: "spelling"
        property var all: null
        readonly property var now: all && all.length ? all[0] : null
        property var known: []
        function look() { page.app.run("review.spelling", { known: page.app.words.concat(known) }, (v) => { all = v || []; if (all[0]) page.app.goTo(all[0].cell) }) }
        Txt { visible: spell.now !== null; width: parent.width; elide: Text.ElideRight; text: spell.now ? spell.now.word : ""; textFormat: Text.PlainText; color: Theme.red; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Txt { visible: spell.all !== null && spell.now === null; text: "No spelling errors found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { visible: spell.now !== null && (spell.now.suggestions || []).length > 0; columns: 2; raw: true; model: spell.now ? (spell.now.suggestions || []).slice(0, 6).map(w => ({ text: w })) : []; onPicked: (i, m) => page.app.run("review.changeSpelling", { cell: spell.now.cell, word: spell.now.word, to: m.text }, () => spell.look()) }
        Choices { columns: 2; model: spell.now ? [{ text: "ignore" }, { text: "add to dictionary" }] : [{ text: "check spelling" }]; onPicked: (i) => { if (!spell.now) spell.look(); else if (i === 0) { spell.known = spell.known.concat([spell.now.word]); spell.look() } else { page.app.learn(spell.now.word); spell.look() } } }
    }
}
