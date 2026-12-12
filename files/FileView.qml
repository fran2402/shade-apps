import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// The files of a folder (or a search, or a tag) as a list with columns or as a grid of
// thumbnails. Click selects (Ctrl adds, Shift a range), a double click or Enter opens, a drag
// takes the selection to a folder, a place or another window. In the list → goes into the
// folder and ← back out; Enter (or its caret) opens a folder in place, ← shuts it again.
FocusScope {
    id: root
    property var folder                    // the FolderModel
    property bool grid: false
    property int current: -1
    property string currentPath: ""
    signal activated(int index, bool byKey)
    signal leave()                          // ← in the list: up
    signal dropped(var urls, string dest, bool copy)

    readonly property Flickable view: grid ? gridView : listView
    readonly property bool inRepo: folder && folder.branch.length > 0 && folder.mode !== "list"
    readonly property int colSize: Theme.px(84)
    readonly property int colModified: Theme.px(150)
    readonly property int colKind: width > Theme.px(760) ? Theme.px(160) : 0
    readonly property int colGit: inRepo ? Theme.px(40) : 0
    readonly property int pad: Theme.s3
    // folders open in place: in a folder's own list (not the trash's)
    readonly property bool tree: !grid && folder && folder.mode === "folder" && folder.path !== Ops.trashPath
    readonly property int caretW: tree ? Theme.px(16) : 0
    readonly property int indentStep: Theme.px(18)

    onGridChanged: if (grid && folder) folder.collapseAll()

    onCurrentChanged: currentPath = folder && current >= 0 ? folder.get(current).path || "" : ""
    Connections {
        target: root.folder
        function onRelisted() { root.current = root.currentPath.length ? root.folder.indexOf(root.currentPath) : -1 }
        function onPathChanged() { root.current = -1; root.view.contentY = root.view.originY - root.view.topMargin }
    }

    // ── moving about
    function moveTo(i, extend) {
        if (!folder.count) return;
        i = Math.max(0, Math.min(folder.count - 1, i));
        current = i;
        folder.select(i, extend ? 2 : 0);
        view.positionViewAtIndex(i, grid ? GridView.Contain : ListView.Contain);
    }
    // open / shut the folder at i, keeping the current row (or i, if it was inside)
    function toggle(i) {
        const keep = currentPath;
        folder.setExpanded(i, !folder.get(i).expanded);
        const c = keep.length ? folder.indexOf(keep) : -1;
        if (c < 0) moveTo(i, false);
        else current = c;
    }
    function parentRow(i) {
        const d = folder.get(i).depth;
        for (let k = i - 1; k >= 0; --k)
            if (folder.get(k).depth < d) return k;
        return -1;
    }
    function columns() { return grid ? Math.max(1, Math.floor(gridView.width / gridView.cellWidth)) : 1 }
    property string typed: ""
    Timer { id: typedReset; interval: 800; onTriggered: root.typed = "" }
    function findTyped(t) {
        typed += t.toLowerCase();
        typedReset.restart();
        for (let k = 0; k < folder.count; ++k) {
            const i = (Math.max(0, current) + (typed.length === 1 ? 1 : 0) + k) % folder.count;
            if (folder.get(i).name.toLowerCase().startsWith(typed)) { moveTo(i, false); return; }
        }
    }

    Keys.onPressed: (e) => {
        const shift = e.modifiers & Qt.ShiftModifier;
        const page = Math.max(1, Math.floor(view.height / (grid ? gridView.cellHeight : Theme.px(36)))) * columns();
        switch (e.key) {
        case Qt.Key_Down: moveTo(current < 0 ? 0 : current + columns(), shift); break;
        case Qt.Key_Up: moveTo(current < 0 ? 0 : current - columns(), shift); break;
        case Qt.Key_Right:
            if (grid) moveTo(current + 1, shift);
            else if (current >= 0 && folder.get(current).isDir) activated(current, true);
            break;
        case Qt.Key_Left: {
            if (grid) { moveTo(current - 1, shift); break; }
            const m = current >= 0 ? folder.get(current) : null;
            if (tree && m && m.expanded) toggle(current);
            else if (tree && m && m.depth > 0) moveTo(parentRow(current), false);
            else leave();
            break;
        }
        case Qt.Key_Home: moveTo(0, shift); break;
        case Qt.Key_End: moveTo(folder.count - 1, shift); break;
        case Qt.Key_PageDown: moveTo(current + page, shift); break;
        case Qt.Key_PageUp: moveTo(current - page, shift); break;
        case Qt.Key_Return: case Qt.Key_Enter:
            if (current < 0) break;
            if (tree && folder.get(current).isDir) toggle(current);
            else activated(current, true);
            break;
        case Qt.Key_Space: if (current >= 0) folder.select(current, 1); break;
        default:
            if (e.text.length === 1 && e.text > " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                findTyped(e.text);
                break;
            }
            return;
        }
        e.accepted = true;
    }

    // ── pressing on an item (shared by both views)
    function press(index, m, item) {
        root.forceActiveFocus();
        current = index;
        const sel = folder.get(index).selected;
        if (m.modifiers & Qt.ControlModifier) folder.select(index, 1);
        else if (m.modifiers & Qt.ShiftModifier) folder.select(index, 2);
        else if (!sel) folder.select(index, 0);
    }
    function release(index, m, dragged) {
        // a plain click inside a selection of several keeps just this one (unless it was a drag)
        if (!dragged && m.button === Qt.LeftButton && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) && folder.selectedCount > 1)
            folder.select(index, 0);
    }
    function uris() { return folder.selectedPaths().map(p => "file://" + p.split("/").map(encodeURIComponent).join("/")); }

    // ── what a drag carries, drawn: a card with the first item and how many, made on the press
    // (the drag starts a few pixels later) and handed to the system, so other apps show it too
    property var dragItem: ({})
    property int dragCount: 0
    property url dragImage
    property var dragGrab                        // keeps the image alive
    function prepareDrag(index) {
        dragItem = folder.get(index);
        dragCount = Math.max(1, folder.selectedCount);
        Qt.callLater(grabChip);
    }
    function grabChip() {
        chip.grabToImage(r => { root.dragGrab = r; root.dragImage = r.url; });
    }
    Item {                                       // drawn only into the drag image
        width: 0; height: 0; clip: true
        Rectangle {
            id: chip
            width: Theme.px(250)
            height: Theme.px(56)
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: 1
            border.color: Theme.primary
            Rectangle {                          // several: a card behind
                visible: root.dragCount > 1
                z: -1
                x: Theme.px(5); y: Theme.px(5)
                width: parent.width - Theme.px(10); height: parent.height
                radius: Theme.rounding
                color: Theme.inner
                border.width: 1
                border.color: Theme.line
            }
            Item {
                id: chipArt
                width: Theme.px(36); height: width
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                Image {
                    id: chipPic
                    anchors.fill: parent
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: Theme.px(72)
                    source: root.dragItem.path !== undefined && Fmt.hasPicture(root.dragItem) ? Fmt.thumb(root.dragItem, Theme.px(72)) : ""
                    onStatusChanged: if (status === Image.Ready) Qt.callLater(root.grabChip)
                }
                Icon {
                    visible: !chipPic.visible
                    anchors.centerIn: parent
                    name: root.dragItem.icon || "file"
                    weight: "duotone"
                    size: Theme.px(30)
                    color: Fmt.iconColor(root.dragItem.icon, root.dragItem.isDir)
                    inset: Fmt.repoMark(root.dragItem.repo)
                }
            }
            Column {
                anchors.left: chipArt.right
                anchors.leftMargin: Theme.px(10)
                anchors.right: parent.right
                anchors.rightMargin: Theme.px(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                Txt {
                    width: parent.width
                    text: root.dragItem.name || ""
                    elide: Text.ElideMiddle
                    color: Theme.textPrimary
                    font.weight: Theme.wStrong
                    font.pixelSize: Theme.fsBody
                }
                Txt {
                    width: parent.width
                    text: root.dragCount > 1 ? "and " + (root.dragCount - 1) + " more" : root.dragItem.isDir ? "folder" : Fmt.size(root.dragItem.size || 0)
                    elide: Text.ElideRight
                    color: Theme.textMuted
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                }
            }
        }
    }

    // the background: a click clears the selection, a drop lands here
    MouseArea {
        anchors.fill: parent
        onPressed: (m) => {
            root.forceActiveFocus();
            if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) root.folder.clearSelection();
        }
    }
    DropArea {
        id: bgDrop
        property bool copying
        anchors.fill: parent
        enabled: root.folder && root.folder.mode === "folder"
        keys: ["text/uri-list"]
        onEntered: (d) => copying = d.proposedAction === Qt.CopyAction
        onPositionChanged: (d) => copying = d.proposedAction === Qt.CopyAction
        onDropped: (d) => { root.dropped(d.urls, root.folder.path, d.proposedAction === Qt.CopyAction); d.accept(d.proposedAction) }
    }

    // ── list: the column heads
    Item {
        id: head
        visible: !root.grid
        height: visible ? Theme.px(34) : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        component Head: Item {
            id: h
            property string key
            property string label
            property int align: Text.AlignLeft
            readonly property bool on: root.folder && root.folder.sortKey === key
            height: parent.height
            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: h.align === Text.AlignRight ? parent.right : undefined
                anchors.left: h.align === Text.AlignRight ? undefined : parent.left
                spacing: Theme.px(4)
                Txt {
                    text: h.label.toUpperCase()
                    color: h.on ? Theme.textMuted : Theme.textFaint
                    font.pixelSize: Theme.fsCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.fsCaption * 0.14
                    anchors.verticalCenter: parent.verticalCenter
                }
                Icon {
                    visible: h.on
                    name: root.folder && root.folder.descending ? "arrow-down" : "arrow-up"
                    size: Theme.px(10)
                    color: Theme.textMuted
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (h.on) root.folder.descending = !root.folder.descending;
                    else { root.folder.sortKey = h.key; root.folder.descending = h.key === "modified" || h.key === "size"; }
                }
            }
        }
        Head { key: "name"; label: "name"; x: root.pad + Theme.px(38) + root.caretW; width: sizeHead.x - x - Theme.s3 }
        Head { id: sizeHead; key: "size"; label: "size"; align: Text.AlignRight; width: root.colSize; x: modHead.x - width - Theme.s4 }
        Head { id: modHead; key: "modified"; label: "modified"; width: root.colModified; x: kindHead.x - width }
        Head { id: kindHead; key: "kind"; label: "kind"; visible: root.colKind > 0; width: root.colKind; x: gitHead.x - width }
        Head { id: gitHead; key: "git"; label: "git"; visible: root.colGit > 0; width: root.colGit; x: head.width - root.pad - Theme.px(8) - width }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.divider }
    }

    ListView {
        id: listView
        visible: !root.grid
        anchors.top: head.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: status.top
        anchors.margins: root.pad
        anchors.topMargin: Theme.s2
        clip: true
        model: root.folder
        currentIndex: root.current
        boundsBehavior: Flickable.StopAtBounds
        highlightFollowsCurrentItem: false
        cacheBuffer: 800
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: listView }

        delegate: Rectangle {
            id: row
            required property int index
            required property string name
            required property string path
            required property string dir
            required property bool isDir
            required property bool hidden
            required property double size
            required property var modified
            required property string kind
            required property string icon
            required property string git
            required property bool selected
            required property bool inContents
            required property int depth
            required property bool expanded
            required property string branch
            required property string repo
            readonly property bool isCurrent: index === root.current
            readonly property int indent: root.caretW + (root.tree ? depth * root.indentStep : 0)
            width: listView.width
            height: Theme.px(36)
            radius: Theme.rControl
            color: rowDrop.containsDrag ? Theme.selBg : selected ? Theme.selBg : area.containsMouse ? Theme.inner : "transparent"
            border.width: rowDrop.containsDrag ? Theme.selOutline : isCurrent && root.activeFocus && !selected ? 1 : 0
            border.color: rowDrop.containsDrag ? Theme.primary : Theme.line
            opacity: hidden ? 0.62 : 1

            Icon {
                id: ic
                name: row.icon
                inset: Fmt.repoMark(row.repo)
                size: Theme.px(16)
                color: Fmt.iconColor(row.icon, row.isDir)
                x: Theme.px(10) + row.indent
                anchors.verticalCenter: parent.verticalCenter
            }
            Row {
                x: Theme.px(38) + row.indent
                width: sizeText.x - x - Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Txt {
                    id: nameText
                    width: Math.min(implicitWidth, parent.width - (dirText.visible ? Math.min(dirText.implicitWidth, parent.width / 2) + Theme.s2 : 0) - (badge.visible ? badge.width + Theme.s2 : 0)
                                                   - (branchChip.visible ? branchChip.width + Theme.s2 : 0))
                    text: row.name
                    elide: Text.ElideMiddle
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fsBody
                    font.weight: row.selected ? Theme.wStrong : Theme.wBody
                    anchors.verticalCenter: parent.verticalCenter
                }
                Txt {
                    id: dirText
                    visible: root.folder.mode !== "folder" && row.dir.length > 0 && row.dir !== "."
                    width: Math.min(implicitWidth, parent.width - nameText.width - Theme.s2 - (badge.visible ? badge.width + Theme.s2 : 0))
                    text: root.folder.mode === "list" ? Fmt.tilde(row.dir) : row.dir
                    elide: Text.ElideLeft
                    color: Theme.textFaint
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    id: badge
                    visible: row.inContents
                    width: badgeText.implicitWidth + Theme.px(10)
                    height: Theme.px(16)
                    radius: Theme.px(3)
                    color: Theme.soft(Theme.primary, 0.14)
                    anchors.verticalCenter: parent.verticalCenter
                    Txt { id: badgeText; anchors.centerIn: parent; text: "in text"; color: Theme.primary; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
                }
                Rectangle {                // a repository: the branch it's on
                    id: branchChip
                    visible: row.branch.length > 0
                    width: Math.min(branchRow.implicitWidth + Theme.px(10), Theme.px(160))
                    height: Theme.px(16)
                    radius: Theme.px(3)
                    color: Theme.inner
                    clip: true
                    anchors.verticalCenter: parent.verticalCenter
                    Row {
                        id: branchRow
                        x: Theme.px(5)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(3)
                        Icon { name: "git-branch"; size: Theme.px(10); color: Theme.yellow; anchors.verticalCenter: parent.verticalCenter }
                        Txt {
                            text: row.branch
                            width: Math.min(implicitWidth, Theme.px(160) - Theme.px(23))
                            elide: Text.ElideRight
                            color: Theme.textMuted
                            font.pixelSize: Theme.fsMicro
                            font.weight: Theme.wStrong
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
            Txt {
                id: sizeText
                x: modText.x - width - Theme.s4
                width: root.colSize
                horizontalAlignment: Text.AlignRight
                text: row.isDir ? "—" : Fmt.size(row.size)
                color: row.isDir ? Theme.textFaint : Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
                anchors.verticalCenter: parent.verticalCenter
            }
            Txt {
                id: modText
                x: kindText.x - width
                width: root.colModified
                text: Fmt.when(row.modified)
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
            Txt {
                id: kindText
                x: gitText.x - width
                width: root.colKind
                visible: width > 0
                text: row.kind
                color: Theme.textMuted
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
            Txt {
                id: gitText
                x: row.width - Theme.px(8) - width
                width: root.colGit
                visible: width > 0
                text: row.git
                color: Fmt.gitColor(row.git)
                font.pixelSize: Theme.fsCaption
                font.weight: Theme.wHeavy
                anchors.verticalCenter: parent.verticalCenter
            }

            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                drag.target: dragProxy
                drag.threshold: Theme.px(8)
                onPressed: (m) => { dragProxy.uris = []; root.press(row.index, m, area); root.prepareDrag(row.index) }
                onReleased: (m) => root.release(row.index, m, drag.active)
                onDoubleClicked: root.activated(row.index, false)
                drag.onActiveChanged: if (drag.active) dragProxy.uris = root.uris()
            }
            Item {                         // a folder's caret: open / shut it in place
                visible: root.tree && row.isDir
                x: row.indent - root.caretW + Theme.px(2)
                width: root.caretW + Theme.px(6)
                height: parent.height
                Icon {
                    anchors.centerIn: parent
                    name: "caret-right"
                    size: Theme.px(11)
                    rotation: row.expanded ? 90 : 0
                    color: caretArea.containsMouse ? Theme.textPrimary : Theme.textMuted
                    Behavior on rotation { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                }
                MouseArea {
                    id: caretArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: root.forceActiveFocus()
                    onClicked: root.toggle(row.index)
                }
            }
            Item {
                id: dragProxy
                property var uris: []
                Drag.active: area.drag.active
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                Drag.proposedAction: Qt.MoveAction
                Drag.mimeData: ({ "text/uri-list": uris.join("\r\n") })
                Drag.imageSource: root.dragImage
                Drag.hotSpot.x: Theme.px(28)
                Drag.hotSpot.y: Theme.px(28)
            }
            DropArea {                     // onto a folder: into it
                id: rowDrop
                anchors.fill: parent
                enabled: row.isDir && !row.selected
                keys: ["text/uri-list"]
                onDropped: (d) => { root.dropped(d.urls, row.path, d.proposedAction === Qt.CopyAction); d.accept(d.proposedAction) }
            }
        }
    }

    // ── grid: thumbnails
    GridView {
        id: gridView
        visible: root.grid
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: status.top
        anchors.margins: root.pad
        clip: true
        model: root.folder
        currentIndex: root.current
        boundsBehavior: Flickable.StopAtBounds
        highlightFollowsCurrentItem: false
        cacheBuffer: 800
        // as many columns as fit, the cells stretched to fill the row
        readonly property int cols: Math.max(1, Math.floor(width / Theme.px(136)))
        cellWidth: Math.floor(width / cols)
        cellHeight: Theme.px(156)
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: gridView }

        delegate: Item {
            id: cell
            required property int index
            required property string name
            required property string path
            required property bool isDir
            required property bool hidden
            required property var modified
            required property string icon
            required property string git
            required property bool selected
            required property string repo
            readonly property var thumb: Fmt.thumb({ icon: icon, name: name, modified: modified, path: path, isDir: isDir }, Theme.px(112) * Screen.devicePixelRatio)
            width: gridView.cellWidth
            height: gridView.cellHeight
            opacity: hidden ? 0.62 : 1
            Rectangle {
                anchors.fill: parent
                anchors.margins: Theme.px(3)
                radius: Theme.rounding
                color: cellDrop.containsDrag || cell.selected ? Theme.selBg : gArea.containsMouse ? Theme.inner : "transparent"
                border.width: cellDrop.containsDrag ? Theme.selOutline : cell.index === root.current && root.activeFocus && !cell.selected ? 1 : 0
                border.color: cellDrop.containsDrag ? Theme.primary : Theme.line
            }
            Item {
                id: pic
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.px(12)
                width: Theme.px(112)
                height: Theme.px(92)
                Image {
                    id: thumbImg
                    anchors.centerIn: parent
                    width: Math.min(parent.width, implicitWidth / Screen.devicePixelRatio)
                    height: Math.min(parent.height, implicitHeight / Screen.devicePixelRatio)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    source: cell.thumb
                    visible: status === Image.Ready
                }
                Rectangle {                  // a page's edge
                    visible: thumbImg.visible && Fmt.isPage(cell.name)
                    anchors.centerIn: thumbImg
                    width: thumbImg.paintedWidth + 2
                    height: thumbImg.paintedHeight + 2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.hair
                }
                Icon {
                    visible: !thumbImg.visible
                    anchors.centerIn: parent
                    name: cell.icon
                    inset: Fmt.repoMark(cell.repo)
                    weight: "duotone"
                    size: Theme.px(46)
                    color: Fmt.iconColor(cell.icon, cell.isDir)
                }
            }
            Txt {
                anchors.top: pic.bottom
                anchors.topMargin: Theme.px(8)
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - Theme.px(16)
                horizontalAlignment: Text.AlignHCenter
                text: cell.name
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                elide: Text.ElideMiddle
                color: Theme.textPrimary
                font.pixelSize: Theme.fsSmall
                font.weight: cell.selected ? Theme.wStrong : Theme.wBody
            }
            Txt {
                visible: cell.git.length > 0
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Theme.px(10)
                text: cell.git
                color: Fmt.gitColor(cell.git)
                font.pixelSize: Theme.fsCaption
                font.weight: Theme.wHeavy
            }
            MouseArea {
                id: gArea
                anchors.fill: parent
                anchors.margins: Theme.px(3)
                hoverEnabled: true
                drag.target: gProxy
                drag.threshold: Theme.px(8)
                onPressed: (m) => { gProxy.uris = []; root.press(cell.index, m, gArea); root.prepareDrag(cell.index) }
                onReleased: (m) => root.release(cell.index, m, drag.active)
                onDoubleClicked: root.activated(cell.index, false)
                drag.onActiveChanged: if (drag.active) gProxy.uris = root.uris()
            }
            Item {
                id: gProxy
                property var uris: []
                Drag.active: gArea.drag.active
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                Drag.proposedAction: Qt.MoveAction
                Drag.mimeData: ({ "text/uri-list": uris.join("\r\n") })
                Drag.imageSource: root.dragImage
                Drag.hotSpot.x: Theme.px(28)
                Drag.hotSpot.y: Theme.px(28)
            }
            DropArea {
                id: cellDrop
                anchors.fill: parent
                enabled: cell.isDir && !cell.selected
                keys: ["text/uri-list"]
                onDropped: (d) => { root.dropped(d.urls, cell.path, d.proposedAction === Qt.CopyAction); d.accept(d.proposedAction) }
            }
        }
    }

    // ── a drop over the folder itself (not onto one of its folders): where it lands
    Rectangle {
        visible: bgDrop.containsDrag
        z: 5
        anchors.fill: parent
        anchors.topMargin: head.height
        color: "transparent"
        radius: Theme.rounding
        border.width: Theme.selOutline
        border.color: Theme.primary
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(16)
            width: dropRow.implicitWidth + Theme.s3 * 2
            height: Theme.control
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: 1
            border.color: Theme.primary
            Row {
                id: dropRow
                anchors.centerIn: parent
                spacing: Theme.s2
                Icon { name: "hand-grabbing"; size: Theme.px(15); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: (bgDrop.copying ? "copy into " : "move into ") + (root.folder ? Fmt.label(root.folder.path) : "")
                    color: Theme.textPrimary
                    font.weight: Theme.wStrong
                    font.pixelSize: Theme.fsBody
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    // ── nothing to show
    Column {
        visible: root.folder && root.folder.count === 0
        anchors.centerIn: root.view
        spacing: Theme.s2
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.folder && root.folder.error.length ? "warning-circle" : root.folder && root.folder.mode === "search" ? "magnifying-glass" : "folder-open"
            weight: "duotone"
            size: Theme.px(40)
            color: Theme.tick
        }
        Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            text: !root.folder ? "" : root.folder.error.length ? root.folder.error
                : root.folder.mode === "search" ? (root.folder.searching ? "searching…" : "nothing matches “" + root.folder.query + "”")
                : root.folder.mode === "list" ? "nothing tagged " + root.folder.title
                : "this folder is empty"
            color: Theme.textFaint
            font.weight: Theme.wBody
            font.pixelSize: Theme.fsBody
        }
    }

    // ── status: how many, what's selected, room left on the drive
    Item {
        id: status
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.px(34)
        Rectangle { width: parent.width; height: 1; color: Theme.divider }
        Row {
            anchors.left: parent.left
            anchors.leftMargin: root.pad + Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s4
            Row {
                spacing: Theme.px(6)
                Icon { name: "files"; size: Theme.px(12); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: root.folder ? root.folder.count + (root.folder.count === 1 ? " item" : " items") : ""
                    color: Theme.textFaint
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Txt {
                visible: root.folder && root.folder.selectedCount > 0
                text: root.folder ? root.folder.selectedCount + " selected" + (root.folder.selectedSize > 0 ? " · " + Fmt.size(root.folder.selectedSize) : "") : ""
                color: Theme.textPrimary
                font.pixelSize: Theme.fsCaption
                font.weight: Theme.wStrong
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: root.pad + Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(6)
            // re-read with the drives (every 15 s and after each copy or move)
            visible: !!vol.device
            readonly property var vol: Ops.drives.length >= 0 && root.folder && root.folder.path.length ? Ops.volume(root.folder.path) : ({})
            Icon { name: "hard-drive"; size: Theme.px(12); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
            Txt {
                text: parent.vol.device ? Fmt.size(parent.vol.free) + " free on " + parent.vol.device : ""
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
