import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Left column: places (and pinned folders, each with its own icon), drives with their free space,
// linked folders (Nextcloud over rclone, sshfs, servers), phones (KDE Connect: a click opens their
// files), saved searches, tags, and the trash at the bottom. A drive that isn't mounted is mounted by
// a click (an encrypted one asks for its passphrase); its button unmounts or ejects it.
Item {
    id: side
    property string current: ""            // the folder shown, to mark its place
    property string currentTag: ""
    signal go(string path)
    signal showTag(string tag)
    property bool recent: false
    signal showRecent()
    property var searches: []               // saved: [{ name, path, query, filter }]
    property var search: null
    signal showSearch(var search)
    signal removeSearch(var search)
    signal serverAsked()
    signal unlockAsked(string object, string name)
    signal newTab(string path)              // a middle click
    signal iconAsked(string path, real x, real y)     // a pin's icon was clicked: pick another
    signal dropped(var urls, string path, bool copy)
    property string opening: ""             // the phone being mounted
    Connections {
        target: Ops
        function onPhoneOpened(path) { side.opening = ""; side.go(path) }
        function onError() { side.opening = "" }
    }

    component Row_: Rectangle {
        id: r
        property string icon
        property string text
        property string trailing
        property color trailingColor: Theme.textFaint
        property bool here: false
        property string dropPath: ""
        property string side_: ""            // the button at the end while the mouse is over: its icon
        property string sideTip: ""
        signal sideClicked()
        readonly property alias over: hov.containsMouse
        property bool pinned: false
        signal clicked()
        width: parent ? parent.width : 0
        height: Theme.px(30)
        radius: Theme.rControl
        color: here || drop.containsDrag ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
        border.width: drop.containsDrag ? Theme.selOutline : 0
        border.color: Theme.primary
        Icon {
            id: ic
            name: r.icon
            size: Theme.px(14)
            color: r.here ? Theme.primary : Theme.textMuted
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(10)
            anchors.verticalCenter: parent.verticalCenter
        }
        Txt {
            text: r.text
            elide: Text.ElideRight
            color: r.here ? Theme.textPrimary : Theme.textBody
            font.pixelSize: Theme.fsBody
            font.weight: r.here ? Theme.wStrong : Theme.wBody
            anchors.left: ic.right
            anchors.leftMargin: Theme.px(10)
            anchors.right: tr.left
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
        }
        Txt {
            id: tr
            visible: !unpin.visible && !sideButton.visible
            text: Theme.cap(r.trailing)
            color: r.trailingColor
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsCaption
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(10)
            anchors.verticalCenter: parent.verticalCenter
        }
        MouseArea {
            id: hov
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: (m) => { if (m.button === Qt.MiddleButton) { if (r.dropPath.length) side.newTab(r.dropPath) } else r.clicked() }
        }
        IconButton {
            id: sideButton
            visible: r.side_.length > 0 && (hov.containsMouse || hovered)
            compact: true
            height: Theme.px(22)
            iconSize: Theme.px(12)
            icon: r.side_
            tip: r.sideTip
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            onClicked: r.sideClicked()
        }
        // a pin: its icon picks another icon, the × unpins
        MouseArea {
            visible: r.pinned
            anchors.fill: ic
            anchors.margins: -Theme.px(5)
            cursorShape: Qt.PointingHandCursor
            onClicked: { const g = ic.mapToItem(null, 0, ic.height + Theme.px(8)); side.iconAsked(r.dropPath, g.x, g.y) }
        }
        IconButton {
            id: unpin
            visible: r.pinned && hov.containsMouse || r.pinned && hovered
            compact: true
            height: Theme.px(22)
            iconSize: Theme.px(10)
            icon: "x"
            tip: "Unpin"
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            onClicked: Ops.unpin(r.dropPath)
        }
        DropArea {                         // drop files on a place: moved there (Ctrl: copied)
            id: drop
            anchors.fill: parent
            enabled: r.dropPath.length > 0
            keys: ["text/uri-list"]
            onDropped: (d) => { side.dropped(d.urls, r.dropPath, d.proposedAction === Qt.CopyAction); d.accept(d.proposedAction) }
        }
    }

    Flickable {
        id: flick
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: trashRow.top
        anchors.bottomMargin: Theme.s2
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }

        Column {
            id: col
            width: flick.width
            spacing: Theme.px(2)

            Section { width: parent.width; text: "places" }
            Row_ { icon: "clock-counter-clockwise"; text: "Recent"; here: side.recent; onClicked: side.showRecent() }
            Repeater {
                model: Ops.places
                delegate: Row_ {
                    required property var modelData
                    icon: modelData.icon
                    text: modelData.name
                    here: side.current === modelData.path
                    dropPath: modelData.path
                    pinned: modelData.pinned
                    onClicked: side.go(modelData.path)
                }
            }

            Item { width: 1; height: Theme.s3 }
            Rectangle { width: parent.width; height: 1; color: Theme.divider }
            Item { width: 1; height: Theme.s2 }
            Section {
                width: parent.width
                text: "devices"
                IconButton { compact: true; height: Theme.px(22); iconSize: Theme.px(13); icon: "network"; tip: "Connect to server"; onClicked: side.serverAsked() }
            }
            Repeater {
                model: Ops.drives
                delegate: Item {
                    required property var modelData
                    readonly property bool mounted: modelData.path.length > 0
                    readonly property real used: mounted && modelData.total > 0 ? 1 - modelData.free / modelData.total : 0
                    width: col.width
                    height: mounted ? Theme.px(42) : driveRow.height
                    Row_ {
                        id: driveRow
                        width: parent.width
                        icon: modelData.encrypted ? "lock-simple" : modelData.removable ? "usb" : "hard-drives"
                        text: modelData.name
                        trailing: mounted ? Fmt.size(modelData.free) + " free" : modelData.encrypted ? "locked" : Fmt.size(modelData.total)
                        here: mounted && side.current === modelData.path
                        dropPath: modelData.path
                        opacity: mounted || over ? 1 : 0.65
                        onClicked: mounted ? side.go(modelData.path) : modelData.encrypted ? side.unlockAsked(modelData.object, modelData.name) : Ops.mountDrive(modelData.object)
                        // the system's own drive has none
                        side_: !mounted || !modelData.object.length || modelData.path === "/" || modelData.path === "/home" ? "" : "eject"
                        sideTip: modelData.removable ? "Eject" : "Unmount"
                        onSideClicked: Ops.releaseDrive(modelData.object, modelData.removable)
                    }
                    Rectangle {                    // how full it is
                        visible: mounted
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.px(10)
                        anchors.top: driveRow.bottom
                        height: Theme.px(3)
                        radius: height / 2
                        color: Theme.inner
                        Rectangle {
                            width: parent.width * used
                            height: parent.height
                            radius: height / 2
                            color: used > 0.9 ? Theme.red : used > 0.75 ? Theme.orange : Theme.primary
                        }
                    }
                }
            }
            Repeater {
                model: Ops.linked
                delegate: Row_ {
                    required property var modelData
                    icon: modelData.icon
                    text: modelData.name
                    trailing: modelData.total > 0 ? Fmt.size(modelData.free) + " free" : modelData.detail
                    side_: "eject"
                    sideTip: "Disconnect"
                    onSideClicked: Ops.disconnectMount(modelData.path)
                    here: side.current.length > 0 && (side.current === modelData.path || side.current.startsWith(modelData.path + "/"))
                    dropPath: modelData.path
                    onClicked: side.go(modelData.path)
                }
            }
            Repeater {
                model: Ops.phones
                delegate: Row_ {
                    required property var modelData
                    readonly property bool opening: side.opening === modelData.id
                    icon: "device-mobile"
                    text: modelData.name
                    trailing: opening ? "connecting…" : modelData.reachable ? "connected" : "offline"
                    trailingColor: modelData.reachable ? Theme.green : Theme.textFaint
                    readonly property string mount: modelData.path || ""
                    here: mount.length > 0
                          && (side.current === mount || side.current.startsWith(mount + "/"))
                    dropPath: mount
                    // a connected phone: mount its storage and open it; otherwise look again
                    onClicked: {
                        if (!modelData.reachable) { Ops.refreshPhones(); return; }
                        if (mount.length) { side.go(mount); return; }
                        side.opening = modelData.id;
                        Ops.browsePhone(modelData.id);
                    }
                }
            }

            Item { width: 1; height: Theme.s3 }
            Rectangle { width: parent.width; height: 1; color: Theme.divider }
            Item { width: 1; height: Theme.s2 }
            Section { visible: side.searches.length > 0; width: parent.width; text: "saved searches" }
            Repeater {
                model: side.searches
                delegate: Row_ {
                    required property var modelData
                    icon: "magnifying-glass"
                    text: modelData.name
                    here: !!side.search && side.search.name === modelData.name
                    side_: "x"
                    sideTip: "Remove saved search"
                    onSideClicked: side.removeSearch(modelData)
                    onClicked: side.showSearch(modelData)
                }
            }
            Item { visible: side.searches.length > 0; width: 1; height: Theme.s3 }
            Section { width: parent.width; text: "tags" }
            Flow {
                width: parent.width
                spacing: Theme.px(6)
                Repeater {
                    model: Ops.tags
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool here: side.currentTag === modelData.name
                        width: chip.implicitWidth + Theme.px(16)
                        height: Theme.controlSm - Theme.px(2)
                        radius: Theme.rControl
                        color: here ? Theme.selBg : tagArea.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: here ? Theme.selOutline : 0
                        border.color: Theme.primary
                        Row {
                            id: chip
                            anchors.centerIn: parent
                            spacing: Theme.px(6)
                            Rectangle { width: Theme.px(7); height: width; radius: Theme.px(2); color: Fmt.tagColor(modelData.color); anchors.verticalCenter: parent.verticalCenter }
                            Txt {
                                text: modelData.name
                                color: Theme.textBody
                                font.weight: Theme.wBody
                                font.pixelSize: Theme.fsBody
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea {
                            id: tagArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: side.showTag(modelData.name)
                        }
                        Tip { target: tagArea; text: modelData.count + (modelData.count === 1 ? " file" : " files") }
                    }
                }
            }
            Txt {
                visible: Ops.tags.length === 0
                width: parent.width
                wrapMode: Text.Wrap
                text: "No tags. Add tags in the details panel."
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
        }
    }

    Rectangle {
        anchors.bottom: trashRow.top
        anchors.bottomMargin: Theme.px(4)
        width: parent.width
        height: 1
        color: Theme.divider
    }
    Row_ {
        id: trashRow
        anchors.bottom: parent.bottom
        icon: "trash"
        text: "Trash"
        trailing: Ops.trashCount ? Ops.trashCount + (Ops.trashCount === 1 ? " item" : " items") : "empty"
        here: side.current === Ops.trashPath
        onClicked: side.go(Ops.trashPath)
        DropArea {                          // drop files on the trash: trashed
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: (d) => { side.dropped(d.urls, "trash", false); d.accept(Qt.MoveAction) }
        }
    }
}
