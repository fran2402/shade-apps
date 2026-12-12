import QtQuick

// A short message at the bottom of whatever it's placed in: show("…") or show("…", "warn").
// Kinds: "info" (primary edge), "warn" (orange), "done" (green). Click to dismiss.
Rectangle {
    id: toast
    property string message
    property string kind: "info"
    readonly property color edge: kind === "warn" ? Theme.orange : kind === "done" ? Theme.green : Theme.primary
    function show(m, k) { message = m; kind = k || "info"; hide.restart() }

    visible: hide.running
    z: 100
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    anchors.bottom: parent ? parent.bottom : undefined
    anchors.bottomMargin: Theme.px(48)
    width: Math.min((parent ? parent.width : 400) - Theme.s4 * 2, row.implicitWidth + Theme.s3 * 2)
    height: row.implicitHeight + Theme.s2 * 2
    radius: Theme.rounding
    color: Theme.panelSolid
    border.width: Theme.borderWidth
    border.color: edge
    Timer { id: hide; interval: 4500 }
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
        Text {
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
    MouseArea { anchors.fill: parent; onClicked: hide.stop() }
}
