import QtQuick

// The box a slider's value stands in. Click it to type another (`editable`): the value is selected,
// Enter or a click elsewhere takes what is typed, Esc leaves it as it was. typed(numbers, text): the
// numbers in it, so a unit may stay or go.
Rectangle {
    id: b
    property string text
    property bool editable: true
    property string name                    // what it is the value of, for a screen reader
    property color ink: Theme.textPrimary
    property real size: Theme.fsBody
    readonly property bool editing: edit.active
    signal typed(var numbers, string text)

    implicitWidth: Math.max(Theme.px(56), rt.implicitWidth + Theme.px(18))
    implicitHeight: Theme.px(24)
    radius: Theme.rControl
    color: Qt.rgba(0, 0, 0, 0.22)
    border.width: editing || ma.containsMouse ? 1 : 0
    border.color: editing ? Theme.primary : Theme.line

    function open() { if (editable && enabled) edit.active = true }
    // take: whether what was typed counts
    function close(take) {
        if (!edit.active) return;
        const t = edit.item.text, had = edit.item.activeFocus, back = edit.back;
        edit.active = false;
        if (had && back) back.forceActiveFocus();
        if (!take || t === edit.was) return;
        const n = (t.replace(/[−–]/g, "-").replace(/,/g, ".").match(/[-+]?\d*\.?\d+/g) || []).map(Number);
        b.typed(n, t.trim());
    }
    Keys.onPressed: (e) => { if (editing && e.key !== Qt.Key_Tab && e.key !== Qt.Key_Backtab) e.accepted = true }      // (nor go on to the slider)
    onVisibleChanged: if (!visible) close(false)

    Txt { id: rt; anchors.centerIn: parent; visible: !b.editing; text: b.text; color: b.ink; font.weight: Theme.wStrong; font.pixelSize: b.size }
    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: b.editable
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        onClicked: b.open()
        Accessible.role: Accessible.Button
        Accessible.name: Theme.cap("type " + (b.name.length ? b.name : "a value"))
        Accessible.onPressAction: b.open()
    }
    Loader {
        id: edit
        property Item back: null            // who had the keys
        property string was
        anchors.fill: parent
        active: false
        sourceComponent: TextInput {
            text: b.text
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            leftPadding: Theme.px(4); rightPadding: Theme.px(4)
            color: b.ink
            selectionColor: Theme.soft(Theme.primary, 0.35)
            selectedTextColor: b.ink
            font.family: Theme.font
            font.styleName: ""
            font.weight: Theme.wStrong
            font.pixelSize: b.size
            selectByMouse: true
            clip: true
            Accessible.name: Theme.cap(b.name)
            Component.onCompleted: {
                edit.was = text = b.text;              // (no longer bound: it is being typed in)
                const w = b.Window.window;
                edit.back = w ? w.activeFocusItem : null;
                forceActiveFocus();
                selectAll();
            }
            onAccepted: b.close(true)
            onActiveFocusChanged: if (!activeFocus) Qt.callLater(b.close, true)
            Keys.onEscapePressed: b.close(false)
            // the app's own keys wait
            Keys.onShortcutOverride: (e) => e.accepted = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        }
    }
    // a press anywhere else takes it, and goes on to what it was meant for
    MouseArea {
        parent: b.editing && b.Window.window ? b.Window.window.contentItem : b
        visible: b.editing
        anchors.fill: parent
        z: 1e6
        acceptedButtons: Qt.AllButtons
        onPressed: (m) => {
            m.accepted = false;
            const p = mapToItem(b, m.x, m.y);
            if (!b.contains(Qt.point(p.x, p.y))) b.close(true);
        }
        onWheel: (w) => w.accepted = false
    }
}
