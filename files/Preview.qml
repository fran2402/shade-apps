import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Right column: what is selected (or the folder itself): a look at it, its details, its tags,
// what can be done with it; under that the copy / move in progress.
Item {
    id: root
    property var folder                    // the FolderModel
    property var item: ({})                // folder.get(…) / folder.info(…) of the one shown
    property int count: 1                  // how many are selected (0: the folder itself)
    readonly property bool inTrash: folder && folder.path === Ops.trashPath
    readonly property bool has: item && item.path !== undefined
    // how it can be shown: a picture (images, documents, a video's frame), its text, an archive's names
    readonly property string kindOf: kindFor(item, count)
    function kindFor(it, n) {
        return !it || it.path === undefined || n !== 1 ? "" : it.isDir ? "folder"
             : Fmt.hasPicture(it) ? "picture" : Ops.isArchive(it.path) ? "archive" : "text";
    }

    // an archive's tree (from Ops.peekArchive): the lines faint, folders in the accent, files as text
    function treeHtml(tree) {
        const esc = (t) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        const lines = tree.split("\n").map(l => {
            const at = l.lastIndexOf("── ");
            if (at < 0) return `<span style="color:${Theme.textFaint}">${esc(l)}</span>`;
            const name = l.slice(at + 3), dir = name.endsWith("/");
            return `<span style="color:${Theme.textFaint}">${esc(l.slice(0, at + 3))}</span>`
                 + (dir ? `<span style="color:${Theme.primary};font-weight:700">${esc(name)}</span>`
                        : `<span style="color:${Theme.textBody}">${esc(name)}</span>`);
        });
        return `<div style="white-space:pre">${lines.join("<br>")}</div>`;
    }
    readonly property bool styled: look.rich        // the text is in nvim's colours

    signal openWith(real x, real y)
    signal toPhone(real x, real y)
    signal renameAsked()
    signal tagAsked(real x, real y)
    signal newAsked(string what)            // "folder" · "file"
    signal pasteAsked(bool asLink)
    signal patternAsked()
    property string other: ""               // the folder beside this one
    signal sendAsked(bool move)             // the selection, there
    signal compressAsked()
    signal extractAsked()                   // to a folder that is chosen
    signal propertiesAsked()
    signal lookAsked()
    signal deleteAsked()                    // for good
    signal emptyAsked()

    // a folder's size is measured in the background
    property var measuredBytes: -1
    property int measuredFiles: -1
    onItemChanged: {
        measuredBytes = -1;
        measuredFiles = -1;
        // (from the item itself: the kindOf binding may not have caught up yet)
        const kind = kindFor(item, count);
        look.rich = false;
        look.text = kind === "text" ? Ops.readHead(item.path, 262144) : "";
        look.contentY = 0;
        if (look.text.length) Ops.highlight(item.path);     // then in nvim's colours
        if (kind === "archive") Ops.peekArchive(item.path);
        git = ({});
        lookInto.restart();
    }
    // the repository it's in, and a folder's size (asked for after a pause: arrowing through a
    // folder asks once; a window not shown yet doesn't ask)
    property var git: ({})
    Timer {
        id: lookInto
        interval: 150
        onTriggered: {
            if (!root.Window.window.visible || !root.has || root.inTrash || Fmt.isRemote(root.item.path)) return;
            if (root.item.isDir) Ops.measure(root.item.path);
            if (root.count <= 1) Ops.gitInfo(root.item.path);
        }
    }
    Connections {
        target: Ops
        function onMeasured(path, bytes, files) {
            if (root.has && path === root.item.path) { root.measuredBytes = bytes; root.measuredFiles = files; }
        }
        function onArchivePeeked(path, tree) {
            if (root.kindOf === "archive" && path === root.item.path && tree.length) { look.rich = true; look.text = root.treeHtml(tree); }
        }
        function onGitInfoReady(path, info) {
            if (root.has && path === root.item.path && root.count <= 1) root.git = info;
        }
        function onHighlighted(path, html) {
            if (html.length && root.kindOf === "text" && path === root.item.path) { look.rich = true; look.text = html; }
        }
    }

    readonly property var tags: Ops.tags.length >= 0 && has ? Ops.tagsOf(item.path) : []   // re-read when any tag changes

    Flickable {
        id: flick
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: job.visible ? job.top : parent.bottom
        anchors.bottomMargin: job.visible ? Theme.s3 : 0
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }

        Column {
            id: col
            width: flick.width
            spacing: Theme.s3
            visible: root.has

            // ── a look at it: as big as the panel allows
            Rectangle {
                id: card
                readonly property real most: Math.max(Theme.px(240), root.height * 0.58)
                width: parent.width
                height: root.kindOf === "picture" && pic.status === Image.Ready && pic.implicitWidth > 0
                        ? Math.min(most, (width - Theme.s3 * 2) * pic.implicitHeight / pic.implicitWidth + Theme.s3 * 2)
                      : look.visible ? most : Theme.px(200)
                radius: Theme.rounding
                color: Theme.inner
                clip: true
                Behavior on height { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } }
                Image {
                    id: pic
                    visible: root.kindOf === "picture" && status === Image.Ready
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    source: root.kindOf === "picture" ? Fmt.thumb(root.item, Math.round(card.width * Screen.devicePixelRatio)) : ""
                }
                Rectangle {                    // a page's edge
                    visible: pic.visible && Fmt.isPage(root.item.name)
                    x: pic.x + (pic.width - pic.paintedWidth) / 2 - 1
                    y: pic.y + (pic.height - pic.paintedHeight) / 2 - 1
                    width: pic.paintedWidth + 2
                    height: pic.paintedHeight + 2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.hair
                }
                // text files whole (up to 256 KB; styled by nvim once it has run), an archive's tree
                Flickable {
                    id: look
                    property alias text: lookText.text
                    property bool rich: false
                    visible: text.length > 0 && (root.kindOf === "text" || root.kindOf === "archive")
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    contentHeight: lookText.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: Scroll {}
                    SmoothScroll { flickable: look }
                    Txt {
                        id: lookText
                        width: look.width - Theme.s2
                        color: Theme.textBody
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsCaption
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        textFormat: look.rich ? Text.RichText : Text.PlainText
                    }
                }
                Icon {
                    visible: !pic.visible && !look.visible
                    anchors.centerIn: parent
                    name: root.count > 1 ? "files" : root.has ? root.item.icon : "file"
                    inset: root.count <= 1 && root.has ? Fmt.repoMark(root.item.repo) : ""
                    weight: "duotone"
                    size: Theme.px(72)
                    color: root.has ? Fmt.iconColor(root.item.icon, root.item.isDir) : Theme.textMuted
                }
            }

            // ── name and where
            Column {
                width: parent.width
                spacing: Theme.px(3)
                Txt {
                    width: parent.width
                    text: root.count > 1 ? root.count + " items" : root.has ? Fmt.label(root.item.path) : ""
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fsLarge
                    font.weight: Theme.wStrong
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
                Txt {
                    width: parent.width
                    text: !root.has ? "" : root.inTrash ? "Original location: " + Fmt.tilde(Ops.trashOrigin(root.item.path))
                        : Fmt.tilde(root.count === 0 ? root.item.path : root.item.path.slice(0, root.item.path.lastIndexOf("/")) || "/")
                    color: Theme.textFaint
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                    elide: Text.ElideMiddle
                }
            }

            // ── its repository: which, the branch, how it stands with the remote, the last commit
            // that touched it, and a way to its page on GitHub / GitLab
            Rectangle {
                id: repoCard
                readonly property bool on: root.git.root !== undefined && root.count <= 1
                readonly property string site: root.git.host === "github" ? "GitHub" : root.git.host === "gitlab" ? "GitLab" : ""
                visible: on
                width: parent.width
                height: on ? repoCol.implicitHeight + Theme.s3 * 2 : 0
                radius: Theme.rounding
                color: Theme.inner
                Column {
                    id: repoCol
                    x: Theme.s3; y: Theme.s3
                    width: parent.width - Theme.s3 * 2
                    spacing: Theme.px(8)
                    Item {
                        width: parent.width
                        height: Theme.px(22)
                        Icon {
                            id: hostIcon
                            name: root.git.host === "github" ? "github-logo" : root.git.host === "gitlab" ? "gitlab-logo" : "git-branch"
                            size: Theme.px(18)
                            color: Fmt.iconColor(name)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Txt {
                            anchors.left: hostIcon.right
                            anchors.leftMargin: Theme.s2
                            anchors.right: sync.left
                            anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.git.name || ""
                            elide: Text.ElideMiddle
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fsBody
                            font.weight: Theme.wStrong
                        }
                        Txt {                 // against its upstream: ↑ to push, ↓ to pull
                            id: sync
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property int ahead: root.git.ahead === undefined ? -1 : root.git.ahead
                            readonly property int behind: root.git.behind === undefined ? -1 : root.git.behind
                            text: ahead < 0 ? "" : ahead === 0 && behind === 0 ? "Up to date"
                                : (ahead ? "↑" + ahead : "") + (ahead && behind ? " " : "") + (behind ? "↓" + behind : "")
                            color: ahead > 0 || behind > 0 ? Theme.yellow : Theme.textFaint
                            font.pixelSize: Theme.fsCaption
                            font.weight: Theme.wStrong
                        }
                    }
                    Row {
                        spacing: Theme.px(6)
                        Icon { name: "git-branch"; size: Theme.px(12); color: Theme.yellow; anchors.verticalCenter: parent.verticalCenter }
                        Txt {
                            text: root.git.branch || ""
                            width: Math.min(implicitWidth, repoCol.width - Theme.px(18))
                            elide: Text.ElideRight
                            color: Theme.textBody
                            font.pixelSize: Theme.fsCaption
                            font.weight: Theme.wStrong
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: Theme.hair }
                    Item {
                        width: parent.width
                        height: commitCol.implicitHeight
                        Icon {
                            id: commitIcon
                            name: "git-commit"
                            size: Theme.px(14)
                            color: Theme.textMuted
                            y: Theme.px(1)
                        }
                        Column {
                            id: commitCol
                            anchors.left: commitIcon.right
                            anchors.leftMargin: Theme.s2
                            anchors.right: parent.right
                            spacing: Theme.px(3)
                            Txt {
                                width: parent.width
                                text: root.git.hash ? root.git.subject : root.item.isDir ? "No commits" : "Not committed"
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                color: root.git.hash ? Theme.textPrimary : Theme.textFaint
                                font.pixelSize: Theme.fsBody
                                font.weight: Theme.wBody
                            }
                            Txt {
                                visible: !!root.git.hash
                                width: parent.width
                                text: (root.git.author || "") + " · " + Fmt.when(new Date((root.git.when || 0) * 1000)) + " · " + (root.git.hash || "")
                                elide: Text.ElideMiddle
                                color: Theme.textFaint
                                font.pixelSize: Theme.fsCaption
                                font.weight: Theme.wBody
                            }
                        }
                    }
                    Button {
                        visible: (root.git.url || "").length > 0
                        width: parent.width
                        icon: hostIcon.name
                        text: "open in " + repoCard.site
                        tip: root.git.url || ""
                        onClicked: Qt.openUrlExternally(root.git.url)
                    }
                }
            }

            // ── details
            Column {
                width: parent.width
                spacing: Theme.px(2)
                component Fact: Item {
                    property string label
                    property string value
                    property color valueColor: Theme.textBody
                    visible: value.length > 0
                    width: parent.width
                    height: Theme.px(26)
                    Txt {
                        text: parent.label.toUpperCase()
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.fsCaption * 0.14
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * 0.62
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                        text: parent.value
                        color: parent.valueColor
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsBody
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.divider }
                }
                Fact { label: "kind"; value: root.count > 1 || !root.has ? "" : Theme.cap(root.item.kind) }
                Fact {
                    label: "size"
                    value: !root.has ? "" : root.count > 1 ? Fmt.size(root.folder.selectedSize)
                        : !root.item.isDir ? Fmt.size(root.item.size)
                        : Fmt.isRemote(root.item.path) ? "—"
                        : root.measuredBytes < 0 ? "Calculating…"
                        : Fmt.size(root.measuredBytes) + " · " + root.measuredFiles + (root.measuredFiles === 1 ? " file" : " files")
                }
                Fact { label: "modified"; value: root.count > 1 || !root.has ? "" : Fmt.whenLong(root.item.modified) }
                Fact {
                    label: "git"
                    value: root.count > 1 || !root.has || !root.folder.branch.length || root.folder.gitChanges < 0 ? "" : root.folder.gitState(root.item.path)
                    valueColor: Fmt.gitColor(root.has ? root.item.git : "")
                }
                Fact { label: "permissions"; value: root.count > 1 || !root.has ? "" : Ops.permissions(root.item.path) }
            }

            // ── tags
            Flow {
                width: parent.width
                spacing: Theme.px(6)
                visible: root.has && root.count > 0 && !root.inTrash
                Repeater {
                    model: root.count === 1 ? root.tags : []
                    delegate: Rectangle {
                        required property string modelData
                        readonly property int colorIndex: Ops.tags.findIndex(t => t.name === modelData)
                        width: tagRow.implicitWidth + Theme.px(12)
                        height: Theme.controlSm - Theme.px(2)
                        radius: Theme.rControl
                        color: Theme.inner
                        Row {
                            id: tagRow
                            anchors.centerIn: parent
                            spacing: Theme.px(6)
                            Rectangle { width: Theme.px(7); height: width; radius: Theme.px(2); color: Fmt.tagColor(colorIndex); anchors.verticalCenter: parent.verticalCenter }
                            Txt { text: modelData; color: Theme.textBody; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody; anchors.verticalCenter: parent.verticalCenter }
                            Icon {
                                name: "x"
                                size: Theme.px(10)
                                color: untag.containsMouse ? Theme.textPrimary : Theme.textFaint
                                anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: untag; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Ops.setTag([root.item.path], modelData, false) }
                            }
                        }
                    }
                }
                Button {
                    id: tagButton
                    compact: true
                    icon: "tag"
                    text: "add tag"
                    onClicked: { const g = mapToItem(null, 0, height + Theme.px(4)); root.tagAsked(g.x, g.y) }
                }
            }

            // ── what to do with it
            Grid {
                id: actions
                width: parent.width
                columns: 2
                spacing: Theme.px(6)
                visible: root.has && root.count > 0
                readonly property real cell: (width - spacing) / 2
                readonly property bool one: root.count === 1
                Button {
                    width: actions.cell; visible: !root.inTrash; kind: "primary"; icon: "arrow-square-out"; text: "open"
                    onClicked: root.folder.selectedPaths().length ? Ops.open(root.folder.selectedPaths()) : null
                }
                Button {
                    width: actions.cell; visible: !root.inTrash && actions.one && root.has && !root.item.isDir; icon: "app-window"; text: "open with"
                    onClicked: { const g = mapToItem(null, 0, height + Theme.px(4)); root.openWith(g.x, g.y) }
                }
                Button {
                    width: actions.cell; visible: !root.inTrash && actions.one && root.has && !!root.item.isDir; icon: "terminal-window"; text: "open terminal"
                    onClicked: Ops.terminal(root.item.path)
                }
                Button { width: actions.cell; visible: !root.inTrash && actions.one; icon: "eye"; text: "quick look"; tip: "Quick Look (Space)"; onClicked: root.lookAsked() }
                Button { width: actions.cell; visible: !root.inTrash; icon: "pencil-simple"; text: "rename"; tip: "Rename (F2)"; onClicked: root.renameAsked() }
                Button { width: actions.cell; visible: !root.inTrash; icon: "copy-simple"; text: "duplicate"; tip: "Duplicate (Ctrl+Shift+D)"; onClicked: Ops.duplicate(root.folder.selectedPaths()) }
                Button {
                    width: actions.cell; visible: !root.inTrash && Ops.phones.length > 0; icon: "device-mobile"; text: "send to device"
                    onClicked: { const g = mapToItem(null, 0, height + Theme.px(4)); root.toPhone(g.x, g.y) }
                }
                Button {
                    width: actions.cell; visible: !root.inTrash && actions.one && Ops.isArchive(root.item.path); icon: "package"; text: "extract"
                    onClicked: Ops.extract(root.item.path)
                }
                Button {
                    width: actions.cell; visible: !root.inTrash && actions.one && Ops.isArchive(root.item.path); icon: "folder-open"; text: "extract to…"
                    onClicked: root.extractAsked()
                }
                Button {
                    width: actions.cell; visible: !root.inTrash && !(actions.one && Ops.isArchive(root.item.path)); icon: "file-zip"; text: "compress"
                    onClicked: root.compressAsked()
                }
                Button { width: actions.cell; visible: !root.inTrash && root.other.length > 0; icon: "copy"; text: "copy across"; tip: "Copy to " + Fmt.label(root.other); onClicked: root.sendAsked(false) }
                Button { width: actions.cell; visible: !root.inTrash && root.other.length > 0; icon: "arrow-right"; text: "move across"; tip: "Move to " + Fmt.label(root.other); onClicked: root.sendAsked(true) }
                Button {
                    width: actions.cell; visible: !root.inTrash; kind: "danger"; icon: "trash"; text: "move to trash"; tip: "Move to Trash (Delete)"
                    onClicked: Ops.trash(root.folder.selectedPaths())
                }
                Button { width: actions.cell; visible: root.inTrash; kind: "primary"; icon: "arrow-counter-clockwise"; text: "restore"; onClicked: Ops.restore(root.folder.selectedPaths()) }
                Button { width: actions.cell; visible: root.inTrash; kind: "danger"; icon: "x-circle"; text: "delete"; tip: "Delete permanently"; onClicked: root.deleteAsked() }
            }

            // the folder itself: nothing selected
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                visible: root.count === 0 && root.inTrash
                text: "Items stay in the Trash until it is emptied."
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
            // the folder itself: what the toolbar and menus used to hold
            Grid {
                id: here
                visible: root.count === 0 && !root.inTrash && root.folder && root.folder.mode === "folder"
                width: parent.width
                columns: 2
                spacing: Theme.px(6)
                readonly property real cell: (width - spacing) / 2
                readonly property bool pinned: Ops.places.length >= 0 && root.has && Ops.isPinned(root.item.path)
                Button { width: here.cell; icon: "folder-simple-plus"; text: "new folder"; tip: "New folder (Ctrl+Shift+N)"; onClicked: root.newAsked("folder") }
                Button { width: here.cell; icon: "file-plus"; text: "new file"; onClicked: root.newAsked("file") }
                Button { width: here.cell; icon: "clipboard"; text: "paste"; tip: "Paste (Ctrl+V)"; enabled: Ops.clipboardHasFiles; onClicked: root.pasteAsked(false) }
                Button { width: here.cell; icon: "link-simple"; text: "paste as link"; enabled: Ops.clipboardHasFiles; onClicked: root.pasteAsked(true) }
                Button { width: here.cell; icon: "terminal-window"; text: "open terminal"; tip: "Open terminal (Ctrl+Alt+T)"; onClicked: Ops.terminal(root.folder.path) }
                Button {
                    width: here.cell
                    icon: here.pinned ? "push-pin-slash" : "push-pin"
                    text: here.pinned ? "unpin" : "pin"
                    tip: (here.pinned ? "Unpin" : "Pin") + " (Ctrl+D)"
                    onClicked: here.pinned ? Ops.unpin(root.item.path) : Ops.pin(root.item.path)
                }
                Button { width: here.cell; icon: "selection-inverse"; text: "invert selection"; tip: "Invert selection (Ctrl+Shift+I)"; onClicked: root.folder.invertSelection() }
                Button { width: here.cell; icon: "selection-plus"; text: "select by pattern"; tip: "Select by pattern (Ctrl+Shift+P)"; onClicked: root.patternAsked() }
            }
            Button {
                visible: root.has && root.count <= 1 && !root.inTrash
                width: parent.width
                icon: "info"
                text: "properties"
                tip: "Properties (Alt+Enter)"
                onClicked: root.propertiesAsked()
            }
            Button {
                visible: root.inTrash && Ops.trashCount > 0 && root.count === 0
                kind: "danger"
                icon: "trash"
                text: "empty Trash"
                onClicked: root.emptyAsked()
            }
        }
    }

    // ── a copy / move / archive running (and how many wait behind it)
    Rectangle {
        id: job
        visible: Ops.busy
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: jobCol.implicitHeight + Theme.s3 * 2
        radius: Theme.rounding
        color: Theme.inner
        Column {
            id: jobCol
            anchors.fill: parent
            anchors.margins: Theme.s3
            spacing: Theme.px(6)
            Item {
                width: parent.width
                height: Theme.px(18)
                Txt {
                    text: Ops.jobKind.toUpperCase()
                    color: Theme.primary
                    font.pixelSize: Theme.fsCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.fsCaption * 0.14
                    anchors.verticalCenter: parent.verticalCenter
                }
                Txt {
                    anchors.right: cancel.left
                    anchors.rightMargin: Theme.px(6)
                    anchors.verticalCenter: parent.verticalCenter
                    text: Ops.jobEta >= 0 ? (Ops.jobEta < 60 ? Ops.jobEta + " s remaining" : Math.round(Ops.jobEta / 60) + " min remaining")
                        : Ops.jobFraction >= 0 ? Math.round(Ops.jobFraction * 100) + " %" : ""
                    color: Theme.textMuted
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                }
                IconButton {
                    id: cancel
                    compact: true
                    height: Theme.px(20)
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "x"
                    iconSize: Theme.px(11)
                    tip: Ops.queued ? "Cancel all" : "Cancel"
                    onClicked: Ops.cancelJob()
                }
            }
            Txt {
                width: parent.width
                elide: Text.ElideMiddle
                text: Ops.jobName + (Ops.jobDest.length ? "  →  " + Ops.jobDest : "")
                color: Theme.textPrimary
                font.pixelSize: Theme.fsBody
                font.weight: Theme.wStrong
            }
            Txt {
                visible: Ops.jobTotal > 0 || Ops.queued > 0
                text: (Ops.jobTotal > 0 ? Ops.jobDone + " of " + Ops.jobTotal + " files" : "") + (Ops.queued ? (Ops.jobTotal > 0 ? " · " : "") + Ops.queued + " queued" : "")
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
            Rectangle {
                width: parent.width
                height: Theme.px(4)
                radius: height / 2
                color: Theme.hoverBg
                Rectangle {
                    visible: Ops.jobFraction >= 0
                    height: parent.height
                    radius: height / 2
                    color: Theme.primary
                    width: parent.width * Math.max(0, Ops.jobFraction)
                    Behavior on width { NumberAnimation { duration: 120 } }
                }
                Rectangle {                    // unknown amount: a slice sweeping back and forth
                    id: sweep
                    visible: Ops.jobFraction < 0
                    height: parent.height
                    radius: height / 2
                    color: Theme.primary
                    width: parent.width * 0.3
                    SequentialAnimation on x {
                        running: sweep.visible && Ops.busy
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: sweep.parent.width * 0.7; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: sweep.parent.width * 0.7; to: 0; duration: 900; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }
}
