import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Connect to a server through GVfs: SFTP, SMB, FTP, WebDAV. Addresses are kept, passwords never.
Popup {
    id: box
    property bool busy: false
    property string error
    property string question
    property var choices: []
    property var recent: []
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(440)
    modal: true
    closePolicy: C.Popup.CloseOnEscape
    function ask() {
        error = question = ""; busy = false;
        recent = Store.list("files/servers");
        pass.text = "";
        open();
        address.input.forceActiveFocus();
        address.input.selectAll();
    }
    function commit() {
        if (busy || !address.text.trim().length) return;
        error = question = "";
        busy = true;
        Ops.connectServer(address.text, user.text.trim(), pass.text);
    }
    onClosed: { if (busy) Ops.answerServer(0); busy = false; pass.text = "" }
    Connections {
        target: Ops
        enabled: box.busy
        function onOpened(path) { box.busy = false; Store.pushRecent("files/servers", address.text.trim(), 5); box.close() }
        function onServerFailed(message) { box.busy = false; box.question = ""; box.error = message }
        function onServerAsks(question, choices) { box.question = question; box.choices = choices }
    }
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; icon: "network"; text: "Connect to server" }
        Field { id: address; width: parent.width; icon: "globe"; placeholder: "Server address"; onAccepted: box.commit(); onEscaped: box.close() }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "SFTP, SMB, FTP and WebDAV addresses, in the form protocol://server/folder."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Row {
            width: parent.width
            spacing: Theme.s2
            Field { id: user; width: (parent.width - Theme.s2) / 2; icon: "user"; placeholder: "User name"; onAccepted: box.commit(); onEscaped: box.close() }
            Field { id: pass; width: (parent.width - Theme.s2) / 2; icon: "lock-simple"; placeholder: "Password"; input.echoMode: TextInput.Password; onAccepted: box.commit(); onEscaped: box.close() }
        }
        Flow {
            visible: box.recent.length > 0 && !box.question.length
            width: parent.width
            spacing: Theme.px(6)
            Repeater {
                model: box.recent
                delegate: Button { required property string modelData; compact: true; icon: "clock-counter-clockwise"; text: modelData; onClicked: address.text = modelData }
            }
        }
        Txt { visible: box.question.length > 0; width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: box.question; color: Theme.orange; font.pixelSize: Theme.fsSmall }
        Flow {
            visible: box.question.length > 0
            width: parent.width
            spacing: Theme.px(6)
            Repeater {
                model: box.choices
                delegate: Button { required property string modelData; required property int index; compact: true; text: modelData; onClicked: { box.question = ""; Ops.answerServer(index + 1) } }
            }
        }
        Txt { visible: box.error.length > 0; width: parent.width; wrapMode: Text.Wrap; text: box.error; color: Theme.red; font.pixelSize: Theme.fsCaption }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "cancel"; onClicked: box.close() }
            Button { compact: true; kind: "primary"; text: box.busy ? "connecting…" : "connect"; enabled: !box.busy && address.text.trim().length > 0; onClicked: box.commit() }
        }
    }
}
