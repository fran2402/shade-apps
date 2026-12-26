import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Everything about one item: where and when, owner and permissions, the app that opens its kind, checksums.
Popup {
    id: box
    property string path
    property var d: ({})
    property var item: ({})
    property int mode: 0
    property var apps: []
    property string algorithm: "sha256"
    property string sum
    property bool summing: false
    readonly property bool link: !!d.target
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(500)
    modal: true
    function ask(p, info) {
        path = p; item = info; d = Ops.details(p); mode = d.mode || 0;
        apps = info.isDir ? [] : Ops.appsFor(p);
        sum = ""; summing = false; expected.text = ""; inside.on = false;
        open();
    }
    Connections {
        target: Ops
        function onChecksumReady(path, algorithm, hex) {
            if (path !== box.path || algorithm !== box.algorithm) return;
            box.summing = false;
            box.sum = hex.length ? hex : "Could not read the file";
        }
    }
    readonly property string typed: expected.text.trim().toLowerCase()

    component Fact: Item {
        property string label
        property string value
        visible: value.length > 0
        width: parent.width
        height: Theme.px(24)
        Txt { text: parent.label; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.68; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: parent.value; color: Theme.textPrimary }
    }
    component Bits: Item {
        property string label
        property int shift
        width: parent.width
        height: Theme.controlSm
        Txt { text: parent.label; color: Theme.textMuted; width: parent.width * 0.38; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Repeater {
                model: [["Read", 4], ["Write", 2], [box.item.isDir ? "Access" : "Execute", 1]]
                delegate: Chip {
                    required property var modelData
                    readonly property int bit: modelData[1] << shift
                    text: modelData[0]
                    interactive: !!box.d.canChange
                    on: (box.mode & bit) !== 0
                    implicitHeight: Theme.px(26)
                    onToggled: (now) => { box.mode = now ? box.mode | bit : box.mode & ~bit; on = Qt.binding(() => (box.mode & bit) !== 0) }
                }
            }
        }
    }
    contentItem: Column {
        spacing: Theme.s2
        Section { width: parent.width; icon: "info"; text: "Properties" }
        Txt { width: parent.width; text: box.d.name || box.path; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Column {
            width: parent.width
            Fact { label: "Kind"; value: Theme.cap(box.item.kind || "") }
            Fact { label: "Media type"; value: box.item.isDir ? "" : box.d.mime || "" }
            Fact { label: "Location"; value: Fmt.tilde(box.d.location || "") }
            Fact { label: "Link target"; value: box.d.target || "" }
            Fact { label: "Size"; value: box.item.isDir ? "" : Fmt.size(box.item.size) + " (" + Number(box.item.size || 0).toLocaleString(Qt.locale("en_US"), "f", 0) + " bytes)" }
            Fact { label: "Created"; value: Theme.cap(Fmt.whenLong(box.d.created)) }
            Fact { label: "Modified"; value: Theme.cap(Fmt.whenLong(box.d.modified)) }
            Fact { label: "Accessed"; value: Theme.cap(Fmt.whenLong(box.d.accessed)) }
        }
        Divider { width: parent.width }
        Section { width: parent.width; text: "Permissions"; context: box.mode.toString(8).padStart(3, "0") }
        Bits { label: "Owner · " + (box.d.owner || ""); shift: 6 }
        Bits { label: "Group · " + (box.d.group || ""); shift: 3 }
        Bits { label: "Others"; shift: 0 }
        Item {
            visible: !!box.item.isDir && !!box.d.canChange
            width: parent.width
            height: Theme.controlSm
            Txt { text: "Apply to enclosed items"; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Toggle { id: inside; anchors.right: parent.right }
        }
        Txt { visible: !box.d.canChange; text: "Only the owner can change the permissions."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Divider { visible: !box.item.isDir; width: parent.width }
        Item {
            visible: !box.item.isDir
            width: parent.width
            height: Theme.control
            Txt { text: "Default application"; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Drop {
                anchors.right: parent.right
                width: Theme.px(260)
                enabled: box.apps.length > 0
                placeholder: box.apps.length ? "None" : "No applications found"
                options: box.apps.map(a => ({ text: a.name, value: a.id }))
                current: { const a = box.apps.find(x => x.isDefault); return a ? a.name : "" }
                onPicked: (i, id) => { Ops.setDefaultApp(id, box.path); box.apps = Ops.appsFor(box.path) }
            }
        }
        Divider { visible: !box.item.isDir; width: parent.width }
        Section { visible: !box.item.isDir; width: parent.width; text: "Checksum" }
        Row {
            visible: !box.item.isDir
            width: parent.width
            spacing: Theme.s2
            Seg {
                id: kinds
                readonly property var ids: ["md5", "sha1", "sha256", "sha512"]
                height: Theme.controlSm
                raw: true
                model: [{ text: "MD5" }, { text: "SHA-1" }, { text: "SHA-256" }, { text: "SHA-512" }]
                currentIndex: ids.indexOf(box.algorithm)
                onActivated: (i) => { box.algorithm = ids[i]; box.sum = ""; box.summing = false }
            }
            Button { compact: true; text: box.summing ? "calculating…" : "calculate"; enabled: !box.summing; onClicked: { box.summing = true; box.sum = ""; Ops.checksum(box.path, box.algorithm) } }
        }
        Item {
            visible: box.sum.length > 0
            width: parent.width
            height: sumText.implicitHeight + Theme.s2
            Txt { id: sumText; anchors.left: parent.left; anchors.right: copyIt.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.WrapAnywhere; text: box.sum; font.pixelSize: Theme.fsSmall }
            IconButton { id: copyIt; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; compact: true; icon: "copy"; tip: "Copy checksum"; onClicked: Ops.copyText(box.sum) }
        }
        Field {
            id: expected
            visible: box.sum.length > 0
            width: parent.width
            icon: !box.typed.length ? "equals" : box.typed === box.sum ? "check-circle" : "x-circle"
            placeholder: "Compare with"
            border.color: !box.typed.length ? Theme.line : box.typed === box.sum ? Theme.green : Theme.red
            onEscaped: box.close()
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "close"; onClicked: box.close() }
            Button {
                compact: true; kind: "primary"; text: "apply"
                visible: !!box.d.canChange
                enabled: box.mode !== box.d.mode || inside.on
                onClicked: { Ops.setMode([box.path], box.mode, inside.on); box.d = Ops.details(box.path); box.mode = box.d.mode; inside.on = false }
            }
        }
    }
}
