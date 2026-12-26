import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Right column: outline, annotations, bookmarks, search results, and the document itself (its
// properties and what can be done with the whole of it), switched by a segmented control.
Item {
    id: side
    property var doc
    property int currentPage: 0
    property int mode: 0                  // 0 outline · 1 annotations · 2 bookmarks · 3 search · 4 document
    property int hit: -1
    property var bookmarks: []            // [{ page, name }]
    property var languages: []            // text recognition
    signal jump(int page, real y)
    signal hitPicked(int index)
    signal bookmarkToggled(int page)
    signal bookmarkNamed(int page, string name)
    signal openNote(var note)
    // saveAs exportNotes organize recognize present turnLeft turnRight
    signal act(string what, string detail)

    readonly property alias names: notes.names
    readonly property var titles: ["outline", "annotations", "bookmarks", "search results", "document"]

    component Empty: Txt {
        width: parent ? parent.width : 0
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.textFaint
        font.pixelSize: Theme.fsCaption
        y: Theme.px(20)
    }
    component List: ListView {
        id: lv
        anchors.top: head.bottom
        anchors.topMargin: Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true
        spacing: Theme.px(2)
        acceptedButtons: Qt.NoButton
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: lv }
    }

    Column {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Theme.s3
        Seg {
            width: parent.width
            fill: true
            iconsOnly: true
            model: [{ text: "Outline", icon: "list-dashes" }, { text: "Annotations", icon: "highlighter" }, { text: "Bookmarks", icon: "bookmark-simple" },
                    { text: "Search results", icon: "list-magnifying-glass" }, { text: "Document", icon: "info" }]
            currentIndex: side.mode
            onActivated: (i) => side.mode = i
        }
        Section {
            width: parent.width
            text: side.titles[side.mode]
            context: !side.doc ? "" : side.mode === 0 ? side.doc.pageCount + (side.doc.pageCount === 1 ? " page" : " pages")
                   : side.mode === 1 ? String(side.doc.annotations.length) : side.mode === 2 ? String(side.bookmarks.length)
                   : side.mode === 3 ? (side.doc.searching ? "Searching…" : String(side.doc.hits.length)) : ""
        }
    }

    List {
        id: outline
        visible: side.mode === 0
        model: side.doc ? side.doc.outline : []
        delegate: Rectangle {
            required property var modelData
            readonly property bool here: {
                const next = outline.model[index + 1];
                return side.currentPage >= modelData.page && (!next || side.currentPage < next.page);
            }
            required property int index
            width: outline.width
            height: Theme.px(30)
            radius: Theme.rControl
            color: here ? Theme.selBg : hov.containsMouse ? Theme.inner : "transparent"
            Row {
                anchors.left: parent.left
                anchors.leftMargin: Theme.s2 + modelData.level * Theme.px(14)
                anchors.right: num.left
                anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Icon {
                    name: modelData.level === 0 ? "book-open" : "text-h-two"
                    size: Theme.px(12)
                    color: Theme.textFaint
                    anchors.verticalCenter: parent.verticalCenter
                }
                Txt {
                    width: parent.width - Theme.px(20)
                    text: modelData.title
                    elide: Text.ElideRight
                    color: here || modelData.level === 0 ? Theme.textPrimary : Theme.textBody
                    font.weight: modelData.level === 0 ? Theme.wStrong : Theme.wBody
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Txt {
                id: num
                text: modelData.page >= 0 ? side.doc.pageLabel(modelData.page) : ""
                color: Theme.textFaint
                font.pixelSize: Theme.fsCaption
                anchors.right: parent.right
                anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
            }
            MouseArea {
                id: hov
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (modelData.page >= 0) side.jump(modelData.page, 0)
            }
        }
        Empty { visible: outline.count === 0; text: "No outline" }
    }

    List {
        id: notes
        visible: side.mode === 1
        spacing: Theme.px(6)
        model: side.doc ? side.doc.annotations : []
        readonly property var icons: ({ note: "note-pencil", highlight: "highlighter", underline: "text-underline", strike: "text-strikethrough", text: "textbox", ink: "scribble-loop",
                                        rectangle: "rectangle", ellipse: "circle", line: "line-segment", stamp: "image" })
        readonly property var names: ({ note: "Note", highlight: "Highlight", underline: "Underline", strike: "Strikethrough", text: "Text box", ink: "Drawing",
                                        rectangle: "Rectangle", ellipse: "Ellipse", line: "Line", stamp: "Image" })
        header: Item {
            width: notes.width
            height: ex.visible ? ex.height + Theme.s2 : 0
            Button { id: ex; visible: notes.count > 0; width: parent.width; icon: "export"; text: "export annotations…"; tip: "Export annotations as text (Ctrl+E)"; onClicked: side.act("exportNotes", "") }
        }
        delegate: Rectangle {
            required property var modelData
            readonly property string name: notes.names[modelData.type] || "Annotation"
            width: notes.width
            height: body.implicitHeight + Theme.px(20)
            radius: Theme.rControl
            color: hovN.containsMouse ? Theme.hoverBg : Theme.inner
            Rectangle {
                width: Theme.px(3)
                radius: Theme.px(2)
                color: modelData.color
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(10)
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Theme.px(10)
            }
            Column {
                id: body
                anchors.left: parent.left
                anchors.leftMargin: Theme.px(24)
                anchors.right: del.left
                anchors.rightMargin: Theme.px(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Txt {
                    visible: text.length > 0
                    width: parent.width
                    text: modelData.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    lineHeight: 1.3
                }
                Row {
                    spacing: Theme.px(5)
                    Icon {
                        name: notes.icons[modelData.type] || "note-pencil"
                        size: Theme.px(11)
                        color: Theme.textFaint
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        text: name + " · Page " + side.doc.pageLabel(modelData.page)
                        color: Theme.textFaint
                        font.pixelSize: Theme.fsCaption
                    }
                }
            }
            MouseArea {
                id: hovN
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: side.jump(modelData.page, modelData.y)
                onDoubleClicked: side.openNote(modelData)
            }
            IconButton {
                id: del
                visible: hovN.containsMouse || hovered
                compact: true
                icon: "trash"
                kind: "danger"
                tip: "Delete annotation"
                anchors.right: parent.right
                anchors.rightMargin: Theme.px(6)
                anchors.verticalCenter: parent.verticalCenter
                onClicked: side.doc.removeAnnotation(modelData.page, modelData.index)
            }
        }
        Empty { visible: notes.count === 0; text: side.doc && side.doc.editable ? "No annotations" : "Annotations are available in PDF documents only" }
    }

    List {
        id: marks
        visible: side.mode === 2
        model: side.bookmarks
        header: Button {
            readonly property bool on: side.bookmarks.some(b => b.page === side.currentPage)
            width: marks.width
            icon: "bookmark-simple"
            text: on ? "remove bookmark" : "add bookmark"
            tip: (on ? "Remove bookmark" : "Add bookmark") + " (Ctrl+D)"
            onClicked: side.bookmarkToggled(side.currentPage)
        }
        delegate: Rectangle {
            id: mark
            required property var modelData
            property bool naming: false
            width: marks.width
            height: Theme.px(34)
            radius: Theme.rControl
            color: modelData.page === side.currentPage ? Theme.selBg : hovB.containsMouse ? Theme.inner : "transparent"
            Icon { id: bi; name: "bookmark-simple"; size: Theme.px(13); color: Theme.primary; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
            Txt {
                visible: !mark.naming
                anchors.left: bi.right; anchors.leftMargin: Theme.s2
                anchors.right: tools.left; anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: modelData.name
            }
            MouseArea { id: hovB; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: side.jump(modelData.page, 0) }
            Field {
                visible: mark.naming
                anchors.left: bi.right; anchors.leftMargin: Theme.s2
                anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.controlSm
                onVisibleChanged: if (visible) { text = modelData.name; input.forceActiveFocus(); input.selectAll() }
                onAccepted: { mark.naming = false; if (text.trim().length) side.bookmarkNamed(modelData.page, text.trim()) }
                onEscaped: mark.naming = false
            }
            Row {
                id: tools
                visible: !mark.naming
                anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
                anchors.verticalCenter: parent.verticalCenter
                Txt { visible: !hovB.containsMouse && !ren.hovered && !rem.hovered; text: side.doc ? side.doc.pageLabel(modelData.page) : ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
                IconButton { id: ren; visible: hovB.containsMouse || hovered || rem.hovered; compact: true; icon: "pencil-simple"; tip: "Rename bookmark"; onClicked: mark.naming = true }
                IconButton { id: rem; visible: hovB.containsMouse || hovered || ren.hovered; compact: true; icon: "x"; tip: "Remove bookmark"; onClicked: side.bookmarkToggled(modelData.page) }
            }
        }
        Empty { visible: marks.count === 0; y: Theme.px(56); text: "No bookmarks" }
    }

    List {
        id: found
        visible: side.mode === 3
        model: side.doc ? side.doc.hits : []
        currentIndex: side.hit
        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            required property var modelData
            required property int index
            width: found.width
            height: words.implicitHeight + Theme.px(28)
            radius: Theme.rControl
            color: index === side.hit ? Theme.selBg : hovF.containsMouse ? Theme.inner : "transparent"
            Txt { id: words; x: Theme.s2; y: Theme.px(6); width: parent.width - Theme.s2 * 2; textFormat: Text.PlainText; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: modelData.text; font.pixelSize: Theme.fsSmall }
            Txt { x: Theme.s2; anchors.top: words.bottom; anchors.topMargin: Theme.px(2); text: "Page " + side.doc.pageLabel(modelData.page); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            MouseArea { id: hovF; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: side.hitPicked(index) }
        }
        Empty { visible: found.count === 0; text: side.doc && side.doc.searching ? "Searching…" : "No results" }
    }

    Flickable {
        id: about
        visible: side.mode === 4
        anchors.top: head.bottom
        anchors.topMargin: Theme.s2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentHeight: facts.implicitHeight
        clip: true
        acceptedButtons: Qt.NoButton
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: about }
        readonly property var p: side.doc ? side.doc.properties : ({})
        readonly property bool editable: !!side.doc && side.doc.editable
        function size(b) { const u = ["B", "KB", "MB", "GB"]; let i = 0; while (b >= 1024 && i < 3) { b /= 1024; ++i } return (i && b < 10 ? b.toFixed(1) : Math.round(b)) + " " + u[i] }
        function date(d) { return d ? Qt.formatDateTime(d, "d MMM yyyy HH:mm") : "" }
        // the paper's name, or its size
        function paper() {
            if (!side.doc || !side.doc.pageCount) return "";
            const w = side.doc.pageWidth(side.currentPage) * 25.4 / 72, h = side.doc.pageHeight(side.currentPage) * 25.4 / 72, s = Math.min(w, h), l = Math.max(w, h);
            const known = [["A3", 297, 420], ["A4", 210, 297], ["A5", 148, 210], ["Letter", 215.9, 279.4], ["Legal", 215.9, 355.6]].find(k => Math.abs(k[1] - s) < 2 && Math.abs(k[2] - l) < 2);
            return (known ? known[0] + " · " : "") + Math.round(w) + " × " + Math.round(h) + " mm";
        }
        component Fact: Item {
            property string label
            property string value
            visible: value.length > 0
            width: facts.width
            height: Theme.px(24)
            Txt { text: parent.label; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Txt { anchors.right: parent.right; width: parent.width * 0.66; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: parent.value; anchors.verticalCenter: parent.verticalCenter }
        }
        component Meta: Column {
            property string label
            property string key
            readonly property alias text: mf.text
            readonly property bool changed: mf.text !== String(about.p[key] || "")
            width: facts.width
            spacing: Theme.px(3)
            Txt { text: parent.label; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
            Field { id: mf; width: parent.width; height: Theme.controlSm; text: about.p[parent.key] || ""; onAccepted: apply.clicked(); onEscaped: text = about.p[parent.key] || "" }
            function reset() { mf.text = about.p[key] || "" }
        }
        onPChanged: { for (const m of [mt, ma, ms, mk]) m.reset() }
        Column {
            id: facts
            width: about.width - Theme.s2
            spacing: Theme.px(4)
            Grid {
                id: acts
                width: parent.width
                columns: 2
                spacing: Theme.px(6)
                readonly property real cell: (width - spacing) / 2
                Button { width: acts.cell; icon: "floppy-disk"; text: "save as…"; tip: "Save as (Ctrl+Shift+S)"; onClicked: side.act("saveAs", "") }
                Button { width: acts.cell; icon: "squares-four"; text: "organize pages"; enabled: about.editable; onClicked: side.act("organize", "") }
                Button { width: acts.cell; icon: "printer"; text: "print…"; tip: "Print (Ctrl+P)"; onClicked: side.act("print", "") }
                Button { width: acts.cell; icon: "presentation"; text: "present"; tip: "Presentation (F5)"; onClicked: side.act("present", "") }
                Button { width: acts.cell; icon: "arrow-counter-clockwise"; text: "rotate left"; tip: "Rotate view left (Ctrl+[)"; onClicked: side.act("turnLeft", "") }
                Button { width: acts.cell; icon: "arrow-clockwise"; text: "rotate right"; tip: "Rotate view right (Ctrl+])"; onClicked: side.act("turnRight", "") }
            }
            Item { width: 1; height: Theme.s2 }
            Section { visible: about.editable; width: parent.width; text: "text recognition" }
            Row {
                visible: about.editable
                width: parent.width
                spacing: Theme.px(6)
                Drop {
                    id: lang
                    visible: side.languages.length > 1 && !side.doc.recognizing
                    width: Theme.px(110)
                    options: side.languages
                    current: "eng"
                    onPicked: (i, v) => current = v
                }
                Button {
                    width: parent.width - (lang.visible ? lang.width + parent.spacing : 0)
                    icon: side.doc && side.doc.recognizing ? "x" : "scan"
                    text: side.doc && side.doc.recognizing ? "cancel · " + Math.round(side.doc.recognized * 100) + " %" : "recognize text"
                    onClicked: side.doc.recognizing ? side.doc.cancelRecognition() : side.act("recognize", side.languages.length === 1 ? side.languages[0] : lang.current)
                }
            }
            Txt { visible: about.editable; width: parent.width; wrapMode: Text.Wrap; text: "Adds searchable text to scanned pages."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Item { width: 1; height: Theme.s2 }
            Section { width: parent.width; text: "properties" }
            Fact { label: "File"; value: side.doc ? side.doc.fileName : "" }
            Fact { label: "Size"; value: about.p.size ? about.size(about.p.size) : "" }
            Fact { label: "Pages"; value: side.doc ? String(side.doc.pageCount) : "" }
            Fact { label: "Page size"; value: about.paper() }
            Fact { label: "Format"; value: about.p.format || "" }
            Fact { label: "Encryption"; value: about.p.encryption || "" }
            Fact { label: "Created"; value: about.date(about.p.created) }
            Fact { label: "Modified"; value: about.date(about.p.modified) }
            Fact { label: "Application"; value: about.p.creator || "" }
            Fact { label: "Producer"; value: about.p.producer || "" }
            Item { width: 1; height: Theme.px(4) }
            Meta { id: mt; label: "Title"; key: "title"; enabled: about.editable }
            Meta { id: ma; label: "Author"; key: "author"; enabled: about.editable }
            Meta { id: ms; label: "Subject"; key: "subject"; enabled: about.editable }
            Meta { id: mk; label: "Keywords"; key: "keywords"; enabled: about.editable }
            Button {
                id: apply
                visible: about.editable
                enabled: mt.changed || ma.changed || ms.changed || mk.changed
                anchors.right: parent.right
                compact: true
                kind: "primary"
                text: "apply"
                onClicked: side.doc.setProperties({ title: mt.text, author: ma.text, subject: ms.text, keywords: mk.text })
            }
        }
    }
}
