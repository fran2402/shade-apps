import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import Shade
import ShadeEdit

// shade edit: markdown, formatted as you type. The file stays plain markdown (GitHub dialect);
// the look comes from the Decorator, so headings, code and links never leak into the text.
Window {
    id: win
    width: Store.number("edit/width", 1400)
    height: Store.number("edit/height", 920)
    minimumWidth: 640
    minimumHeight: 420
    visible: true
    color: Theme.windowTint
    title: (dh.modified ? "• " : "") + dh.fileName + " — shade edit"

    property bool showOutline: Store.flag("edit/outline", true)
    property bool focusMode: false
    property bool sourceMode: false
    property bool closing: false
    property string notice: ""

    DocumentHandler {
        id: dh
        document: area.textDocument
        cursorPosition: area.cursorPosition
        selectionStart: area.selectionStart
        selectionEnd: area.selectionEnd
        colors: ({ text: Theme.textBody, heading: Theme.textPrimary, muted: Theme.textMuted,
                   faint: Theme.textFaint, accent: Theme.primary, code: Theme.tertiary,
                   well: Theme.inner, line: Theme.line, size: Theme.px(14) })
        onError: (m) => win.say(m)
        onLoaded: {
            refit.restart();          // the column may only now have its width
            area.cursorPosition = 0;
            flick.contentY = 0;
            if (fileUrl.toString().length) Store.setValue("edit/last", fileUrl.toString());
        }
    }

    Component.onCompleted: {
        const last = Store.value("edit/last", "");
        // after the first frame: the text area has its final font by then
        if (startFile.length) Qt.callLater(dh.load, "file://" + startFile);
        else if (String(last).length) Qt.callLater(dh.load, last);
        area.forceActiveFocus();
    }
    onClosing: (close) => {
        Store.setValue("edit/width", width);
        Store.setValue("edit/height", height);
        Store.setValue("edit/outline", showOutline);
        if (closing) return;
        if (sourceMode) leaveSource();
        if (dh.modified && dh.fileUrl.toString().length) dh.save();
        else if (dh.modified) { close.accepted = false; confirm.open(); }
    }

    // a new interface scale: lay the note out again at the new sizes, staying where we were
    Connections {
        target: Theme
        function onScaleChanged() { Qt.callLater(win.reflow) }
    }
    function reflow() {
        const pos = area.cursorPosition, y = flick.contentY;
        dh.reflow();
        area.cursorPosition = Math.min(pos, area.length);
        flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
    }

    function say(m) { notice = m; noticeTimer.restart(); }
    Timer { id: noticeTimer; interval: 4000; onTriggered: win.notice = "" }

    function openFile(url) {
        if (sourceMode) leaveSource();
        if (dh.modified && dh.fileUrl.toString().length) dh.save();
        dh.load(url);
        area.forceActiveFocus();
    }
    function newNote() {
        if (dh.modified && dh.fileUrl.toString().length) dh.save();
        dh.newFile();
        area.forceActiveFocus();
    }
    function enterSource() { src.text = dh.markdown(); sourceMode = true; src.forceActiveFocus(); }
    function leaveSource() {
        if (src.text !== dh.markdown()) dh.setMarkdown(src.text);
        sourceMode = false;
        area.forceActiveFocus();
    }
    function block(kind) {
        switch (kind) {
        case "p": dh.setList(""); dh.setHeading(0); if (dh.quote) dh.toggleQuote(); if (dh.codeBlock) dh.toggleCodeBlock(); break;
        case "h1": dh.setHeading(1); break;
        case "h2": dh.setHeading(2); break;
        case "h3": dh.setHeading(3); break;
        case "bullet": case "number": case "task": dh.setList(kind); break;
        case "quote": dh.toggleQuote(); break;
        case "code": dh.toggleCodeBlock(); break;
        case "table": dh.insertTable(3, 3); break;
        case "rule": dh.insertRule(); break;
        case "image": imageDialog.open(); break;
        }
        area.forceActiveFocus();
    }
    function openLink(href) {
        if (!href.length) return;
        if (/^[a-z]+:/i.test(href)) { Qt.openUrlExternally(href); return; }
        const target = String(dh.folder) + "/" + href;
        if (/\.(md|markdown|txt)$/i.test(href)) openFile(target);
        else Qt.openUrlExternally(target);
    }
    function jumpTo(pos) {
        area.cursorPosition = pos;
        const r = area.positionToRectangle(pos);
        flick.contentY = Math.max(0, Math.min(r.y - Theme.px(40), flick.contentHeight - flick.height));
        area.forceActiveFocus();
    }

    FileDialog {
        id: openDialog
        title: "Open a note"
        currentFolder: dh.folder
        nameFilters: ["Markdown (*.md *.markdown)", "Text (*.txt)", "All files (*)"]
        onAccepted: win.openFile(selectedFile)
    }
    FileDialog {
        id: saveDialog
        title: "Save the note as"
        fileMode: FileDialog.SaveFile
        currentFolder: dh.folder
        defaultSuffix: "md"
        nameFilters: ["Markdown (*.md)"]
        onAccepted: { if (dh.saveAs(selectedFile) && win.closing) win.close() }
        onRejected: win.closing = false
    }
    FileDialog {
        id: imageDialog
        title: "Insert an image"
        currentFolder: dh.folder
        nameFilters: ["Images (*.png *.jpg *.jpeg *.gif *.svg *.webp)"]
        onAccepted: dh.insertImage(selectedFile)
    }

    Shortcut { sequences: [StandardKey.Open]; onActivated: openDialog.open() }
    Shortcut { sequences: [StandardKey.Save]; onActivated: dh.fileUrl.toString().length ? dh.save() : saveDialog.open() }
    Shortcut { sequences: [StandardKey.SaveAs]; onActivated: saveDialog.open() }
    Shortcut { sequences: [StandardKey.New]; onActivated: win.newNote() }
    Shortcut { sequences: [StandardKey.Bold]; onActivated: dh.toggleBold() }
    Shortcut { sequences: [StandardKey.Italic]; onActivated: dh.toggleItalic() }
    Shortcut { sequences: [StandardKey.Underline]; onActivated: dh.toggleUnderline() }
    Shortcut { sequence: "Ctrl+Shift+X"; onActivated: dh.toggleStrike() }
    Shortcut { sequence: "Ctrl+E"; onActivated: dh.toggleCode() }
    Shortcut { sequence: "Ctrl+K"; onActivated: linkBox.ask() }
    Shortcut { sequence: "Ctrl+0"; onActivated: win.block("p") }
    Shortcut { sequence: "Ctrl+1"; onActivated: win.block("h1") }
    Shortcut { sequence: "Ctrl+2"; onActivated: win.block("h2") }
    Shortcut { sequence: "Ctrl+3"; onActivated: win.block("h3") }
    Shortcut { sequence: "Ctrl+Shift+8"; onActivated: win.block("bullet") }
    Shortcut { sequence: "Ctrl+Shift+7"; onActivated: win.block("number") }
    Shortcut { sequence: "Ctrl+Shift+9"; onActivated: win.block("task") }
    Shortcut { sequence: "Ctrl+Shift+M"; onActivated: win.sourceMode ? win.leaveSource() : win.enterSource() }
    Shortcut { sequence: "Ctrl+\\"; onActivated: win.focusMode = !win.focusMode }
    Shortcut { sequence: "Escape"; enabled: win.focusMode; onActivated: win.focusMode = false }

    // ── autosave a moment after typing stops; stats and outline a little sooner
    Timer { id: autosave; interval: 1200; onTriggered: if (dh.modified && dh.fileUrl.toString().length && !win.sourceMode) dh.save() }
    Timer { id: restat; interval: 250; onTriggered: dh.refresh() }

    ScaleKeys { anchors.fill: parent }

    Item {
        id: root
        anchors.fill: parent

        // ── the tools, down the left side; a short window wraps them into a second column
        Flow {
            id: rail
            visible: !win.focusMode
            width: visible ? implicitWidth : 0
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.margins: Theme.s3
            flow: Flow.TopToBottom
            spacing: Theme.px(4)
            readonly property bool fmt: !win.sourceMode

            component Gap: Item {
                width: Theme.controlSm
                height: Theme.px(9)
                Rectangle { anchors.centerIn: parent; width: parent.width - Theme.px(8); height: 1; color: Theme.divider }
            }

            IconButton { compact: true; icon: "plus"; tip: "new note (Ctrl+N)"; onClicked: win.newNote() }
            IconButton { compact: true; icon: "folder-open"; tip: "open (Ctrl+O)"; onClicked: openDialog.open() }
            IconButton { compact: true; icon: "floppy-disk"; tip: "save as (Ctrl+Shift+S)"; visible: !dh.fileUrl.toString().length; onClicked: saveDialog.open() }
            Gap {}
            IconButton {
                id: styleBtn
                compact: true
                enabled: rail.fmt
                icon: dh.heading ? ["text-h-one", "text-h-two", "text-h-three", "text-h-three", "text-h-three", "text-h-three"][dh.heading - 1]
                      : dh.codeBlock ? "brackets-curly" : dh.quote ? "quotes" : dh.list.length ? "list-bullets" : "text-t"
                tip: "block style (/ on an empty line)"
                onClicked: {
                    const p = styleBtn.mapToItem(null, styleBtn.width + Theme.px(6), 0);
                    blocks.openAt(p.x, p.y);
                }
            }
            IconButton { compact: true; icon: "arrow-u-up-left"; tip: "undo (Ctrl+Z)"; enabled: rail.fmt && area.canUndo; onClicked: area.undo() }
            IconButton { compact: true; icon: "arrow-u-up-right"; tip: "redo (Ctrl+Shift+Z)"; enabled: rail.fmt && area.canRedo; onClicked: area.redo() }
            Gap {}
            IconButton { compact: true; enabled: rail.fmt; icon: "text-b"; checked: dh.bold; tip: "bold (Ctrl+B)"; onClicked: dh.toggleBold() }
            IconButton { compact: true; enabled: rail.fmt; icon: "text-italic"; checked: dh.italic; tip: "italic (Ctrl+I)"; onClicked: dh.toggleItalic() }
            IconButton { compact: true; enabled: rail.fmt; icon: "text-strikethrough"; checked: dh.strike; tip: "strikethrough (Ctrl+Shift+X)"; onClicked: dh.toggleStrike() }
            IconButton { compact: true; enabled: rail.fmt; icon: "code"; checked: dh.code; tip: "inline code (Ctrl+E)"; onClicked: dh.toggleCode() }
            IconButton { compact: true; enabled: rail.fmt; icon: "link"; checked: dh.link.length > 0; tip: "link (Ctrl+K)"; onClicked: linkBox.ask() }
            Gap {}
            IconButton { compact: true; enabled: rail.fmt; icon: "list-bullets"; checked: dh.list === "bullet"; tip: "bulleted list (- space)"; onClicked: dh.setList(dh.list === "bullet" ? "" : "bullet") }
            IconButton { compact: true; enabled: rail.fmt; icon: "list-numbers"; checked: dh.list === "number"; tip: "numbered list (1. space)"; onClicked: dh.setList(dh.list === "number" ? "" : "number") }
            IconButton { compact: true; enabled: rail.fmt; icon: "list-checks"; checked: dh.list === "task"; tip: "task list ([ ] space) · Ctrl+Enter ticks"; onClicked: dh.setList(dh.list === "task" ? "" : "task") }
            IconButton { compact: true; enabled: rail.fmt; icon: "quotes"; checked: dh.quote; tip: "quote (> space)"; onClicked: dh.toggleQuote() }
            IconButton { compact: true; enabled: rail.fmt; icon: "brackets-curly"; checked: dh.codeBlock; tip: "code block (``` Enter)"; onClicked: dh.toggleCodeBlock() }
            Gap {}
            IconButton { compact: true; enabled: rail.fmt; icon: "table"; tip: "table"; onClicked: dh.insertTable(3, 3) }
            IconButton { compact: true; enabled: rail.fmt; icon: "image"; tip: "image"; onClicked: imageDialog.open() }
            IconButton { compact: true; enabled: rail.fmt; icon: "minus"; tip: "divider"; onClicked: dh.insertRule() }
            Gap {}
            IconButton { compact: true; icon: "file-md"; checked: win.sourceMode; tip: "markdown source (Ctrl+Shift+M)"; onClicked: win.sourceMode ? win.leaveSource() : win.enterSource() }
            IconButton { compact: true; icon: "sidebar"; checked: outline.visible; enabled: outline.fits; tip: "outline"; onClicked: win.showOutline = !win.showOutline }
            IconButton { compact: true; icon: "arrows-out-simple"; tip: "focus: only the text (Ctrl+\\, Esc leaves)"; onClicked: win.focusMode = true }
        }
        Rectangle {
            id: railLine
            visible: rail.visible
            width: visible ? 1 : 0
            color: Theme.divider
            anchors.left: rail.right
            anchors.leftMargin: visible ? Theme.s3 : 0
            anchors.top: parent.top
            anchors.bottom: parent.bottom
        }

        // ── the document
        Flickable {
            id: flick
            visible: !win.sourceMode
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: railLine.right
            anchors.right: outline.visible ? outlineLine.left : parent.right
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: flick }

            C.TextArea.flickable: C.TextArea {
                id: area
                C.ContextMenu.menu: null      // no right-click menu
                readonly property real column: Math.min(Theme.px(780), flick.width - Theme.px(64))
                leftPadding: (flick.width - column) / 2
                rightPadding: leftPadding
                topPadding: Theme.px(34)
                bottomPadding: 0
                textFormat: TextEdit.RichText
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                persistentSelection: true
                // the Decorator colours every run of text itself, so this reaches only what Qt draws
                // on its own: list bullets, numbers, task boxes (and the cursor), in the wallpaper's accent
                color: Theme.primary
                onWidthChanged: refit.restart()
                Timer { id: refit; interval: 80; onTriggered: dh.fitImages() }

                // ── a table under the pointer or the cursor gets + buttons: a row below, a column right
                property rect tbl
                property int tblPos: -1          // a position inside the table shown
                function findTable() {
                    const slack = Theme.controlSm + Theme.s2;
                    const rectAt = (pos) => {
                        if (pos < 0) return null;
                        const r = dh.tableRect(pos);
                        return r.width > 0 ? Qt.rect(r.x + leftPadding, r.y + topPadding, r.width, r.height) : null;
                    };
                    if (tableHover.hovered && !win.sourceMode) {
                        const p = tableHover.point.position;
                        const near = (r) => r && p.x >= r.x && p.x <= r.x + r.width + slack && p.y >= r.y && p.y <= r.y + r.height + slack;
                        let pos = positionAt(p.x, p.y), r = rectAt(pos);
                        if (!near(r)) { pos = tblPos; r = rectAt(pos); }    // on its way to a + button
                        if (near(r)) { tblPos = pos; tbl = r; return; }
                    }
                    const r = dh.inTable ? rectAt(cursorPosition) : null;
                    tblPos = r ? cursorPosition : -1;
                    tbl = r || Qt.rect(0, 0, 0, 0);
                }
                HoverHandler { id: tableHover; onPointChanged: area.findTable(); onHoveredChanged: area.findTable() }
                onCursorPositionChanged: Qt.callLater(findTable)
                onContentHeightChanged: Qt.callLater(findTable)
                IconButton {
                    visible: area.tbl.width > 0
                    compact: true
                    icon: "plus"
                    tip: "add a column"
                    x: area.tbl.x + area.tbl.width + Theme.px(4)
                    y: area.tbl.y + (area.tbl.height - height) / 2
                    onClicked: { const p = dh.addTableColumn(area.tblPos); if (p >= 0) area.cursorPosition = p; area.forceActiveFocus() }
                }
                IconButton {
                    visible: area.tbl.width > 0
                    compact: true
                    icon: "plus"
                    tip: "add a row"
                    x: area.tbl.x + (area.tbl.width - width) / 2
                    y: area.tbl.y + area.tbl.height + Theme.px(4)
                    onClicked: { const p = dh.addTableRow(area.tblPos); if (p >= 0) area.cursorPosition = p; area.forceActiveFocus() }
                }
                selectionColor: Theme.soft(Theme.primary, 0.35)
                selectedTextColor: Theme.textPrimary
                font.family: Theme.font
                font.styleName: ""      // a Control takes the platform font: drop qt6ct's "Regular"
                font.weight: Theme.wBody
                font.pixelSize: Theme.fs(14)
                placeholderText: "start writing… type / for blocks, # for a heading, - for a list"
                placeholderTextColor: Theme.textFaint
                background: null
                property bool held: false
                onReleased: held = false
                onTextChanged: { if (dh.modified) autosave.restart(); restat.restart() }

                Keys.onPressed: (e) => {
                    const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
                    if (e.key === Qt.Key_Space && plain && !(e.modifiers & Qt.ShiftModifier)) {
                        if (dh.space()) e.accepted = true;
                    } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        if (e.modifiers & Qt.ControlModifier) { dh.toggleTask(area.cursorPosition); e.accepted = true; }
                        else if (plain && !(e.modifiers & Qt.ShiftModifier) && dh.enter()) e.accepted = true;
                    } else if (e.key === Qt.Key_Backspace && plain) {
                        if (dh.backspace()) e.accepted = true;
                    } else if (e.text === "/" && plain && dh.blockIsEmpty(area.cursorPosition)) {
                        const r = area.positionToRectangle(area.cursorPosition);
                        const p = area.mapToItem(null, r.x, r.y + r.height + Theme.px(6));
                        blocks.openAt(p.x, p.y);
                        e.accepted = true;
                    }
                }
                onPressed: (e) => {
                    held = true;
                    const pos = area.positionAt(e.x, e.y);
                    // a click on a task's box is Qt's own (it toggles the marker); Ctrl+click opens links
                    if (e.modifiers & Qt.ControlModifier) win.openLink(dh.linkAt(pos));
                }

                // floating format bar over a selection
                Rectangle {
                    id: bubble
                    readonly property rect sel: area.positionToRectangle(area.selectionStart)
                    visible: area.selectedText.length > 0 && area.activeFocus && !area.held && !win.sourceMode
                    x: Math.max(area.leftPadding, Math.min(sel.x - Theme.px(20), area.width - width - area.rightPadding))
                    y: sel.y - height - Theme.s2
                    width: bubbleRow.implicitWidth + Theme.s2
                    height: Theme.controlSm + Theme.s2
                    radius: Theme.rounding
                    color: Theme.panelSolid
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    Row {
                        id: bubbleRow
                        anchors.centerIn: parent
                        spacing: Theme.px(2)
                        IconButton { compact: true; icon: "text-b"; checked: dh.bold; onClicked: dh.toggleBold() }
                        IconButton { compact: true; icon: "text-italic"; checked: dh.italic; onClicked: dh.toggleItalic() }
                        IconButton { compact: true; icon: "text-strikethrough"; checked: dh.strike; onClicked: dh.toggleStrike() }
                        IconButton { compact: true; icon: "code"; checked: dh.code; onClicked: dh.toggleCode() }
                        IconButton { compact: true; icon: "link"; checked: dh.link.length > 0; onClicked: linkBox.ask() }
                    }
                }
            }
        }

        // markdown source view
        Flickable {
            id: srcFlick
            visible: win.sourceMode
            anchors.fill: flick
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: srcFlick }
            C.TextArea.flickable: C.TextArea {
                id: src
                C.ContextMenu.menu: null      // no right-click menu
                readonly property real column: Math.min(Theme.px(780), srcFlick.width - Theme.px(64))
                leftPadding: (srcFlick.width - column) / 2
                rightPadding: leftPadding
                topPadding: Theme.px(34)
                bottomPadding: 0
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                color: Theme.textBody
                selectionColor: Theme.soft(Theme.primary, 0.35)
                selectedTextColor: Theme.textPrimary
                font.family: Theme.font
                font.styleName: ""
                font.weight: Theme.wBody
                font.pixelSize: Theme.fs(13)
                background: null
            }
        }

        // ── outline: only when the text keeps a comfortable column beside it
        Rectangle {
            id: outlineLine
            visible: outline.visible
            width: 1
            color: Theme.divider
            anchors.right: outline.left
            anchors.rightMargin: Theme.padX
            anchors.top: parent.top
            anchors.bottom: parent.bottom
        }
        Item {
            id: outline
            readonly property bool fits: root.width - rail.width - width > Theme.px(620)
            visible: win.showOutline && !win.focusMode && fits
            width: Theme.px(240)
            anchors.top: parent.top
            anchors.topMargin: Theme.padY
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s3
            anchors.right: parent.right
            anchors.rightMargin: Theme.padX
            Section { id: oh; width: parent.width; icon: "list-dashes"; text: "outline"; context: dh.outline.length ? dh.outline.length + " headings" : "" }
            ListView {
                id: outlineList
                anchors.top: oh.bottom
                anchors.topMargin: Theme.s2
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                clip: true
                spacing: Theme.px(2)
                model: dh.outline
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                SmoothScroll { flickable: outlineList }
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool here: {
                        const next = dh.outline[index + 1];
                        return area.cursorPosition >= modelData.position && (!next || area.cursorPosition < next.position);
                    }
                    width: ListView.view.width
                    height: Theme.controlSm
                    radius: Theme.rControl
                    color: here ? Theme.selBg : oHov.containsMouse ? Theme.inner : "transparent"
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.s2 + (modelData.level - 1) * Theme.px(14)
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s2
                        Icon {
                            name: ["text-h-one", "text-h-two", "text-h-three", "text-h-three", "text-h-three", "text-h-three"][modelData.level - 1]
                            size: Theme.px(13)
                            color: Theme.textFaint
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Txt {
                            width: parent.width - Theme.px(30)
                            text: modelData.text
                            elide: Text.ElideRight
                            color: here || modelData.level === 1 ? Theme.textPrimary : Theme.textBody
                            font.pixelSize: Theme.fsBody
                            font.weight: modelData.level === 1 ? Theme.wStrong : Theme.wBody
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea { id: oHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.jumpTo(modelData.position) }
                }
            }
        }

        // errors (a failed save, an unreadable file) show for a moment at the bottom
        Rectangle {
            visible: win.notice.length > 0
            anchors.horizontalCenter: flick.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s4
            width: Math.min(noticeText.implicitWidth + Theme.s4 * 2, flick.width - Theme.s4 * 2)
            height: Theme.control
            radius: Theme.rounding
            color: Theme.panelSolid
            border.width: 1
            border.color: Theme.red
            Txt {
                id: noticeText
                anchors.fill: parent
                anchors.leftMargin: Theme.s4
                anchors.rightMargin: Theme.s4
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: win.notice
                color: Theme.red
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsCaption
            }
        }
    }

    BlockMenu {
        id: blocks
        handler: dh
        onPicked: (kind) => win.block(kind)
        onClosed: if (!win.sourceMode) area.forceActiveFocus()
    }

    // ── link popup
    Popup {
        id: linkBox
        width: Theme.px(380)
        function ask() {
            const r = area.positionToRectangle(area.selectionStart);
            const p = area.mapToItem(null, r.x, r.y + r.height + Theme.s2);
            linkBox.x = p.x;
            linkBox.y = p.y;
            url.text = dh.link;
            open();
            url.input.forceActiveFocus();
            url.input.selectAll();
        }
        contentItem: Column {
            spacing: Theme.s2
            Section { width: parent.width; icon: "link"; text: "link"; context: "a URL or a note: other-note.md" }
            Field {
                id: url
                width: parent.width
                icon: "link"
                placeholder: "https://… or notes/file.md"
                onAccepted: { dh.setLink(text.trim()); linkBox.close() }
                onEscaped: linkBox.close()
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; kind: "danger"; icon: "trash"; text: "remove"; visible: dh.link.length > 0; onClicked: { dh.setLink(""); linkBox.close() } }
                Button { compact: true; kind: "primary"; icon: "check"; text: "apply"; onClicked: { dh.setLink(url.text.trim()); linkBox.close() } }
            }
        }
        onClosed: area.forceActiveFocus()
    }

    // ── unsaved untitled note on close
    Popup {
        id: confirm
        anchors.centerIn: parent
        width: Theme.px(400)
        modal: true
        contentItem: Column {
            spacing: Theme.s3
            Section { width: parent.width; icon: "warning-circle"; text: "unsaved note" }
            Txt {
                width: parent.width
                wrapMode: Text.Wrap
                text: "This note has no file yet. Save it before closing?"
                color: Theme.textBody
                font.weight: Theme.wBody
                font.pixelSize: Theme.fsBody
            }
            Row {
                anchors.right: parent.right
                spacing: Theme.px(6)
                Button { compact: true; text: "cancel"; onClicked: confirm.close() }
                Button { compact: true; kind: "danger"; icon: "trash"; text: "discard"; onClicked: { win.closing = true; win.close() } }
                Button { compact: true; kind: "primary"; icon: "floppy-disk"; text: "save as…"; onClicked: { confirm.close(); win.closing = true; saveDialog.open() } }
            }
        }
    }
}
