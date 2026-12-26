import QtQuick
import Shade
import ShadeOffice

PanelPage {
    id: page
    required property var app
    readonly property var all: office.state.comments || []
    property int open: -1
    Component.onCompleted: fresh.input.forceActiveFocus()
    Part {
        icon: "chat-circle-text"
        text: "comments"
        context: String(page.all.length || "")
        Field { id: fresh; width: parent.width; placeholder: "Add a comment"; onEscaped: page.app.back()
                onAccepted: { const t = text.trim(); if (!t.length) return; const b = page.app.sel.boxes[0]; page.app.run("comment.add", { text: t, x: b ? b.x + b.w : 24, y: b ? b.y : 24 + page.all.length * 24 }, () => { fresh.text = ""; page.app.back() }) } }
        Repeater {
            model: page.all
            delegate: Column {
                id: c
                required property var modelData
                required property int index
                width: parent.width
                spacing: Theme.px(4)
                topPadding: Theme.px(4)
                opacity: modelData.resolved ? 0.6 : 1
                Repeater {
                    model: [c.modelData].concat(c.modelData.replies || [])
                    delegate: Column {
                        required property var modelData
                        width: c.width
                        spacing: Theme.px(1)
                        Txt { text: modelData.author || "Someone"; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy }
                        Txt { width: parent.width; wrapMode: Text.Wrap; text: modelData.text; textFormat: Text.PlainText; color: Theme.textBody; font.pixelSize: Theme.fsSmall }
                    }
                }
                Field { visible: page.open === c.index; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Reply"; onVisibleChanged: if (visible) input.forceActiveFocus(); onAccepted: { const t = text.trim(); page.open = -1; if (t.length) page.app.go("comment.reply", { index: c.index, text: t }) } onEscaped: { page.open = -1; page.app.back() } }
                Choices { columns: 3; model: [{ text: "reply" }, { text: c.modelData.resolved ? "reopen" : "resolve" }, { text: "delete" }]; onPicked: (i) => { if (i === 0) page.open = c.index; else if (i === 1) page.app.go("comment.resolve", { index: c.index, resolved: !c.modelData.resolved }); else page.app.go("comment.delete", { index: c.index }) } }
            }
        }
        Txt { visible: !page.all.length; text: "No comments yet"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
    }
    Part {
        id: spell
        icon: "check-circle"
        text: "spelling"
        property var all: null
        readonly property var now: all && all.length ? all[0] : null
        property var known: []
        function look() { page.app.run("review.spelling", { known: page.app.words.concat(known) }, (v) => { all = v || []; const n = all[0]; if (n) office.run("slide.go", { index: n.slide }, () => { if (n.shape !== undefined && n.shape !== null) office.run("selection.select", { id: n.shape }) }) }) }
        Txt { visible: spell.now !== null; width: parent.width; elide: Text.ElideRight; text: spell.now ? spell.now.word : ""; textFormat: Text.PlainText; color: Theme.red; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Txt { visible: spell.all !== null && spell.now === null; text: "No spelling errors found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { visible: spell.now !== null && (spell.now.suggestions || []).length > 0; columns: 2; raw: true; model: spell.now ? (spell.now.suggestions || []).slice(0, 6).map(w => ({ text: w })) : []; onPicked: (i, m) => page.app.run("review.spellingChange", { shape: spell.now.shape, word: spell.now.word, to: m.text, all: true }, () => spell.look()) }
        Choices { columns: 2; model: spell.now ? [{ text: "ignore" }, { text: "add to dictionary" }] : [{ text: "check spelling" }]; onPicked: (i) => { if (!spell.now) spell.look(); else if (i === 0) { spell.known = spell.known.concat([spell.now.word]); spell.look() } else { page.app.learn(spell.now.word); spell.look() } } }
    }
    Part {
        id: acc
        icon: "eye"
        text: "accessibility"
        property var all: null
        readonly property var says: ({ "Missing alternative text": "no alt text", "Missing slide title": "no title" })
        function look() { page.app.run("review.accessibility", {}, (v) => all = v || []) }
        Txt { visible: acc.all !== null && !acc.all.length; text: "No issues found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater { model: (acc.all || []).slice(0, 30); delegate: ListRow { required property var modelData; number: String(modelData.slide + 1); text: modelData.name || "Slide"; note: acc.says[modelData.issue] || modelData.issue; onClicked: office.run("slide.go", { index: modelData.slide }, () => { if (modelData.shape !== undefined) office.run("selection.select", { id: modelData.shape }, () => page.app.tool = "object") }) } }
        Choices { columns: 1; model: [{ text: acc.all === null ? "check accessibility" : "check again" }]; onPicked: acc.look() }
    }
    Part {
        id: diff
        fold: true
        icon: "square-split-horizontal"
        text: "compare"
        property var v: null
        Repeater { model: diff.v ? diff.v.changes.slice(0, 40) : []; delegate: ListRow { required property var modelData; required property int index; number: String((modelData.slide || 0) + 1); text: modelData.onlyIn === "deck" ? "only in this file" : modelData.onlyIn === "file" ? "only in the other file" : "changed"; onClicked: if (modelData.onlyIn !== "file") page.app.toSlide(modelData.slide)
                   tools: SmallButton { icon: "check"; tip: "use the other version"; onClicked: page.app.run("review.accept", { index: index }, () => diff.load()) } } }
        Txt { visible: diff.v !== null && !diff.v.changes.length; text: "No differences found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        function load() { office.run("review.revisions", {}, (r) => v = r) }
        Choices { list: true; columns: 1; model: [{ text: "compare presentations…", icon: "file" }].concat(diff.v ? [{ text: "close comparison", icon: "check" }] : []); onPicked: (i) => i ? page.app.run("review.endCompare", {}, () => diff.v = null) : page.app.choose("open", ["--title", "compare with", "--accept", "compare", "--filters", JSON.stringify([{ name: "Presentations", globs: page.app.openGlobs }]), page.app.here], (p) => page.app.run("review.compare", { path: p }, (r) => diff.v = r)) }
    }
}
