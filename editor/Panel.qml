import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Everything about the file but its text, down the left side: its name and what is done with it, finding,
// where the cursor is, how the text looks, what the file is made of, and the files before it.
Item {
    id: p
    required property var win              // Main
    required property var doc              // TextFile
    required property var area             // the TextArea
    required property var assist
    required property var live             // Live
    readonly property real cell: (col.width - Theme.px(6)) / 2
    readonly property int at: doc.matchCount > 0 ? doc.matchAt(area.selectionStart) : -1

    // read when the panel shows and when a file is opened or saved
    property var recent: []
    property var kept: []
    function look() {
        recent = doc.existing(Store.list("edit/recent")).slice(0, 6);
        kept = doc.drafts().slice(0, 4);
    }
    onVisibleChanged: if (visible) look()
    Component.onCompleted: look()

    // ── find
    function find(replace) {
        const sel = area.selectedText;
        if (sel.length && sel.length < 200 && !/[\n\u2029]/.test(sel)) what.text = sel;
        bring(finds);
        const f = replace && what.text.length ? by : what;
        f.input.forceActiveFocus();
        f.input.selectAll();
    }
    function endFind() { what.text = "" }
    function go(backwards) { select(doc.nextMatch(backwards || at < 0 ? area.selectionStart : area.selectionEnd, backwards)) }
    function select(pos) {
        if (pos < 0) return;
        area.select(pos, pos + doc.query.length);
        win.reveal(pos);
    }
    function replaceOne() {
        if (at >= 0) {
            const s = area.selectionStart;
            area.remove(s, area.selectionEnd);
            area.insert(s, by.text);
            area.cursorPosition = s + by.text.length;
            doc.query = "";                 // the matches after it have moved: count again
            doc.query = what.text;
        }
        select(doc.nextMatch(area.cursorPosition, false));
    }
    function askLine() { bring(where); lineBox.open() }
    // scroll only as far as it takes to see it
    function bring(section) {
        const y = col.y + section.y;
        flick.contentY = Math.max(0, Math.min(y, Math.max(flick.contentY, y + section.height + Theme.s3 - flick.height)));
    }

    component Fact: Item {
        property string name
        property string value
        width: parent.width
        height: Theme.px(26)
        Txt { text: name; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Txt { visible: value.length > 0; text: value; font.weight: Theme.wStrong; anchors.right: parent.right; anchors.rightMargin: Theme.px(9); anchors.verticalCenter: parent.verticalCenter }
    }
    component FileRow: Rectangle {
        id: row
        property string name
        property string sub
        property string icon: "file-text"
        signal clicked()
        width: parent.width
        height: Theme.controlSm
        radius: Theme.rControl
        color: rowArea.containsMouse ? Theme.hoverBg : "transparent"
        activeFocusOnTab: true
        border.width: activeFocus ? 1 : 0
        border.color: Theme.primary
        Keys.onReturnPressed: clicked()
        Accessible.role: Accessible.Button
        Accessible.name: name
        Accessible.onPressAction: clicked()
        Icon { id: rowIcon; x: Theme.px(6); name: row.icon; size: Theme.px(14); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        Txt {
            id: rowName
            anchors.left: rowIcon.right; anchors.leftMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, row.width - x - Theme.px(8))
            text: row.name
            elide: Text.ElideMiddle
        }
        Txt {
            visible: width > Theme.px(34)
            anchors.left: rowName.right; anchors.leftMargin: Theme.s3
            anchors.right: parent.right; anchors.rightMargin: Theme.px(8)
            anchors.baseline: rowName.baseline
            horizontalAlignment: Text.AlignRight
            text: row.sub
            elide: Text.ElideLeft
            color: Theme.textMuted
            font.pixelSize: Theme.fsCaption
        }
        MouseArea { id: rowArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.clicked() }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.y + col.height + Theme.padY
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }

        Column {
            id: col
            x: Theme.s3
            y: Theme.s3
            width: flick.width - Theme.s3 * 2
            spacing: Theme.s3

            // ── the file
            Column {
                width: parent.width
                spacing: Theme.px(3)
                Item {
                    width: parent.width
                    height: Math.max(names.height, tools.height)
                    Row {
                        id: names
                        width: parent.width - tools.width - Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(7)
                        Rectangle { id: dot; visible: p.doc.modified; width: Theme.px(7); height: width; radius: width / 2; color: Theme.primary; y: (title.font.pixelSize * 1.3 - height) / 2 }
                        Txt {
                            id: title
                            width: parent.width - (dot.visible ? dot.width + parent.spacing : 0)
                            text: p.doc.fileName
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font.pixelSize: Theme.fsTitle
                            font.weight: Theme.wHeavy
                        }
                    }
                    Row {
                        id: tools
                        anchors.right: parent.right
                        spacing: Theme.px(4)
                        IconButton { compact: true; icon: "arrow-u-up-left"; tip: "Undo (Ctrl+Z)"; enabled: !p.win.reading && p.area.canUndo; onClicked: p.win.edit(() => p.area.undo()) }
                        IconButton { compact: true; icon: "arrow-u-up-right"; tip: "Redo (Ctrl+Shift+Z)"; enabled: !p.win.reading && p.area.canRedo; onClicked: p.win.edit(() => p.area.redo()) }
                        IconButton { compact: true; icon: "printer"; tip: "Print (Ctrl+P)"; enabled: p.area.length > 0; onClicked: p.win.printOut() }
                        IconButton { compact: true; icon: "sidebar"; tip: "Hide panel (F9)"; onClicked: p.win.togglePanel() }
                    }
                }
                Txt {
                    visible: !p.doc.untitled
                    width: parent.width
                    text: p.doc.folderName
                    elide: Text.ElideMiddle
                    color: Theme.textMuted
                    font.pixelSize: Theme.fsSmall
                }
            }
            Grid {
                columns: 2
                spacing: Theme.px(6)
                Button { width: p.cell; icon: "floppy-disk"; text: p.doc.modified || p.doc.untitled ? "Save" : "Saved"; kind: p.doc.modified ? "primary" : "plain"; enabled: p.doc.modified; tip: "Ctrl+S"; onClicked: p.win.save() }
                Button { width: p.cell; icon: "copy-simple"; text: "Save as"; tip: "Ctrl+Shift+S"; onClicked: p.win.saveAs() }
                Button { width: p.cell; icon: "folder-open"; text: "Open"; tip: "Ctrl+O"; onClicked: p.win.open() }
                Button { width: p.cell; icon: "file-plus"; text: "New"; tip: "Ctrl+N"; onClicked: p.doc.openWindow(["--new"]) }
            }
            Seg {
                visible: p.doc.markdown
                width: parent.width
                fill: true
                model: [{ text: "Text", icon: "text-t" }, { text: "Preview", icon: "book-open" }]
                Binding on currentIndex { value: p.win.reading ? 1 : 0 }
                onActivated: (i) => p.win.reading = i === 1
            }
            Divider { width: parent.width; color: Theme.line }

            // ── Markdown: the marks it is written with, put in and taken out
            Group {
                visible: p.doc.markdown && !p.win.reading
                width: parent.width
                icon: "text-b"
                text: "format"
                Seg {
                    width: parent.width
                    height: Theme.controlSm
                    fill: true
                    raw: true
                    model: [{ text: "Body" }, { text: "H1" }, { text: "H2" }, { text: "H3" }]
                    Binding on currentIndex { value: (p.live.at.heading || 0) > 3 ? -1 : p.live.at.heading || 0 }
                    onActivated: (i) => { if (i !== p.live.at.heading) p.win.heading(i || p.live.at.heading) }
                }
                Grid {
                    id: marksGrid
                    columns: 5
                    spacing: Theme.px(4)
                    readonly property real cell: (col.width - spacing * 4) / 5
                    readonly property var at: p.live.at
                    Repeater {
                        model: [["text-b", "bold", "Bold (Ctrl+B)"], ["text-italic", "italic", "Italic (Ctrl+I)"], ["text-strikethrough", "strike", "Strikethrough (Ctrl+Shift+X)"], ["code", "code", "Code (Ctrl+E)"]]
                        IconButton {
                            required property var modelData
                            compact: true; width: marksGrid.cell; icon: modelData[0]; tip: modelData[2]
                            enabled: !marksGrid.at.fence
                            checked: !!marksGrid.at[modelData[1]]
                            onClicked: p.win.mark(modelData[1])
                        }
                    }
                    IconButton { compact: true; width: marksGrid.cell; icon: "link"; tip: "Link (Ctrl+K)"; enabled: !marksGrid.at.fence; checked: !!marksGrid.at.link; onClicked: p.win.format(p.live.link) }
                    Repeater {
                        model: [["list-bullets", "bullet", "Bulleted list"], ["list-numbers", "number", "Numbered list"], ["list-checks", "task", "Checklist"]]
                        IconButton {
                            required property var modelData
                            compact: true; width: marksGrid.cell; icon: modelData[0]; tip: modelData[2]
                            enabled: !marksGrid.at.fence
                            checked: marksGrid.at.list === modelData[1]
                            onClicked: p.win.format((a, b) => p.live.list(modelData[1], a, b))
                        }
                    }
                    IconButton { compact: true; width: marksGrid.cell; icon: "quotes"; tip: "Quote"; enabled: !marksGrid.at.fence; checked: !!marksGrid.at.quote; onClicked: p.win.format(p.live.quote) }
                    IconButton { compact: true; width: marksGrid.cell; icon: "brackets-curly"; tip: "Code block"; checked: !!marksGrid.at.fence; onClicked: p.win.format(p.live.fence) }
                }
            }
            Divider { visible: p.doc.markdown && !p.win.reading; width: parent.width; color: Theme.line }

            // ── find and replace: every match is marked in the text, the current one is the selection
            Group {
                id: finds
                width: parent.width
                icon: "magnifying-glass"
                text: "find"
                context: !what.text.length ? "" : !p.doc.matchCount ? "No results" : p.at >= 0 ? (p.at + 1) + " of " + p.doc.matchCount : p.doc.matchCount + " found"
                Row {
                    width: parent.width
                    spacing: Theme.px(4)
                    Field {
                        id: what
                        width: parent.width - marks.width - parent.spacing
                        height: Theme.controlSm
                        placeholder: "Find"
                        onTextChanged: {
                            if (p.win.reading) p.win.reading = false;
                            p.doc.query = text;
                            p.select(text.length ? p.doc.nextMatch(p.area.selectionStart, false) : -1);
                        }
                        onAccepted: p.go(false)
                        input.Keys.onPressed: (e) => {
                            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) { p.go(true); e.accepted = true }
                        }
                        KeyNavigation.tab: by.visible ? by.input : p.area
                    }
                    Row {
                        id: marks
                        spacing: Theme.px(4)
                        IconButton { compact: true; icon: "text-aa"; checked: p.doc.matchCase; tip: "Match case"; onClicked: p.doc.matchCase = !p.doc.matchCase }
                        IconButton { compact: true; icon: "caret-up"; enabled: p.doc.matchCount > 0; tip: "Previous (Shift+F3)"; onClicked: p.go(true) }
                        IconButton { compact: true; icon: "caret-down"; enabled: p.doc.matchCount > 0; tip: "Next (F3)"; onClicked: p.go(false) }
                    }
                }
                Row {
                    visible: what.text.length > 0
                    width: parent.width
                    spacing: Theme.px(4)
                    Field {
                        id: by
                        width: parent.width - one.width - all.width - parent.spacing * 2
                        height: Theme.controlSm
                        placeholder: "Replace"
                        onAccepted: p.replaceOne()
                        KeyNavigation.tab: one
                        KeyNavigation.backtab: what.input
                    }
                    Button { id: one; compact: true; text: "One"; enabled: p.doc.matchCount > 0; tip: "Replace this one"; onClicked: p.replaceOne() }
                    Button { id: all; compact: true; text: "All"; enabled: p.doc.matchCount > 0; tip: "Replace every match"; onClicked: p.doc.replaceAll(by.text) }
                }
            }
            Divider { width: parent.width; color: Theme.line }

            // ── where the cursor is; a line typed goes there
            Column {
                id: where
                width: parent.width
                Section { width: parent.width; icon: "cursor-text"; text: p.win.reading ? "length" : p.area.selectedText.length ? "selection" : "position" }
                Item { width: 1; height: Theme.px(4) }
                Fact {
                    visible: !p.win.reading
                    name: "Line"
                    ValueBox {
                        id: lineBox
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        name: "line to go to"
                        text: p.doc.line + " / " + p.doc.lines
                        onTyped: (n) => { if (n.length) p.win.goToLine(Math.round(n[0])) }
                    }
                }
                Fact { visible: !p.win.reading; name: "Column"; value: p.doc.column }
                Fact {
                    readonly property string sel: p.win.reading ? "" : p.area.selectedText
                    name: "Words"
                    value: p.win.number(sel.length ? (sel.match(/\S+/g) || []).length : p.doc.words)
                }
                Fact { name: "Characters"; value: p.win.number(!p.win.reading && p.area.selectedText.length ? p.area.selectedText.length : p.doc.characters) }
            }
            Divider { width: parent.width; color: Theme.line }

            // ── how it looks here, and what is written to the file
            Group {
                width: parent.width
                icon: "text-aa"
                text: "text"
                Slide {
                    id: size
                    text: "Size"
                    from: 8; to: 40; step: 1
                    trackH: Theme.px(24)
                    resetTo: 14
                    wheel: false
                    format: (v) => Math.round(v) + " px"
                    onMoved: (v) => p.win.textSize = Math.round(v)
                    Binding on value { value: p.win.textSize; when: !size.pressed }
                }
                Item {
                    width: parent.width
                    height: Theme.px(28)
                    Txt { text: "Word wrap"; anchors.verticalCenter: parent.verticalCenter }
                    Toggle {
                        anchors.right: parent.right
                        tip: "Alt+Z"
                        Binding on on { value: p.win.wrap }
                        onToggled: (on) => p.win.wrap = on
                    }
                }
                Item {
                    width: parent.width
                    height: Theme.controlSm
                    Txt { text: "Markdown"; anchors.verticalCenter: parent.verticalCenter }
                    Toggle {
                        anchors.right: parent.right
                        tip: "Show formatting as you type"
                        Binding on on { value: p.doc.markdown }
                        onToggled: (on) => p.doc.markdown = on
                    }
                }
                Item {
                    width: parent.width
                    height: Theme.controlSm
                    Txt { text: "Line endings"; anchors.verticalCenter: parent.verticalCenter }
                    Seg {
                        readonly property var kinds: p.doc.lineEnd === "CR" ? ["LF", "CRLF", "CR"] : ["LF", "CRLF"]
                        anchors.right: parent.right
                        height: parent.height
                        raw: true
                        model: kinds.map(k => ({ text: k }))
                        Binding on currentIndex { value: Math.max(0, ["LF", "CRLF", "CR"].indexOf(p.doc.lineEnd)) }
                        onActivated: (i) => p.doc.lineEnd = kinds[i]
                    }
                }
                Item {
                    width: parent.width
                    height: Theme.controlSm
                    Txt { text: "Encoding"; anchors.verticalCenter: parent.verticalCenter }
                    Drop {
                        anchors.right: parent.right
                        width: Theme.px(124)
                        height: parent.height
                        options: ["UTF-8", "UTF-8 BOM", "UTF-16 LE", "UTF-16 BE", "Latin-1"]
                        current: p.doc.encoding
                        onPicked: (i, v) => p.doc.encoding = v
                    }
                }
            }

            // ── local AI, on what is selected
            Divider { visible: ai.visible; width: parent.width; color: Theme.line }
            Group {
                id: ai
                visible: p.assist.rewriteOn && !p.win.reading
                width: parent.width
                icon: "sparkle"
                text: "rewrite"
                context: p.area.selectedText.length ? "" : "Select text first"
                Row {
                    spacing: Theme.px(6)
                    enabled: p.area.selectedText.length > 0
                    opacity: enabled ? 1 : 0.45
                    AiChip { compact: true; icon: "arrows-in-line-vertical"; text: "shorter"; onAccepted: p.assist.rewrite("shorter") }
                    AiChip { compact: true; icon: "magic-wand"; text: "clearer"; onAccepted: p.assist.rewrite("clearer") }
                    AiChip { compact: true; icon: "lightbulb"; text: "explain"; onAccepted: p.assist.rewrite("explain") }
                }
            }

            // ── the files before it
            Divider { visible: p.kept.length > 0; width: parent.width; color: Theme.line }
            Column {
                visible: p.kept.length > 0
                width: parent.width
                Section { width: parent.width; icon: "clock-counter-clockwise"; text: "unsaved" }
                Item { width: 1; height: Theme.px(4) }
                Repeater {
                    model: p.kept
                    FileRow { required property var modelData; name: modelData.title; icon: "note-pencil"; onClicked: p.win.openDraft(modelData.id) }
                }
            }
            Divider { visible: p.recent.length > 0; width: parent.width; color: Theme.line }
            Column {
                visible: p.recent.length > 0
                width: parent.width
                Section { width: parent.width; icon: "clock"; text: "recent" }
                Item { width: 1; height: Theme.px(4) }
                Repeater {
                    model: p.recent
                    FileRow {
                        required property string modelData
                        name: modelData.replace(/^.*\//, "")
                        sub: modelData.replace(/\/[^/]*$/, "").replace(/^\/home\/[^/]+/, "~").replace(/^.*\/(?=[^/]+$)/, "")
                        onClicked: p.win.openPath(modelData)
                    }
                }
            }
        }
    }
}
