import QtQuick
import Shade
import ShadeSheets

// Where a cell's words are typed: over the cell, or in the box in the panel (`where`). Both show the
// same draft; a formula's references have the color their cells are outlined in.
TextEdit {
    id: e
    required property var app
    required property string where
    readonly property bool mine: app.editing && app.from === where
    text: app.editing ? app.draft : (office.state.editing || {}).input || ""
    textFormat: TextEdit.PlainText
    color: Theme.textPrimary
    selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
    font.family: Theme.font; font.styleName: ""; font.weight: Theme.wStrong
    selectByMouse: true
    property bool setting: false
    function show() { setting = true; const t = app.editing ? app.draft : (office.state.editing || {}).input || ""; if (text !== t) text = t; if (mine) cursorPosition = Math.min(length, app.caret); setting = false }
    onTextChanged: if (!setting && mine) app.change(text, cursorPosition)
    onCursorPositionChanged: if (!setting && mine && text === app.draft) app.caret = cursorPosition
    Connections { target: e.app; function onPlaced() { e.show(); if (e.mine && !e.activeFocus) e.forceActiveFocus() } function onEditingChanged() { e.show() } }
    Connections { target: office.state; function onValueChanged(k) { if (k === "editing" && !e.app.editing) e.show() } }
    Component.onCompleted: show()
    FormulaInk { document: e.textDocument; refs: (office.state.editing || {}).refs || []; colors: e.app.refInks }

    // ── functions whose name begins like the word at the caret
    readonly property string word: { if (!mine || app.draft.charAt(0) !== "=") return ""; const m = app.draft.slice(0, app.caret).match(/(?:^|[^A-Za-z0-9_.$"])([A-Za-z][A-Za-z0-9.]*)$/); return m && !/^\d/.test(m[1]) ? m[1].toUpperCase() : "" }
    readonly property var offers: word.length && !dismissed ? app.sheet.functions.filter(f => f.name.indexOf(word) === 0).sort((a, b) => a.name.length - b.name.length).slice(0, 6) : []
    property int offer: 0
    property bool dismissed: false
    onWordChanged: { offer = 0; dismissed = false }
    // the function the caret is inside of
    readonly property var inside: {
        if (!mine || app.draft.charAt(0) !== "=") return null;
        let depth = 0; const t = app.draft;
        for (let i = app.caret - 1; i >= 0; i--) {
            if (t[i] === ")") depth++;
            else if (t[i] === "(" && depth-- === 0) { const m = t.slice(0, i).match(/([A-Za-z][A-Za-z0-9.]*)$/); return m ? app.sheet.functions.find(f => f.name === m[1].toUpperCase()) || null : null }
        }
        return null;
    }
    function take(f) { const n = word.length; app.put(f.name + "(", app.caret - n, app.caret) }
    // F4: B2, $B$2, B$2, $B2 and round again
    function pin() {
        if (!mine || app.draft.charAt(0) !== "=") return;
        const refs = /(\$?)\b([A-Za-z]{1,3})(\$?)(\d+)\b(?!\()/g;
        for (let m; (m = refs.exec(app.draft)) !== null;) {
            if (app.caret < m.index || app.caret > m.index + m[0].length) continue;
            const c = m[1].length > 0, r = m[3].length > 0;
            app.put(!c && !r ? "$" + m[2] + "$" + m[4] : c && r ? m[2] + "$" + m[4] : r ? "$" + m[2] + m[4] : m[2] + m[4], m.index, m.index + m[0].length);
            return;
        }
    }
    Keys.onPressed: (k) => {
        const ctrl = (k.modifiers & Qt.ControlModifier) !== 0, shift = (k.modifiers & Qt.ShiftModifier) !== 0, alt = (k.modifiers & Qt.AltModifier) !== 0;
        k.accepted = true;
        if (offers.length && k.key === Qt.Key_Tab) take(offers[offer]);
        else if (offers.length && k.key === Qt.Key_Down) offer = (offer + 1) % offers.length;
        else if (offers.length && k.key === Qt.Key_Up) offer = (offer + offers.length - 1) % offers.length;
        else if (k.key === Qt.Key_Escape) { if (offers.length) dismissed = true; else app.cancel() }
        else if (k.key === Qt.Key_Return || k.key === Qt.Key_Enter) { if (alt) insert(cursorPosition, "\n"); else if (ctrl) app.commit("", false, true); else app.commit("Return", shift) }
        else if (k.key === Qt.Key_Tab || k.key === Qt.Key_Backtab) app.commit("Tab", k.key === Qt.Key_Backtab);
        else if (app.quick && where === "cell" && !app.pointing && !ctrl && [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].indexOf(k.key) >= 0) app.commit({ [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down", [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right" }[k.key]);
        else if (k.key === Qt.Key_F4) pin();
        else k.accepted = false;
    }
}
