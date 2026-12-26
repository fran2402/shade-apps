import QtQuick
import Shade
import ShadeOffice

// What others said and changed: gone through one after the other, taken or not.
PanelPage {
    id: page
    required property var app
    readonly property var changes: office.state.changes || []
    readonly property var notes: office.state.comments || []
    readonly property var threads: notes.filter(c => c.parent === null)
    function settle(id, m) { office.ask("go", { pos: m.start }); app.run(id, {}); app.back() }
    Part {
        icon: "chat-circle-text"
        text: "comments"
        context: page.threads.length ? page.threads.filter(t => !t.resolved).length + " open" : ""
        Rectangle {
            width: parent.width
            height: words.height + Theme.px(12)
            radius: Theme.rControl
            color: Theme.inner
            border.width: 1; border.color: words.activeFocus ? Theme.primary : Theme.line
            TextEdit {
                id: words
                x: Theme.px(8); y: Theme.px(6)
                width: parent.width - 2 * x
                wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
                font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall
                Accessible.name: "New comment"
                function send() { const t = text.trim(); if (t.length) page.app.run("review.newComment", { text: t }, () => { words.text = ""; page.app.back() }) }
                Keys.onPressed: (e) => { if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) { e.accepted = true; send() } else if (e.key === Qt.Key_Escape) { e.accepted = true; page.app.back() } }
                Txt { visible: !words.length; text: "Comment on the selection"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            }
        }
        Button { compact: true; text: "comment"; tip: "Ctrl+Enter"; enabled: words.text.trim().length > 0; onClicked: words.send() }
        Repeater {
            model: page.threads
            delegate: ListRow {
                required property var modelData
                icon: modelData.resolved ? "check-circle" : "chat-circle"
                ink: modelData.resolved ? Theme.textFaint : Theme.textPrimary
                text: modelData.text
                note: modelData.author + (page.notes.some(n => n.parent === modelData.id) ? " · " + page.notes.filter(n => n.parent === modelData.id).length + " more" : "")
                onClicked: page.app.goTo(modelData.anchor)
                tools: [
                    SmallButton { icon: modelData.resolved ? "arrow-counter-clockwise" : "check"; tip: modelData.resolved ? "reopen" : "resolve"; onClicked: page.app.run("review.resolveComment", { id: modelData.id, value: !modelData.resolved }) },
                    SmallButton { icon: "trash"; tip: "delete"; onClicked: page.app.run("review.deleteComment", { id: modelData.id }) }
                ]
            }
        }
    }
    Part {
        icon: "pencil-line"
        text: "changes"
        context: page.changes.length ? String(page.changes.length) : ""
        SwitchLine { name: "track changes"; on: page.app.doc.tracking === true; onToggled: (v) => page.app.run("review.trackChanges", { value: v }) }
        Repeater {
            model: page.changes.slice(0, 200)
            delegate: ListRow {
                required property var modelData
                icon: modelData.kind === "insert" ? "plus" : modelData.kind === "delete" ? "minus" : "paint-roller"
                text: modelData.text.length ? modelData.text : modelData.kind
                note: modelData.author
                strong: false
                onClicked: page.app.goTo(modelData.start)
                tools: [
                    SmallButton { icon: "check"; tip: "accept"; onClicked: page.settle("review.accept", modelData) },
                    SmallButton { icon: "x"; tip: "reject"; onClicked: page.settle("review.reject", modelData) }
                ]
            }
        }
        SwitchLine { visible: page.changes.length > 0; name: "show markup"; on: page.app.doc.markup === true; onToggled: (v) => page.app.run("review.markup", { value: v ? "allMarkup" : "noMarkup" }) }
        Choices { visible: page.changes.length > 0; columns: 2; model: [{ text: "accept all", id: "review.acceptAll" }, { text: "reject all", id: "review.rejectAll" }]; onPicked: (i, m) => page.app.run(m.id, {}) }
        Choices { list: true; columns: 1; model: [{ text: "compare documents…", icon: "square-split-horizontal", tip: "marks the differences as tracked changes" }]; onPicked: page.app.choose("open", ["--title", "compare with", "--accept", "compare", "--filters", JSON.stringify([{ name: "Documents", globs: page.app.openGlobs }]), page.app.here], (p) => page.app.run("review.compare", { path: p }, () => page.app.say("Differences marked as tracked changes", "done"))) }
    }
    Part {
        id: spell
        icon: "=checkspelling"
        text: "spelling"
        property var now: null
        property bool looked: false
        function next() { page.app.run("review.spelling", {}, (v) => { looked = true; now = v && v.text ? v : null; if (now) office.ask("mark", { start: now.start, end: now.end }) }) }
        function settle(id, p) { page.app.run(id, p, () => next()) }
        Txt { visible: spell.now !== null; width: parent.width; elide: Text.ElideRight; text: spell.now ? spell.now.text : ""; textFormat: Text.PlainText; color: Theme.red; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Txt { visible: spell.looked && spell.now === null; text: "No spelling errors found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Choices { visible: spell.now !== null && (spell.now.suggestions || []).length > 0; columns: 2; raw: true; model: spell.now ? (spell.now.suggestions || []).slice(0, 6).map(w => ({ text: w })) : []; onPicked: (i, m) => spell.settle("review.applySuggestion", { text: m.text }) }
        Choices { columns: 2; model: spell.now ? [{ text: "ignore", id: "" }, { text: "add to dictionary", id: "add" }] : [{ text: "check spelling", id: "" }]; onPicked: (i, m) => { if (m.id.length) { page.app.learn(spell.now.text); spell.settle("review.addToDictionary", { word: spell.now.text }) } else spell.next() } }
        Label { name: "language of selection" }
        Choices { columns: 2; raw: true; model: [["English, US", "en-US"], ["English, UK", "en-GB"], ["Español", "es-ES"], ["Català", "ca-ES"], ["Français", "fr-FR"], ["Deutsch", "de-DE"]].map(k => ({ text: k[0], k: k[1], on: page.app.fmt.lang === k[1] })); onPicked: (i, m) => { page.app.run("review.language", { lang: m.k }); page.app.back() } }
    }
    Part {
        id: count
        icon: "hash"
        text: "word count"
        property var v: null
        function load() { office.run("review.wordCount", {}, (r) => { if (r) v = r }) }
        Component.onCompleted: load()
        Connections { target: page.app; function onDocChanged() { wait.restart() } }
        Timer { id: wait; interval: 600; onTriggered: count.load() }
        Repeater { model: [["pages", "pages"], ["words", "words"], ["characters", "characters"], ["with spaces", "charactersWithSpaces"], ["paragraphs", "paragraphs"], ["lines", "lines"]]; delegate: ListRow { required property var modelData; boxed: true; still: true; text: Theme.cap(modelData[0]); sub: count.v ? Number(count.v[modelData[1]]).toLocaleString(Qt.locale(), "f", 0) : "–" } }
    }
    Part {
        fold: true
        icon: "lock-simple"
        text: "restrict editing"
        id: may
        readonly property string now: (office.state.doc || {})["protected"] || "none"
        // (what is protected already is opened first: from one kind to another at one press)
        function set(k) {
            if (k === now) return;
            const on = () => page.app.run("review.restrict", { mode: k }, () => page.app.say("Restriction applies the next time the file is opened", "done"));
            if (now === "none") on(); else page.app.run("review.restrict", { stop: true }, () => k === "none" ? page.app.say("Restriction removed", "done") : on());
        }
        Choices { columns: 2; model: [["no restriction", "none"], ["read only", "readOnly"], ["comments only", "comments"], ["tracked changes", "trackedChanges"]].map(k => ({ text: k[0], k: k[1], on: may.now === k[1] })); onPicked: (i, m) => may.set(m.k) }
    }
}
