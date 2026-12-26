import QtQuick
import Shade

// A question the document's fate hangs on: what it is, and an answer per button.
// ask(title, text, [{ text, kind, run }]). Esc leaves everything as it is. With `secret`, a password is
// typed first and handed to run. Return gives the primary answer, never one that loses something.
Popup {
    id: c
    property string title
    property string text
    property var answers: []
    property bool secret: false
    readonly property bool told: answers.length === 1 && answers[0].told === true      // nothing to decide
    function ask(t, x, a, s) { title = t; text = x; answers = a; secret = s === true; word.text = ""; open() }
    readonly property var usual: answers.find(a => a.kind === "primary") || null
    function settle(a) { if (!a) return; const w = word.text; if (secret && !w.length) return; close(); word.text = ""; a.run(w) }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 3) : 0
    width: Theme.px(400)
    padding: Theme.s4
    modal: true
    dim: false
    background: Frost { follow: c; deep: true }
    onOpened: if (secret) word.input.forceActiveFocus()
    contentItem: Column {
        spacing: Theme.s2
        Keys.onReturnPressed: c.settle(c.usual)
        Keys.onEnterPressed: c.settle(c.usual)
        focus: true
        Txt { width: parent.width; wrapMode: Text.Wrap; text: c.title; textFormat: Text.PlainText; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
        Txt { visible: text.length > 0; width: parent.width; wrapMode: Text.Wrap; text: c.text; textFormat: Text.PlainText; color: Theme.textBody; lineHeight: 1.25 }
        Field { id: word; visible: c.secret; width: parent.width; icon: "lock"; placeholder: "Password"; input.echoMode: TextInput.Password; onAccepted: c.settle(c.usual); onEscaped: c.close() }
        Item { width: 1; height: Theme.s1 }
        Row {
            anchors.right: parent.right
            spacing: Theme.s2
            Button { visible: !c.told; text: "cancel"; onClicked: c.close() }
            Repeater {
                model: c.answers
                delegate: Button { required property var modelData; text: modelData.text; kind: modelData.kind || "plain"; onClicked: c.settle(modelData) }
            }
        }
    }
}
