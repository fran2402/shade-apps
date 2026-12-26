import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The panels down the right edge, as the tools are down the left one: each is a button, clicked again it
// goes. The lower group's stand at the foot. Always one column: they stand closer where the window is
// low, and what still has no room is scrolled to. The names can be shown beside them.
Item {
    id: r
    required property var app
    readonly property bool named: app.dockWide && app.width >= Theme.px(1100)
    readonly property int many: app.dock.filter(p => p !== null).length
    readonly property int gaps: app.dock.length - many
    readonly property real most: Theme.px(named ? 28 : 32)
    readonly property real room: height - (wide.visible ? wide.height : 0) - app.lowers.length * most - Theme.px(18)
    readonly property real each: Math.max(Theme.px(24), Math.min(most, Math.floor((room - gaps * gapH) / many)))
    readonly property real gapH: Theme.px(room < many * most + gaps * Theme.px(9) ? 5 : 9)
    width: Theme.px(named ? 194 : 46)
    component Entry: Item {
        id: e
        property var m: null                // [id, icon, name], or null: a line
        readonly property bool on: m !== null && r.app.panelShown && (r.app.isFoot(m[0]) ? r.app.lower === m[0] : r.app.upper && r.app.page === m[0])
        width: r.width
        height: m ? r.each : r.gapH
        onOnChanged: if (on && !r.app.isFoot(m[0])) Qt.callLater(show)
        function show() { if (y < tray.contentY) tray.contentY = y; else if (y + height > tray.contentY + tray.height) tray.contentY = y + height - tray.height }
        Rectangle { visible: !e.m; anchors.centerIn: parent; width: r.named ? parent.width - Theme.s4 : Theme.px(22); height: 1; color: Theme.line }
        Loader {
            active: !!e.m
            anchors.fill: parent
            sourceComponent: r.named ? row : button
        }
        Component { id: button; RailButton { atRight: true; icon: e.m[1]; tip: e.m[2]; on: e.on; onClicked: r.app.showPage(e.m[0]) } }
        Component { id: row; Item { ListRow { x: Theme.px(4); width: parent.width - 2 * x; height: r.each; icon: e.m[1]; text: e.m[2]; on: e.on; onClicked: r.app.showPage(e.m[0]) } } }
    }
    // there is more this way
    component More: Item {
        id: mo
        property bool up: false
        visible: tray.interactive && (up ? !tray.atYBeginning : !tray.atYEnd)
        anchors.horizontalCenter: parent.horizontalCenter
        width: Theme.px(32); height: Theme.px(14)
        Icon { anchors.centerIn: parent; name: mo.up ? "caret-up" : "caret-down"; size: Theme.px(11); color: ma.containsMouse ? Theme.textPrimary : Theme.textMuted }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tray.contentY = mo.up ? Math.max(0, tray.contentY - tray.height * 0.8) : Math.min(tray.contentHeight - tray.height, tray.contentY + tray.height * 0.8) }
    }
    SmallButton {
        id: wide
        visible: r.app.width >= Theme.px(1100)
        anchors.right: parent.right; anchors.rightMargin: Theme.px(11)
        icon: r.named ? "caret-double-right" : "caret-double-left"
        tip: r.named ? "Collapse Panels to Icons" : "Expand Panel Names"
        onClicked: r.app.dockWide = !r.app.dockWide
    }
    readonly property real top0: wide.visible ? wide.height : 0
    readonly property bool tight: many * each + gaps * gapH > foot.y - top0
    More { up: true; y: r.top0 }
    More { y: foot.y - height }
    Flickable {
        id: tray
        y: r.top0 + (r.tight ? Theme.px(14) : 0)
        width: parent.width
        height: Math.max(0, foot.y - y - (r.tight ? Theme.px(14) : 0))
        contentHeight: col.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        SmoothScroll { flickable: tray }
        Column {
            id: col
            width: parent.width
            Repeater { model: r.app.dock; delegate: Entry { required property var modelData; m: modelData } }
        }
    }
    Column {
        id: foot
        y: parent.height - height - Theme.s1
        width: parent.width
        Item { width: parent.width; height: Theme.px(9); Rectangle { anchors.centerIn: parent; width: parent.width - Theme.s4; height: 1; color: Theme.line } }
        Repeater { model: r.app.lowers; delegate: Entry { required property var modelData; m: modelData } }
    }
}
