import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// One line of text to give: a name for something new, a new name, a pattern, a password.
Popup {
    id: box
    property string title
    property string note
    property string action
    property string error
    property bool secret: false
    property string placeholder
    property bool mayBeEmpty: false
    signal done(string name)
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(400)
    modal: true
    function begin(name, selectStem) {
        error = "";
        field.text = name;
        open();
        field.input.forceActiveFocus();
        const dot = name.lastIndexOf(".");
        if (selectStem && dot > 0) field.input.select(0, dot); else field.input.selectAll();
    }
    onClosed: if (secret) field.text = ""
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; text: box.title }
        Txt { visible: box.note.length > 0; width: parent.width; wrapMode: Text.Wrap; text: box.note; color: Theme.textMuted }
        Field {
            id: field
            width: parent.width
            placeholder: box.placeholder
            input.echoMode: box.secret ? TextInput.Password : TextInput.Normal
            onAccepted: if (text.trim().length || box.mayBeEmpty) box.done(text)
            onEscaped: box.close()
            input.onTextChanged: box.error = ""
        }
        Txt { visible: box.error.length > 0; width: parent.width; wrapMode: Text.Wrap; text: box.error; color: Theme.red; font.pixelSize: Theme.fsCaption }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "cancel"; onClicked: box.close() }
            Button { compact: true; kind: "primary"; text: box.action; enabled: box.mayBeEmpty || field.text.trim().length > 0; onClicked: box.done(field.text) }
        }
    }
}
