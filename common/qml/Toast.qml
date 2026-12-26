import QtQuick
import QtQuick.Controls.Basic as T

// A short message at the bottom of whatever it's placed in: show("…") or show("…", "warn").
// Kinds: "info" (primary edge), "warn" (orange), "done" (green). Click to dismiss. A popup (the
// overlay) on the shared frosted surface, so it blurs what it floats over; it never takes focus.
T.Popup {
    id: toast
    property string message
    property string kind: "info"
    readonly property color edge: kind === "warn" ? Theme.orange : kind === "done" ? Theme.green : Theme.primary
    function show(m, k) { message = m; kind = k || "info"; hide.restart(); open() }

    focus: false
    modal: false
    closePolicy: T.Popup.NoAutoClose
    z: 100
    padding: 0
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height - height - Theme.px(48) : 0
    width: Math.min((parent ? parent.width : 400) - Theme.s4 * 2, row.implicitWidth + Theme.s3 * 2)
    height: row.implicitHeight + Theme.s2 * 2
    background: Frost { follow: toast; border.color: toast.edge }
    Timer { id: hide; interval: 4500; onTriggered: toast.close() }
    contentItem: Item {
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s2
        Icon {
            name: toast.kind === "warn" ? "warning-circle" : toast.kind === "done" ? "check-circle" : "info"
            size: Theme.px(15)
            color: toast.edge
            anchors.verticalCenter: parent.verticalCenter
        }
        Txt {
            text: toast.message
            width: Math.min(implicitWidth, (toast.parent ? toast.parent.width : 400) - Theme.px(120))
            elide: Text.ElideRight
            color: Theme.textPrimary
            font.family: Theme.font
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsBody
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea { anchors.fill: parent; onClicked: { hide.stop(); toast.close() } }
    }
}
