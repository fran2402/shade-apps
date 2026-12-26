import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// A dropdown: shows the current choice; a click opens the list in a glass popup.
// options: strings or { text, value, sub }; picked(index, value).
Rectangle {
    id: d
    property var options: []
    property string current: ""
    property string placeholder: "Select"
    property bool searchable: options.length > 12
    signal picked(int index, var value)

    function label(o) { return typeof o === "string" ? o : (o.text || "") }
    function val(o) { return typeof o === "string" ? o : (o.value !== undefined ? o.value : o.text) }

    implicitWidth: Math.max(Theme.px(180), cur.implicitWidth + Theme.px(44))
    implicitHeight: Theme.control
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    radius: Theme.rControl
    color: area.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.18)
    border.width: 1
    border.color: pop.opened ? Theme.primary : Theme.line
    opacity: enabled ? 1 : 0.45
    Txt {
        id: cur
        text: d.current.length ? d.current : Theme.cap(d.placeholder)
        color: d.current.length ? Theme.textPrimary : Theme.textFaint
        elide: Text.ElideRight
        font.pixelSize: Theme.fsBody
        font.weight: Theme.wStrong
        anchors.left: parent.left
        anchors.leftMargin: Theme.px(10)
        anchors.right: caret.left
        anchors.rightMargin: Theme.s2
        anchors.verticalCenter: parent.verticalCenter
    }
    Icon {
        id: caret
        name: "caret-down"
        size: Theme.px(12)
        color: Theme.textFaint
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { filter.text = ""; pop.open(); if (d.searchable) filter.input.forceActiveFocus() }
    }
    Popup {
        id: pop
        y: d.height + Theme.px(4)
        width: Math.max(d.width, Theme.px(240))
        padding: Theme.px(6)
        contentItem: Column {
            spacing: Theme.px(4)
            Field {
                id: filter
                visible: d.searchable
                width: parent.width
                icon: "magnifying-glass"
                placeholder: "Search"
                onAccepted: { const m = list.model; if (m.length) { d.picked(m[0].i, d.val(m[0].o)); pop.close() } }
                onEscaped: pop.close()
            }
            ListView {
                id: list
                width: parent.width
                height: Math.min(contentHeight, Theme.px(320))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                model: {
                    const q = filter.text.toLowerCase();
                    const out = [];
                    for (let i = 0; i < d.options.length; i++) {
                        const o = d.options[i];
                        if (!q.length || d.label(o).toLowerCase().indexOf(q) >= 0) out.push({ i: i, o: o });
                    }
                    return out;
                }
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool on: d.label(modelData.o) === d.current
                    width: ListView.view.width
                    height: Theme.px(30)
                    radius: Theme.rControl
                    color: on ? Theme.selBg : row.containsMouse ? Theme.inner : "transparent"
                    Txt {
                        text: d.label(modelData.o)
                        color: on ? Theme.textPrimary : Theme.textBody
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fsBody
                        font.weight: on ? Theme.wStrong : Theme.wBody
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(10)
                        anchors.right: chk.left
                        anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Icon { id: chk; visible: on; name: "check"; size: Theme.px(13); color: Theme.primary; anchors.right: parent.right; anchors.rightMargin: Theme.px(10); anchors.verticalCenter: parent.verticalCenter }
                    MouseArea { id: row; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { d.picked(modelData.i, d.val(modelData.o)); pop.close() } }
                }
            }
        }
    }
}
