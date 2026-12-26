import QtQuick
import Shade
import ShadeOffice

// Text throughout the document: found and replaced, fonts that are not there, boxes that run on into
// each other, and whether it can be read on what is behind it.
Column {
    id: s
    required property var app
    readonly property var art: app.art
    readonly property var t: art.type || null
    spacing: Theme.s3
    readonly property var missing: app.missing
    readonly property string now: app.doc.name + ":" + app.doc.step + app.art.id
    onNowChanged: later.restart()
    Timer { id: later; interval: 300; onTriggered: s.look() }
    Component.onCompleted: look()
    function look() { behind() }
    // ── against what is behind it
    property string under: ""
    function behind() { if (!s.art.text) { under = ""; return } app.engine.ask("under", {}, (v, e) => under = e.length || !v ? "" : typeof v === "string" ? v : v.color || "") }
    function light(hex) { const c = Qt.color(hex), f = (v) => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b) }
    readonly property string ink: app.fill.charAt(0) === "#" ? app.fill : ""
    readonly property real ratio: { if (!under.length || !ink.length) return 0; const a = light(ink), b = light(under); return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05) }

    Part {
        nested: true
        visible: s.ratio > 0
        icon: "circle-half"
        text: "Text Contrast"
        context: s.ratio.toFixed(1) + " : 1"
        Item {
            width: parent.width; height: Theme.px(40)
            Rectangle { id: smp; width: Theme.px(56); height: parent.height; radius: Theme.rControl; color: s.under.length ? s.under : "transparent"; border.width: 1; border.color: Theme.hair; Txt { anchors.centerIn: parent; text: "Aa"; color: s.ink.length ? s.ink : "transparent"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy } }
            Txt { anchors.left: smp.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.Wrap; font.pixelSize: Theme.fsSmall; text: s.ratio >= 7 ? "WCAG AAA: excellent contrast." : s.ratio >= 4.5 ? "WCAG AA: sufficient at all sizes." : s.ratio >= 3 ? "Sufficient for large text only. Small text needs 4.5." : "Insufficient contrast. Adjust the text or background color." ; color: s.ratio >= 4.5 ? Theme.textBody : Theme.orange }
        }
    }
    Part {
        nested: true
        visible: !!s.t
        icon: "=threadtextareas"
        text: "Threaded Text"
        fold: true
        key: "studio-threads"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Select several type areas to thread overflow text through them."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Acts {
            of: [{ text: "Thread Text Areas", id: "text.thread.create", enabled: s.art.count > 1 }, { text: "Add Threaded Area", enabled: s.art.count === 1 && !!s.t && s.t.on === "area", add: true }, { text: "Release Selection", id: "text.thread.releaseSelection" }, { text: "Remove Threading", tip: "Each area keeps its visible text", id: "text.thread.remove" }]
            onPicked: (i, m) => {
                if (!m.add) { s.app.vec(m.id); return }
                s.app.ask("nextBox");
            }
        }
    }
    Part {
        nested: true
        icon: "list-magnifying-glass"
        text: "Find and Replace"
        fold: true
        key: "studio-replace"
        property bool exact: false
        property bool words: false
        id: find
        function go(count) { s.app.ask("swapText", { find: what.text, replace: by.text, matchCase: exact, wholeWord: words, count: count }, (v) => s.app.say(v.count === 0 ? "“" + what.text + "” was not found" : v.count + (v.count === 1 ? " match" : " matches") + (count ? "" : " changed"), v.count ? "done" : undefined)) }
        Field { id: what; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Find"; Accessible.name: "Find"; onAccepted: if (text.length) find.go(true) }
        Field { id: by; width: parent.width; implicitHeight: Theme.px(28); placeholder: "Replace with"; Accessible.name: "Replace with"; onAccepted: if (what.text.length) find.go(false) }
        SwitchLine { name: "Match Case"; on: find.exact; onToggled: (v) => find.exact = v }
        SwitchLine { name: "Find Whole Word"; on: find.words; onToggled: (v) => find.words = v }
        Row { spacing: Theme.s2; Button { compact: true; text: "Count Matches"; enabled: what.text.length > 0; onClicked: find.go(true) } Button { compact: true; kind: "primary"; text: "Replace All"; enabled: what.text.length > 0; onClicked: find.go(false) } }
    }
    Part {
        nested: true
        visible: s.missing.length > 0
        icon: "warning"
        text: "Missing Fonts"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Missing fonts are substituted. Choose a replacement to apply throughout."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: s.missing.length
            delegate: Column {
                required property int index
                readonly property var m: s.missing[index] || ({ family: "", style: "" })
                width: parent.width
                spacing: Theme.px(3)
                Txt { text: parent.m.family + (parent.m.style ? " " + parent.m.style : ""); textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong; width: parent.width; elide: Text.ElideRight }
                Drop { width: parent.width; anchors.verticalCenter: undefined; implicitHeight: Theme.px(28); options: Qt.fontFamilies(); placeholder: "Replacement font"; onPicked: (i, v) => s.app.ask("swapFont", { from: { family: parent.m.family }, to: { family: v } }, () => s.app.lookForFonts()) }
            }
        }
    }
}
