import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// A new archive: its name, format and, for ZIP and 7z, a password.
Popup {
    id: box
    property var paths: []
    readonly property var formats: [{ text: "ZIP", value: "zip" }, { text: "7z", value: "7z" }, { text: "TAR.GZ", value: "tar.gz" },
                                    { text: "TAR.XZ", value: "tar.xz" }, { text: "TAR.ZST", value: "tar.zst" }]
    property int format: 0
    readonly property bool canLock: format < 2
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(440)
    modal: true
    function ask(p) {
        paths = p;
        const one = p[0].split("/");
        const last = one.pop();
        name.text = p.length > 1 ? one.pop() || "Archive" : Fmt.isDir(p[0]) ? last : last.replace(/(.)\.[^.]+$/, "$1");
        pass.text = again.text = "";
        open();
        name.input.forceActiveFocus();
        name.input.selectAll();
    }
    onClosed: pass.text = again.text = ""
    readonly property bool ok: name.text.trim().length > 0 && !name.text.includes("/") && (!canLock || pass.text === again.text)
    function commit() {
        if (!ok) return;
        Ops.compress(paths, { name: name.text.trim(), format: formats[format].value, password: canLock ? pass.text : "" });
        close();
    }
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; icon: "file-zip"; text: "Compress"; context: box.paths.length === 1 ? "" : box.paths.length + " items" }
        Field { id: name; width: parent.width; placeholder: "Name"; onAccepted: box.commit(); onEscaped: box.close() }
        Seg { width: parent.width; fill: true; raw: true; height: Theme.controlSm; model: box.formats; currentIndex: box.format; onActivated: (i) => box.format = i }
        Row {
            visible: box.canLock
            width: parent.width
            spacing: Theme.s2
            Field { id: pass; width: (parent.width - Theme.s2) / 2; icon: "lock-simple"; placeholder: "Password (optional)"; input.echoMode: TextInput.Password; onAccepted: box.commit(); onEscaped: box.close() }
            Field { id: again; width: (parent.width - Theme.s2) / 2; enabled: pass.text.length > 0; opacity: enabled ? 1 : 0.5; placeholder: "Confirm password"; input.echoMode: TextInput.Password; onAccepted: box.commit(); onEscaped: box.close() }
        }
        Txt {
            visible: text.length > 0
            width: parent.width
            wrapMode: Text.Wrap
            text: !box.canLock ? "" : pass.text !== again.text ? "The passwords do not match" : pass.text.length && box.format === 0 ? "File names in a ZIP archive stay visible without the password." : ""
            color: pass.text !== again.text ? Theme.red : Theme.textFaint
            font.pixelSize: Theme.fsCaption
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "cancel"; onClicked: box.close() }
            Button { compact: true; kind: "primary"; text: "compress"; enabled: box.ok; onClicked: box.commit() }
        }
    }
}
