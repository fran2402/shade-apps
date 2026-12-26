import QtQuick
import Shade
import ShadeDevelop

// One part of the edit panel: a line to open and close it, and its controls, made only while it is
// open. A dot marks a part that has edits; on the line they can be switched off and on, or taken back.
Column {
    id: f
    required property var develop
    required property string key            // where it is remembered whether it is open
    required property string icon
    required property string text
    property var sections: []               // the engine's names for what `start over` here takes back
    property string eye: ""                 // the engine section the eye switches; "" for none
    property bool changed: false
    property bool startOpen: false
    property bool empty: false              // nothing in it yet: only its line, with `head` where the caret would be
    property Component body
    default property alias head: extras.data
    property bool open: Store.flag("develop/open/" + key, startOpen)
    readonly property bool off: eye.length > 0 && (develop.options.off || []).indexOf(eye) >= 0

    readonly property bool shown: open && !empty
    function flip(on) { open = on; Store.setValue("develop/open/" + key, on) }

    signal reset()
    onReset: {
        develop.begin("Reset " + text);
        for (const s of sections) develop.run("develop.resetSection", { section: s });
        develop.end();
    }

    Item {
        width: f.width
        height: Theme.px(36)
        HoverHandler { id: hover }
        MouseArea {
            id: line
            anchors.fill: parent
            enabled: !f.empty
            hoverEnabled: true
            activeFocusOnTab: true
            cursorShape: Qt.PointingHandCursor
            onClicked: f.flip(!f.open)
            Keys.onReturnPressed: f.flip(!f.open)
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: Theme.px(2); anchors.bottomMargin: Theme.px(2)
                radius: Theme.rControl
                color: line.containsMouse ? Theme.inner : "transparent"
                border.width: line.activeFocus ? Theme.selOutline : 0
                border.color: Theme.primary
            }
        }
        Section {
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(6)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            icon: f.icon; text: f.text
            iconColor: f.off ? Theme.textFaint : Theme.primary
            opacity: f.off ? 0.6 : 1
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Row { id: extras; visible: f.open || f.empty; spacing: Theme.px(2) }
            IconButton {
                compact: true; visible: f.changed && f.sections.length > 0 && (f.open || hover.hovered)
                icon: "arrow-counter-clockwise"; tip: "reset"
                onClicked: f.reset()
            }
            IconButton {
                compact: true; visible: f.eye.length > 0 && (f.off || (f.changed && (f.open || hover.hovered)))
                icon: f.off ? "eye-slash" : "eye"; tip: f.off ? "turn on" : "turn off"
                onClicked: f.develop.run("develop.sectionEnabled", { section: f.eye, enabled: f.off })
            }
            Item {
                visible: f.changed && !f.open && !hover.hovered
                width: Theme.px(18); height: Theme.controlSm
                Rectangle { anchors.centerIn: parent; width: Theme.px(6); height: width; radius: width / 2; color: f.off ? Theme.textFaint : Theme.primary }
            }
            Item {
                visible: !f.empty
                width: Theme.px(24); height: Theme.controlSm
                Icon {
                    id: caret
                    anchors.centerIn: parent
                    name: "caret-right"
                    size: Theme.px(12)
                    color: Theme.textFaint
                    rotation: f.open ? 90 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
    Loader {
        width: f.width
        active: f.shown
        visible: active
        sourceComponent: f.body
        opacity: f.off ? 0.5 : 1
    }
    Item { width: 1; height: f.shown ? Theme.s2 : 0 }
}
