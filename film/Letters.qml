import QtQuick
import Shade
import ShadeOffice

// Some letters of a title that look different: choose them in the words, then say how.
Column {
    id: l
    required property var app
    property int which: 0
    property string words
    property var runs: []
    readonly property int from: edit.selectionStart
    readonly property int to: edit.selectionEnd
    readonly property bool some: to > from
    readonly property var here: runs.find(r => r.start <= from && from < r.end) || ({})
    function read() { app.look("graphics.list", { clip: app.clip.id }, (v) => { if (!l) return; const y = Array.from(v && v.layers || []).find(x => x.layer === l.which); l.runs = y ? Array.from(y.styles || []) : [] }) }
    function put(o) { app.run("graphics.setCharStyle", { clip: app.clip.id, layer: which, start: from, end: to, style: o }, read) }
    readonly property var it: app.clip
    onItChanged: read()
    onWhichChanged: read()
    Component.onCompleted: read()
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Rectangle {
        width: parent.width; height: edit.implicitHeight + Theme.s4; radius: Theme.rControl; color: Theme.inner
        border.width: 1; border.color: edit.activeFocus ? Theme.primary : Theme.line
        TextEdit { id: edit; anchors.fill: parent; anchors.margins: Theme.s2; readOnly: true; selectByMouse: true; persistentSelection: true; text: l.words; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap; color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsLarge; font.weight: Theme.wBody; Keys.onEscapePressed: { deselect(); l.app.back(true) } }
    }
    Txt { visible: !l.some; text: "Select text to style"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Choices {
        visible: l.some
        columns: 4
        model: [["bold", "text-b", "bold", "fauxBold"], ["italic", "text-italic", "italic", "fauxItalic"], ["underline", "text-underline", "underline", "underline"], ["strikethrough", "text-strikethrough", "strikethrough", "strikethrough"]].map(x => ({ id: x[0], icon: x[1], tip: x[2], on: l.here[x[3]] === true }))
        onPicked: (i, m) => { const o = {}; o[m.id] = !m.on; l.put(o) }
    }
    SlideLine { visible: l.some; name: "size"; from: 6; to: 400; resetTo: NaN; value: l.here.size || 100; onDone: (n) => l.put({ size: n }) }
    SlideLine { visible: l.some; name: "baseline shift"; from: -100; to: 100; bipolar: true; resetTo: 0; value: l.here.baselineShift || 0; onDone: (n) => l.put({ baselineShift: n }) }
    SlideLine { visible: l.some; name: "tracking"; from: -200; to: 1000; resetTo: 0; value: l.here.tracking || 0; onDone: (n) => l.put({ tracking: n }) }
    ColorLine { visible: l.some; app: l.app; name: "color"; current: l.app.hexOf(l.here.fill || [1, 1, 1, 1]); onPicked: (c, last) => { if (last !== false) l.put({ color: c }) } }
    ListRow { visible: l.runs.length > 0; icon: "eraser"; text: l.some ? "Reset selected text" : "Reset all text"; onClicked: l.app.run("graphics.setCharStyle", Object.assign({ clip: l.app.clip.id, layer: l.which, clear: true }, l.some ? { start: l.from, end: l.to } : {}), l.read) }
}
