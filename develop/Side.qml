import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeDevelop

// The left column: the whole photo small, looks to start from, and the ways back.
Item {
    id: side
    required property var app
    required property var develop
    // a part asked for by its key: open it and bring it into view
    readonly property string want: app.sideWant
    onWantChanged: go()
    Component.onCompleted: go()
    function go() {
        const part = ({ presets: presets, history: history })[want];
        if (!part) return;
        part.show();
        Qt.callLater(() => { flick.contentY = Math.max(0, Math.min(part.y, flick.contentHeight - flick.height)); side.app.sideWant = "" });
    }

    Flickable {
        id: flick
        anchors.fill: parent
        enabled: side.develop.error.length === 0
        contentHeight: parts.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }
        Column {
            id: parts
            width: flick.width - Theme.px(8)
            Navigator { width: parent.width; app: side.app; develop: side.develop }
            PresetPanel { id: presets; width: parent.width; app: side.app; develop: side.develop }
            Snapshots { width: parent.width; develop: side.develop }
            HistoryPanel { id: history; width: parent.width; develop: side.develop }
        }
    }
}
