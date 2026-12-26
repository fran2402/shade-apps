import QtQuick
import Shade

// Words over more than one line. done(text) when it is left, or with Ctrl+Enter.
Rectangle {
    id: w
    property string text
    property string placeholder
    signal done(string text)
    height: Math.max(Theme.px(52), edit.implicitHeight + Theme.s4)
    radius: Theme.rControl
    color: Theme.inner
    border.width: 1; border.color: edit.activeFocus ? Theme.primary : Theme.line
    onTextChanged: if (!edit.activeFocus) edit.text = text
    function keep() { if (edit.text !== w.text) w.done(edit.text) }
    TextEdit {
        id: edit
        anchors.fill: parent; anchors.margins: Theme.s2
        text: w.text
        wrapMode: TextEdit.Wrap; selectByMouse: true
        color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
        font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody
        onActiveFocusChanged: if (!activeFocus) w.keep()
        Keys.onEscapePressed: { text = w.text; focus = false }
        Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ControlModifier) { w.keep(); focus = false } else e.accepted = false }
        Txt { visible: !edit.text.length; text: w.placeholder; color: Theme.textFaint }
    }
}
