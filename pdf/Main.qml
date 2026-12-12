import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade
import ShadePdf

// shade pdf: a glass window (the compositor blurs behind it) with thumbnails, the pages,
// and the outline / annotations. Highlights and notes are written into the PDF on save.
Window {
    id: win
    width: Store.number("pdf/width", 1500)
    height: Store.number("pdf/height", 960)
    minimumWidth: 720
    minimumHeight: 480
    visible: true
    color: Theme.windowTint
    title: doc.pageCount ? (doc.dirty ? "• " : "") + doc.fileName + " — shade pdf" : "shade pdf"

    property bool showThumbs: Store.flag("pdf/thumbs", true)
    property bool showSide: Store.flag("pdf/side", true)
    property bool dark: Store.flag("pdf/dark", false)          // Ctrl+R
    property string tool: "select"
    property int inkIndex: 0
    readonly property var inks: [Theme.yellow, Theme.green, Theme.primary, Theme.tertiary, Theme.red]
    property var recent: Store.list("pdf/recent")
    property int hitIndex: -1
    property bool closing: false

    PdfDocument {
        id: doc
        onLoaded: {
            if (win.spot) { if (pageCount) respot.restart(); else win.spot = null; return; }
            if (!pageCount) return;
            win.recent = Store.pushRecent("pdf/recent", path);
            side.mode = outline.length ? 0 : 1;
            restore.page = Store.number("pdf/page/" + path, 0);
            restore.zoom = Store.number("pdf/zoom/" + path, 0);
            restore.restart();
        }
        onHitsChanged: if (win.hitIndex < 0 && hits.length) { win.hitIndex = 0; showHit(); }
        // another program rewrote the file: follow it, unless that would drop unsaved annotations
        onChangedOnDisk: dirty ? win.changedOnDisk = true : win.reload()
    }

    // ── reload in place: same zoom, same spot on the page, same search
    property var spot: null
    property bool changedOnDisk: false
    function save() {
        if (!doc.dirty) return true;
        spot = { x: pages.contentX, y: pages.contentY, zoom: pages.zoom };
        if (doc.save()) return true;
        spot = null;
        return false;
    }
    function reload() {
        changedOnDisk = false;
        spot = { x: pages.contentX, y: pages.contentY, zoom: pages.zoom };
        hitIndex = -1;
        pages.currentHit = -1;
        pages.clearSelection();
        doc.reload();
    }
    Timer {
        id: respot
        interval: 30
        onTriggered: {
            const s = win.spot;
            win.spot = null;
            if (!s) return;
            pages.zoom = s.zoom;
            pages.forceLayout();
            pages.contentX = pages.clampX(s.x);
            pages.contentY = pages.clampY(s.y);
            if (finder.visible && find.text.length) doc.search(find.text);
        }
    }

    Component.onCompleted: if (startFile.length) doc.open(startFile)
    // once the window has its size: the zoom and page this file was left at (else fit width)
    Timer {
        id: restore
        property real page: 0
        property real zoom: 0
        interval: 30
        onTriggered: { if (zoom > 0) pages.zoom = zoom; else win.fitWidth(); pages.jump(page) }
    }
    onClosing: (close) => {
        Store.setValue("pdf/width", width);
        Store.setValue("pdf/height", height);
        Store.setValue("pdf/thumbs", showThumbs);
        Store.setValue("pdf/side", showSide);
        Store.setValue("pdf/dark", dark);
        remember();
        if (doc.dirty && !closing) { close.accepted = false; confirm.open(); }
    }

    function remember() {
        if (!doc.pageCount) return;
        Store.setValue("pdf/page/" + doc.path, pages.currentPage);
        Store.setValue("pdf/zoom/" + doc.path, pages.zoom);
    }
    function openFile(f) { remember(); hitIndex = -1; changedOnDisk = false; finder.dismiss(); doc.open(f); }
    function fitWidth() {
        if (!doc.pageCount) return;
        const avail = pages.width - pages.gap * 4;
        pages.zoom = Math.max(0.25, Math.min(3, (avail - pages.gap * (pages.perRow - 1)) / (doc.pageWidth(0) * pages.perRow * 96 / 72)));
    }
    function fitPage() {
        if (!doc.pageCount) return;
        const zh = (pages.height - pages.gap * 2.5) / (doc.pageHeight(0) * 96 / 72);
        const zw = (pages.width - pages.gap * 4 - pages.gap * (pages.perRow - 1)) / (doc.pageWidth(0) * pages.perRow * 96 / 72);
        pages.zoom = Math.max(0.25, Math.min(zh, zw));
    }
    function showHit() {
        if (hitIndex < 0 || hitIndex >= doc.hits.length) return;
        const h = doc.hits[hitIndex];
        pages.currentHit = hitIndex;
        pages.jump(h.page, Math.max(0, h.y - Theme.px(120) / pages.ppt));
    }
    function stepHit(d) {
        if (!doc.hits.length) return;
        hitIndex = (hitIndex + d + doc.hits.length) % doc.hits.length;
        showHit();
    }

    FileDialog {
        id: openDialog
        title: "Open a document"
        nameFilters: ["Documents (*.pdf *.epub *.xps *.oxps *.cbz *.fb2 *.mobi)", "All files (*)"]
        onAccepted: win.openFile(selectedFile.toString())
    }

    // keyboard
    Shortcut { sequences: [StandardKey.Open]; onActivated: openDialog.open() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: finder.show() }
    Shortcut { sequences: [StandardKey.Save]; onActivated: win.save() }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: doc.undo() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Y"]; onActivated: doc.redo() }
    Shortcut { sequences: [StandardKey.Copy]; onActivated: doc.copyText(pages.selectionText()) }
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; onActivated: pages.zoomBy(1.15) }
    Shortcut { sequences: [StandardKey.ZoomOut]; onActivated: pages.zoomBy(1 / 1.15) }
    Shortcut { sequence: "Ctrl+0"; onActivated: win.fitWidth() }
    Shortcut { sequence: "Ctrl+9"; onActivated: win.fitPage() }
    Shortcut { sequence: "F3"; onActivated: win.stepHit(1) }
    Shortcut { sequence: "Shift+F3"; onActivated: win.stepHit(-1) }
    Shortcut { sequence: "Escape"; onActivated: { if (finder.visible) finder.dismiss(); pages.clearSelection(); win.tool = "select"; pages.forceActiveFocus() } }
    Shortcut { sequence: "Ctrl+B"; onActivated: win.showThumbs = !win.showThumbs }
    Shortcut { sequence: "Ctrl+R"; onActivated: win.dark = !win.dark }
    Shortcut { sequence: "Ctrl+Shift+B"; onActivated: win.showSide = !win.showSide }

    DropArea {
        anchors.fill: parent
        onDropped: (drop) => { if (drop.hasUrls) win.openFile(drop.urls[0].toString()) }
    }

    ScaleKeys { anchors.fill: parent }

    Item {
        id: root
        anchors.fill: parent
        anchors.leftMargin: Theme.padX
        anchors.rightMargin: Theme.padX
        // the toolbar sheds detail as the window narrows (thresholds = the rows' measured widths):
        // 0 everything · 1 icons only · 2 no inks or zoom steps · 3 just paging and the tools
        readonly property int level: width >= Theme.px(1280) ? 0 : width >= Theme.px(1070) ? 1
                                   : width >= Theme.px(780) ? 2 : 3

        // ── toolbar
        Row {
            id: toolbar
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            spacing: Theme.px(6)
            enabled: doc.pageCount > 0
            opacity: enabled ? 1 : 0.4

            IconButton { compact: true; icon: "sidebar-simple"; checked: thumbs.visible; enabled: thumbs.fits; tip: "pages (Ctrl+B)"; onClicked: win.showThumbs = !win.showThumbs }
            Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; icon: "caret-left"; tip: "previous page"; onClicked: pages.jump(Math.max(0, pages.currentPage - pages.perRow)) }
            Rectangle {
                height: Theme.controlSm
                width: pageRow.implicitWidth + Theme.px(20)
                radius: Theme.rControl
                color: Theme.inner
                Row {
                    id: pageRow
                    anchors.centerIn: parent
                    spacing: Theme.px(6)
                    Icon { name: "file-text"; size: Theme.px(13); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                    TextInput {
                        id: pageInput
                        text: pages.currentPage + 1
                        color: Theme.textPrimary
                        font.family: Theme.font
                        font.styleName: ""
                        font.pixelSize: Theme.fsBody
                        font.weight: Theme.wStrong
                        validator: IntValidator { bottom: 1; top: Math.max(1, doc.pageCount) }
                        selectByMouse: true
                        onAccepted: { pages.jump(parseInt(text) - 1); pages.forceActiveFocus() }
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: "/ " + doc.pageCount
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsBody
                        font.weight: Theme.wBody
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
            IconButton { compact: true; icon: "caret-right"; tip: "next page"; onClicked: pages.jump(Math.min(doc.pageCount - 1, pages.currentPage + pages.perRow)) }
            Divider { vertical: true; visible: root.level < 3; anchors.verticalCenter: parent.verticalCenter }
            IconButton { compact: true; visible: root.level < 2; icon: "magnifying-glass-minus"; tip: "zoom out (Ctrl+−)"; onClicked: pages.zoomBy(1 / 1.15) }
            Txt {
                visible: root.level < 3
                width: Theme.px(52)
                text: Math.round(pages.zoom * 100) + " %"
                horizontalAlignment: Text.AlignHCenter
                color: Theme.textPrimary
                font.pixelSize: Theme.fsBody
                font.weight: Theme.wStrong
                anchors.verticalCenter: parent.verticalCenter
            }
            IconButton { compact: true; visible: root.level < 2; icon: "magnifying-glass-plus"; tip: "zoom in (Ctrl++)"; onClicked: pages.zoomBy(1.15) }
            Button { compact: true; visible: root.level < 3; icon: "arrows-out-simple"; text: root.level ? "" : "width"; tip: "fit width (Ctrl+0)"; onClicked: win.fitWidth() }
            Button { compact: true; visible: root.level < 3; icon: "corners-out"; text: root.level ? "" : "page"; tip: "fit page (Ctrl+9)"; onClicked: win.fitPage() }
            Seg {
                visible: root.level < 3
                height: Theme.controlSm
                iconsOnly: root.level > 0
                model: [{ text: "single", icon: "file" }, { text: "two-up", icon: "book-open" }]
                currentIndex: pages.perRow - 1
                onActivated: (i) => { const p = pages.currentPage; pages.perRow = i + 1; Qt.callLater(() => pages.jump(p)) }
            }
        }

        Row {
            anchors.top: parent.top
            anchors.topMargin: Theme.s3
            anchors.right: parent.right
            spacing: Theme.px(6)

            Row {
                spacing: Theme.px(6)
                enabled: doc.pageCount > 0
                opacity: enabled ? 1 : 0.4
                Seg {
                    height: Theme.controlSm
                    iconsOnly: true
                    model: [{ text: "select text (V)", icon: "cursor-text" },
                            { text: "highlight (H)", icon: "highlighter" },
                            { text: "note (N)", icon: "note-pencil" }]
                    currentIndex: ["select", "highlight", "note"].indexOf(win.tool)
                    onActivated: (i) => win.tool = ["select", "highlight", "note"][i]
                }
                Repeater {
                    model: root.level < 2 ? win.inks : []
                    delegate: Rectangle {
                        required property color modelData
                        required property int index
                        width: Theme.controlSm; height: Theme.controlSm
                        radius: Theme.rControl
                        color: index === win.inkIndex ? Theme.selBg : inkArea.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: index === win.inkIndex ? Theme.selOutline : 0
                        border.color: Theme.primary
                        Rectangle { anchors.centerIn: parent; width: Theme.px(14); height: Theme.px(14); radius: Theme.px(2); color: modelData }
                        MouseArea {
                            id: inkArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { win.inkIndex = index; if (win.tool === "select") win.tool = "highlight" }
                        }
                    }
                }
                Divider { vertical: true; anchors.verticalCenter: parent.verticalCenter }
                IconButton { compact: true; icon: "arrow-u-up-left"; tip: "undo (Ctrl+Z)"; enabled: doc.canUndo; onClicked: doc.undo() }
                IconButton { compact: true; icon: "arrow-u-up-right"; tip: "redo (Ctrl+Shift+Z)"; enabled: doc.canRedo; onClicked: doc.redo() }
                Button {
                    compact: true
                    icon: "floppy-disk"
                    text: root.level >= 2 ? "" : doc.dirty ? "save" : "saved"
                    kind: doc.dirty ? "primary" : "plain"
                    enabled: doc.editable && doc.dirty
                    tip: "write highlights and notes into the file (Ctrl+S)"
                    onClicked: win.save()
                }
                IconButton { compact: true; icon: "moon"; checked: win.dark; tip: "dark pages: inverted grey (Ctrl+R)"; onClicked: win.dark = !win.dark }
                IconButton { compact: true; icon: "magnifying-glass"; checked: finder.visible; tip: "find in document (Ctrl+F)"; onClicked: finder.visible ? finder.dismiss() : finder.show() }
                IconButton { compact: true; icon: "sidebar"; checked: side.visible; enabled: side.fits; tip: "outline & notes (Ctrl+Shift+B)"; onClicked: win.showSide = !win.showSide }
            }
            IconButton { compact: true; icon: "folder-open"; tip: "open (Ctrl+O)"; onClicked: openDialog.open() }
        }

        Divider {
            id: rule
            anchors.top: toolbar.bottom
            anchors.topMargin: Theme.s3
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: -Theme.padX
            anchors.rightMargin: -Theme.padX
        }

        // ── thumbnails
        ListView {
            id: thumbs
            readonly property bool fits: root.width >= Theme.px(860)
            visible: win.showThumbs && doc.pageCount > 0 && fits
            width: visible ? Theme.px(150) : 0
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.leftMargin: -Theme.padX
            clip: true
            spacing: Theme.s3
            topMargin: Theme.s4
            bottomMargin: Theme.s4
            cacheBuffer: 1200
            model: doc.pageCount
            currentIndex: pages.currentPage
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: thumbs }
            delegate: Item {
                required property int index
                width: thumbs.width
                height: thumb.height + Theme.px(22)
                Rectangle {
                    id: thumb
                    width: Theme.px(96)
                    height: width * doc.pageHeight(index) / doc.pageWidth(index)
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#ffffff"            // the pages as printed, also with dark pages (Ctrl+R)
                    Image {
                        anchors.fill: parent
                        asynchronous: true
                        smooth: true
                        source: "image://page/" + doc.key + "/" + index + "/" + Math.round(thumb.width / doc.pageWidth(index) * Screen.devicePixelRatio * 1000) + "/0"
                    }
                }
                Rectangle {
                    anchors.fill: thumb
                    anchors.margins: -Theme.px(4)
                    color: "transparent"
                    radius: Theme.px(3)
                    border.width: Theme.selOutline
                    border.color: index === pages.currentPage ? Theme.primary : "transparent"
                }
                Txt {
                    anchors.top: thumb.bottom
                    anchors.topMargin: Theme.px(6)
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: index + 1
                    color: index === pages.currentPage ? Theme.textPrimary : Theme.textFaint
                    font.pixelSize: Theme.fsCaption
                    font.weight: index === pages.currentPage ? Theme.wHeavy : Theme.wBody
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pages.jump(index)
                }
            }
        }
        Rectangle {
            visible: thumbs.visible
            width: 1
            color: Theme.divider
            anchors.left: thumbs.right
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
        }

        // ── pages
        PageView {
            id: pages
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
            anchors.left: thumbs.visible ? thumbs.right : parent.left
            anchors.leftMargin: thumbs.visible ? 1 : -Theme.padX
            anchors.right: side.visible ? side.left : parent.right
            anchors.rightMargin: side.visible ? Theme.padX : -Theme.padX
            visible: doc.pageCount > 0
            doc: doc
            dark: win.dark
            tool: win.tool
            ink: win.inks[win.inkIndex]
            focus: true
            onNoteRequested: (page, x, y, gx, gy) => noteBox.ask(page, x, y, gx, gy)
            onNoteOpened: (note, gx, gy) => noteBox.show(note, gx, gy)
            onLinkOpened: (uri) => Qt.openUrlExternally(uri)
            onCurrentPageChanged: saveSpot.restart()
            Keys.onPressed: (e) => {
                if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return;
                if (e.key === Qt.Key_J || e.key === Qt.Key_Down) { pages.scrollBy(0, Theme.px(110)); e.accepted = true }
                else if (e.key === Qt.Key_K || e.key === Qt.Key_Up) { pages.scrollBy(0, -Theme.px(110)); e.accepted = true }
                else if (e.key === Qt.Key_V) { win.tool = "select"; e.accepted = true }
                else if (e.key === Qt.Key_H) { win.tool = "highlight"; e.accepted = true }
                else if (e.key === Qt.Key_N) { win.tool = "note"; e.accepted = true }
                else if (e.key === Qt.Key_Home) { pages.jump(0); e.accepted = true }
                else if (e.key === Qt.Key_End) { pages.jump(doc.pageCount - 1); e.accepted = true }
                else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_Space) { pages.scrollBy(0, pages.height * 0.9); e.accepted = true }
                else if (e.key === Qt.Key_PageUp) { pages.scrollBy(0, -pages.height * 0.9); e.accepted = true }
                else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_5) { win.inkIndex = e.key - Qt.Key_1; e.accepted = true }
            }
            Timer { id: saveSpot; interval: 800; onTriggered: win.remember() }
        }

        // ── find in document: Ctrl+F opens it over the top right of the pages, Esc closes it
        Rectangle {
            id: finder
            visible: false
            z: 10
            anchors.top: rule.bottom
            anchors.topMargin: Theme.s3
            anchors.right: pages.right
            anchors.rightMargin: Theme.s4
            width: findRow.implicitWidth + Theme.s2 * 2
            height: findRow.implicitHeight + Theme.s2 * 2
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: Theme.borderWidth
            border.color: Theme.border

            function show() {
                if (!doc.pageCount) return;
                visible = true;
                find.input.forceActiveFocus();
                find.input.selectAll();
            }
            function dismiss() {
                visible = false;
                find.text = "";
                pages.forceActiveFocus();
            }

            Row {
                id: findRow
                anchors.centerIn: parent
                spacing: Theme.px(4)
                Field {
                    id: find
                    width: Math.min(Theme.px(260), root.width / 3)
                    height: Theme.controlSm
                    icon: "magnifying-glass"
                    placeholder: "find in document"
                    onTextChanged: searchDelay.restart()
                    onAccepted: win.stepHit(1)
                    onEscaped: finder.dismiss()
                    Timer { id: searchDelay; interval: 250; onTriggered: { win.hitIndex = -1; pages.currentHit = -1; doc.search(find.text) } }
                }
                Txt {
                    text: !find.text.length ? "" : doc.searching ? "…" : doc.hits.length ? (win.hitIndex + 1) + " / " + doc.hits.length : "none"
                    color: Theme.textFaint
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsCaption
                    width: Theme.px(54)
                    horizontalAlignment: Text.AlignHCenter
                    anchors.verticalCenter: parent.verticalCenter
                }
                IconButton { compact: true; icon: "caret-up"; tip: "previous match (Shift+F3)"; enabled: doc.hits.length > 0; onClicked: win.stepHit(-1) }
                IconButton { compact: true; icon: "caret-down"; tip: "next match (Enter · F3)"; enabled: doc.hits.length > 0; onClicked: win.stepHit(1) }
                IconButton { compact: true; icon: "x"; tip: "close (Esc)"; onClicked: finder.dismiss() }
            }
        }

        // ── the file changed on disk while there are unsaved annotations: reloading would drop them
        Rectangle {
            visible: win.changedOnDisk
            z: 10
            anchors.horizontalCenter: pages.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s4
            width: changedRow.implicitWidth + Theme.s2 * 2
            height: changedRow.implicitHeight + Theme.s2 * 2
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: Theme.borderWidth
            border.color: Theme.orange
            Row {
                id: changedRow
                anchors.centerIn: parent
                spacing: Theme.px(6)
                Icon { name: "warning-circle"; size: Theme.px(15); color: Theme.orange; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: "the file changed on disk"
                    color: Theme.textPrimary
                    font.weight: Theme.wBody
                    font.pixelSize: Theme.fsBody
                    anchors.verticalCenter: parent.verticalCenter
                }
                Item { width: Theme.s2; height: 1 }
                Button { compact: true; kind: "danger"; icon: "arrow-clockwise"; text: "reload"; tip: "drops the unsaved annotations"; onClicked: win.reload() }
                IconButton { compact: true; icon: "x"; tip: "keep this version (saving then writes the whole file)"; onClicked: win.changedOnDisk = false }
            }
        }

        // ── outline & annotations
        Sidebar {
            id: side
            readonly property bool fits: root.width >= Theme.px(1060)
            visible: win.showSide && doc.pageCount > 0 && fits
            width: visible ? Theme.px(320) : 0
            anchors.top: rule.bottom
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.padY
            anchors.right: parent.right
            doc: doc
            currentPage: pages.currentPage
            onJump: (page, y) => pages.jump(page, y)
        }
        Rectangle {
            visible: side.visible
            width: 1
            color: Theme.divider
            anchors.right: side.left
            anchors.rightMargin: Theme.padX
            anchors.top: rule.bottom
            anchors.bottom: parent.bottom
        }

        // ── empty state: open or pick a recent file
        Column {
            visible: doc.pageCount === 0
            anchors.top: rule.bottom
            anchors.topMargin: Theme.px(80)
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(Theme.px(460), root.width)
            spacing: Theme.s3
            Icon { name: "file-pdf"; weight: "duotone"; size: Theme.px(48); color: Theme.tick; anchors.horizontalCenter: parent.horizontalCenter }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: doc.error.length ? "couldn't open that file" : "open a document"
                color: Theme.textPrimary
                font.pixelSize: Theme.fsTitle
                font.weight: Theme.wStrong
            }
            Txt {
                anchors.horizontalCenter: parent.horizontalCenter
                text: doc.error.length ? doc.error : "PDF, EPUB, XPS, CBZ · drop a file here or press Ctrl+O"
                color: Theme.textFaint
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
            Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: openDialog.open() }
            Item { width: 1; height: Theme.s3 }
            Section { width: parent.width; visible: win.recent.length > 0; icon: "clock-counter-clockwise"; text: "recent" }
            Repeater {
                model: win.recent
                delegate: Rectangle {
                    required property string modelData
                    width: parent.width
                    height: Theme.px(38)
                    radius: Theme.rControl
                    color: rec.containsMouse ? Theme.hoverBg : Theme.inner
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.px(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(10)
                        Icon { name: "file-pdf"; size: Theme.px(15); color: Theme.red; anchors.verticalCenter: parent.verticalCenter }
                        Column {
                            width: parent.width - Theme.px(30)
                            anchors.verticalCenter: parent.verticalCenter
                            Txt {
                                width: parent.width
                                text: modelData.split("/").pop()
                                elide: Text.ElideMiddle
                                color: Theme.textPrimary
                                font.pixelSize: Theme.fsBody
                                font.weight: Theme.wStrong
                            }
                            Txt {
                                width: parent.width
                                text: modelData.replace(/\/[^/]*$/, "")
                                elide: Text.ElideMiddle
                                color: Theme.textFaint
                                font.pixelSize: Theme.fsCaption
                                font.weight: Theme.wBody
                            }
                        }
                    }
                    MouseArea { id: rec; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.openFile(modelData) }
                }
            }
        }
    }

    // ── note popup: type a new note where you clicked, or read, edit and recolour one (click it)
    Popup {
        id: noteBox
        property int page
        property real px
        property real py
        property int index: -1                // the note's annotation index; -1: a new note
        property string original: ""
        property color originalInk
        property color ink: win.inks[win.inkIndex]
        width: Theme.px(320)
        function place(gx, gy) { noteBox.x = gx; noteBox.y = gy + Theme.s2; }   // Popup keeps it inside the window
        function ask(page, x, y, gx, gy) {
            noteBox.page = page; px = x; py = y;
            index = -1;
            ink = win.inks[win.inkIndex];
            noteText.text = "";
            place(gx, gy);
            open();
            noteText.forceActiveFocus();
        }
        function show(note, gx, gy) {
            noteBox.page = note.page;
            index = note.index;
            original = note.text;
            originalInk = note.color;
            ink = note.color;
            noteText.text = note.text;
            place(gx, gy);
            open();
            noteText.forceActiveFocus();
            noteText.cursorPosition = noteText.length;
        }
        function commit() {
            const t = noteText.text.trim();
            if (index < 0) {
                if (t.length) doc.addNote(page, px, py, t, ink);
            } else if (!t.length) {
                doc.removeAnnotation(page, index);
            } else if (t !== original || !Qt.colorEqual(ink, originalInk)) {
                doc.editAnnotation(page, index, t, ink);
            }
            close();
        }
        contentItem: Column {
            spacing: Theme.s2
            Section { width: parent.width; icon: "note-pencil"; text: "note"; context: "p. " + (noteBox.page + 1) }
            Rectangle {
                width: parent.width
                height: Math.max(Theme.px(90), Math.min(Theme.px(240), noteText.implicitHeight + Theme.s2 * 2))
                radius: Theme.rControl
                color: Theme.inner
                border.width: 1
                border.color: noteText.activeFocus ? Theme.primary : Theme.line
                Flickable {
                    id: noteFlick
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    clip: true
                    contentWidth: width
                    contentHeight: noteText.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: Scroll {}
                    SmoothScroll { flickable: noteFlick }
                    TextEdit {
                        id: noteText
                        width: noteFlick.width
                        wrapMode: TextEdit.Wrap
                        color: Theme.textPrimary
                        font.family: Theme.font
                        font.styleName: ""
                        font.weight: Theme.wBody
                        font.pixelSize: Theme.fsBody
                        selectionColor: Theme.soft(Theme.primary, 0.35)
                        selectByMouse: true
                        onCursorRectangleChanged: {
                            const r = cursorRectangle;
                            if (r.y < noteFlick.contentY) noteFlick.contentY = r.y;
                            else if (r.y + r.height > noteFlick.contentY + noteFlick.height)
                                noteFlick.contentY = r.y + r.height - noteFlick.height;
                        }
                        Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ControlModifier) noteBox.commit(); else e.accepted = false }
                    }
                }
            }
            Row {                             // the note's colour
                spacing: Theme.px(4)
                Repeater {
                    model: win.inks
                    delegate: Rectangle {
                        required property color modelData
                        readonly property bool on: Qt.colorEqual(modelData, noteBox.ink)
                        width: Theme.controlSm; height: Theme.controlSm
                        radius: Theme.rControl
                        color: on ? Theme.selBg : swatch.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: on ? Theme.selOutline : 0
                        border.color: Theme.primary
                        Rectangle { anchors.centerIn: parent; width: Theme.px(14); height: Theme.px(14); radius: Theme.px(2); color: modelData }
                        MouseArea { id: swatch; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: noteBox.ink = modelData }
                    }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                IconButton {
                    visible: noteBox.index >= 0
                    compact: true
                    icon: "trash"
                    kind: "danger"
                    tip: "delete the note"
                    onClicked: { doc.removeAnnotation(noteBox.page, noteBox.index); noteBox.close() }
                }
                Button { compact: true; text: "cancel"; onClicked: noteBox.close() }
                Button {
                    compact: true
                    kind: "primary"
                    icon: noteBox.index < 0 ? "plus" : "check"
                    text: noteBox.index < 0 ? "add" : "save"
                    tip: "Ctrl+Enter"
                    onClicked: noteBox.commit()
                }
            }
        }
    }

    // ── unsaved changes on close
    Popup {
        id: confirm
        anchors.centerIn: parent
        width: Theme.px(400)
        modal: true
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "unsaved annotations" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Write your highlights and notes into " + doc.fileName + " before closing?"
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: confirm.close() }
                Button { compact: true; kind: "danger"; icon: "trash"; text: "discard"; onClicked: { win.closing = true; win.close() } }
                Button { compact: true; kind: "primary"; icon: "floppy-disk"; text: "save"; onClicked: { if (win.save()) { win.closing = true; win.close() } } }
            }
        }
    }
}
