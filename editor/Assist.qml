import QtQuick
import Shade

// The editor's local AI (Settings → Local AI → Editor), over the writing area:
//   ghost text: after a pause at the end of a paragraph the model offers the rest of the sentence,
//     faint and orchid after the cursor; Tab takes it, typing goes on without it, Esc lets it go;
//   rewrite: on a selection, shorter · clearer · explain. The answer waits in a card under the
//     selection; "replace" puts it in, nothing changes until then.
Item {
    id: as
    required property var area              // the TextArea
    property int revision: 0                // of the text (its textChanged also comes when it is only drawn anew)
    property string ghost: ""
    property int ghostAt: -1
    property int ghostJob: 0
    property var card: null                 // {kind, busy, text, error, from, to, seconds}
    property int cardJob: 0

    anchors.fill: parent

    // ── ghost text
    readonly property bool ghostOn: Ai.can["edit.ghost"]
    Timer {
        id: pause
        interval: 1400
        onTriggered: as.offer()
    }
    onRevisionChanged: {
        if (ghost.length) clearGhost();
        if (ghostOn && area.activeFocus) pause.restart();
    }
    Connections {
        target: as.area
        function onCursorPositionChanged() { if (as.ghost.length && as.area.cursorPosition !== as.ghostAt) as.clearGhost() }
    }
    function clearGhost() { if (ghostJob) Ai.cancel(ghostJob); ghostJob = 0; ghost = ""; ghostAt = -1 }
    function offer() {
        const pos = area.cursorPosition;
        if (area.selectedText.length) return;
        const before = area.getText(Math.max(0, pos - 2400), pos);
        const after = area.getText(pos, Math.min(area.length, pos + 2));
        // at the end of a paragraph with something written in it, not after a full stop and a break
        const para = before.slice(before.lastIndexOf("\u2029") + 1);
        if (para.trim().length < 40 || /\S/.test(after.replace(/[\u2029\n]/g, "")) || /[\n\u2029]\s*$/.test(before)) return;
        clearGhost();
        const at = pos;
        ghostJob = Ai.chat([{ role: "system", content: "You continue the user's text: write only the next few words (at most one sentence) that would most naturally follow, "
                                                    + "in the same language, voice and style. No quotes, no preamble, nothing else. If the text ends mid-word, finish the word." },
                            { role: "user", content: before.replace(/\u2029/g, "\n") }],
                           { max: 32, temperature: 0.4, ctx: 4096, label: "writing along" }, null,
            function (ok, out) {
                as.ghostJob = 0;
                if (!ok || as.area.cursorPosition !== at || as.area.selectedText.length) return;
                let t = out.replace(/\s+/g, " ").replace(/^["']|["']$/g, "");
                if (!t.trim().length) return;
                // a space between words unless the text ends with one
                if (!/\s$/.test(before) && !/^[\s,.;:!?)]/.test(t)) t = " " + t.trimStart();
                else t = t.trimStart();
                as.ghost = t; as.ghostAt = at;
            });
    }
    function takeGhost() {
        if (!ghost.length) return false;
        const t = ghost, at = ghostAt;
        ghost = ""; ghostAt = -1;
        area.insert(at, t);
        area.cursorPosition = at + t.length;
        return true;
    }

    // the ghost: from the cursor to the column's edge, then a tab keycap
    Item {
        visible: as.ghost.length > 0
        readonly property rect cr: as.area.positionToRectangle(as.ghostAt)
        x: cr.x + Theme.px(1)
        y: cr.y
        width: as.area.width - as.area.rightPadding - x
        height: cr.height
        Text {
            id: gt
            width: Math.min(implicitWidth, parent.width - tabCap.width - Theme.px(8))
            anchors.verticalCenter: parent.verticalCenter
            text: as.ghost
            elide: Text.ElideRight
            color: Theme.ai
            opacity: 0.85
            font: as.area.font
        }
        KeyCaps { id: tabCap; keys: ["tab"]; anchors.left: gt.right; anchors.leftMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter }
    }

    // ── rewrite a selection
    readonly property bool rewriteOn: Ai.can["edit.rewrite"]
    function rewrite(kind) {
        const from = area.selectionStart, to = area.selectionEnd, text = area.selectedText.replace(/\u2029/g, "\n");
        if (!text.trim().length) return;
        if (card && card.busy) Ai.cancel(cardJob);
        const t0 = Date.now();
        const ask = { shorter: "Rewrite this to say the same in fewer words. Keep the language and voice. Only the rewritten text.",
                      clearer: "Rewrite this so it reads clearly and plainly: fix grammar and awkward phrasing, keep the meaning, language and voice. Only the rewritten text.",
                      explain: "Explain this passage plainly in two to four sentences, for the person who is writing it. Write to them as 'you' only if needed." }[kind];
        card = { kind: kind, busy: true, text: "", from: from, to: to };
        const ctx = area.getText(Math.max(0, from - 1200), from).replace(/\u2029/g, "\n");
        cardJob = Ai.chat([{ role: "system", content: ask },
                           { role: "user", content: (ctx.trim().length ? "Context before it (don't rewrite this):\n" + ctx + "\n\n---\n" : "") + text }],
                          { max: Math.max(120, Math.round(text.length / 2)), label: kind === "explain" ? "explaining" : "rewriting" },
            function (sofar) { if (as.card && as.card.busy) as.card = Object.assign({}, as.card, { text: sofar }) },
            function (ok, out) {
                if (!as.card) return;
                as.card = Object.assign({}, as.card, ok ? { busy: false, text: out.trim(), seconds: (Date.now() - t0) / 1000 } : { busy: false, error: out });
            });
    }
    function replaceWith() {
        if (!card || card.busy || card.kind === "explain") return;
        area.remove(card.from, card.to);
        area.insert(card.from, card.text);
        card = null;
        area.forceActiveFocus();
    }

    // the card floats over the text after the selection, the text blurred under it
    Frost {
        source: as.area
        visible: rc.visible
        x: rc.x; y: rc.y; z: 4
        width: rc.width; height: rc.height
        border.width: 0
    }
    AiCard {
        id: rc
        visible: !!as.card
        readonly property rect end: as.card ? as.area.positionToRectangle(as.card.to) : Qt.rect(0, 0, 0, 0)
        x: as.area.leftPadding
        y: end.y + end.height + Theme.s2
        z: 5
        width: as.area.width - as.area.leftPadding - as.area.rightPadding
        icon: !as.card ? "sparkle" : as.card.kind === "explain" ? "lightbulb" : as.card.kind === "shorter" ? "arrows-in-line-vertical" : "magic-wand"
        title: !as.card ? "" : as.card.kind === "explain" ? "explanation" : as.card.kind === "shorter" ? "shorter" : "clearer"
        busy: !!as.card && !!as.card.busy
        busyText: as.card && as.card.kind === "explain" ? "reading it" : "rewriting it"
        text: as.card ? as.card.text || "" : ""
        error: as.card ? as.card.error || "" : ""
        seconds: as.card && as.card.seconds !== undefined ? as.card.seconds : -1
        model: Ai.label(Ai.model("text"))
        closable: !!as.card && !as.card.busy
        onStop: { Ai.cancel(as.cardJob); as.card = null }
        onClosed: as.card = null
        Row {
            visible: !!as.card && !as.card.busy && !as.card.error && as.card.kind !== "explain"
            spacing: Theme.s2
            Button { compact: true; kind: "primary"; icon: "check"; text: "replace"; onClicked: as.replaceWith() }
            Button { compact: true; icon: "x"; text: "keep mine"; onClicked: as.card = null }
        }
    }
}
