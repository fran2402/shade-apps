import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade

// Space: the selected file over the whole window: a picture, every page of a document, a text file,
// an archive's contents. ← → go through the folder, F11 fills the screen, Space or Esc closes it.
Popup {
    id: look
    property var folder
    property int row: -1
    property var item: ({})
    property int pages: 0
    property string text
    property bool rich: false
    property bool full: false
    signal moved(int row)
    signal opened_(string path)
    readonly property string kind: !item.path ? "" : item.isDir ? "folder" : Fmt.isPage(item.name) && pages > 0 ? "pages"
                                 : Fmt.hasPicture(item) ? "picture" : text.length ? "text" : "file"
    parent: C.Overlay.overlay
    x: 0; y: 0
    margins: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    padding: 0
    modal: true
    function begin(r) { show(r); open(); stage.forceActiveFocus() }
    function show(r) {
        if (r < 0 || r >= folder.count) return;
        row = r;
        item = folder.get(r);
        pages = Fmt.isPage(item.name) ? Ops.pages(item.path) : 0;
        rich = false;
        text = "";
        list.contentY = 0; textFlick.contentY = 0;
        if (item.isDir || Fmt.hasPicture(item)) return;
        if (Ops.isArchive(item.path)) { Ops.peekArchive(item.path); return; }
        text = Ops.readHead(item.path, 262144);
        if (text.length) Ops.highlight(item.path);
    }
    function step(d) {
        const r = Math.max(0, Math.min(folder.count - 1, row + d));
        if (r === row) return;
        show(r);
        moved(r);
    }
    function setFull(on) { full = on; const w = stage.Window.window; if (on) w.showFullScreen(); else w.showNormal() }
    onClosed: if (full) setFull(false)
    Connections {
        target: Ops
        enabled: look.visible
        function onHighlighted(path, html) { if (html.length && path === look.item.path) { look.rich = true; look.text = html } }
        function onArchivePeeked(path, tree) { if (path === look.item.path) { look.rich = false; look.text = tree } }
    }
    background: Rectangle { color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, 0.94) }
    contentItem: FocusScope {
        id: stage
        focus: true
        Keys.onPressed: (e) => {
            const flick = look.kind === "pages" ? list : textFlick, page = flick.height * 0.9;
            const by = (d) => flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + d));
            switch (e.key) {
            case Qt.Key_Space: look.close(); break;
            case Qt.Key_Left: look.step(-1); break;
            case Qt.Key_Right: look.step(1); break;
            case Qt.Key_Up: look.kind === "pages" || look.kind === "text" ? by(-Theme.px(90)) : look.step(-1); break;
            case Qt.Key_Down: look.kind === "pages" || look.kind === "text" ? by(Theme.px(90)) : look.step(1); break;
            case Qt.Key_PageDown: by(page); break;
            case Qt.Key_PageUp: by(-page); break;
            case Qt.Key_F11: look.setFull(!look.full); break;
            case Qt.Key_Return: case Qt.Key_Enter: look.close(); look.opened_(look.item.path); break;
            default: return;
            }
            e.accepted = true;
        }
        Item {
            id: bar
            width: parent.width
            height: Theme.px(52)
            Column {
                anchors.left: parent.left
                anchors.leftMargin: Theme.padX
                anchors.right: tools.left
                anchors.rightMargin: Theme.s4
                anchors.verticalCenter: parent.verticalCenter
                Txt { width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: look.item.name || ""; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
                Txt {
                    width: parent.width; elide: Text.ElideRight; color: Theme.textFaint; font.pixelSize: Theme.fsCaption
                    text: !look.item.path ? "" : Theme.cap(look.item.kind) + (look.item.isDir ? "" : " · " + Fmt.size(look.item.size)) + (look.pages ? " · " + look.pages + (look.pages === 1 ? " page" : " pages") : "")
                        + " · " + (look.row + 1) + " of " + (look.folder ? look.folder.count : 0)
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.rightMargin: Theme.padX
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                IconButton { compact: true; icon: "caret-left"; enabled: look.row > 0; tip: "Previous"; onClicked: look.step(-1) }
                IconButton { compact: true; icon: "caret-right"; enabled: look.folder && look.row < look.folder.count - 1; tip: "Next"; onClicked: look.step(1) }
                IconButton { compact: true; icon: "arrow-square-out"; tip: "Open"; onClicked: { look.close(); look.opened_(look.item.path) } }
                IconButton { compact: true; icon: look.full ? "corners-in" : "corners-out"; checked: look.full; tip: "Full screen"; onClicked: look.setFull(!look.full) }
                IconButton { compact: true; icon: "x"; tip: "Close (Space)"; onClicked: look.close() }
            }
        }
        Item {
            anchors.fill: parent
            anchors.topMargin: bar.height
            anchors.margins: Theme.padX
            Image {
                id: pic
                anchors.fill: parent
                visible: look.kind === "picture"
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                // the width it is asked for in: that of the stage, so a small picture isn't blown up
                source: look.visible && look.kind === "picture" ? Fmt.thumb(look.item, Math.min(2400, Math.round(width * Screen.devicePixelRatio / 200) * 200)) : ""
            }
            ListView {
                id: list
                anchors.fill: parent
                visible: look.kind === "pages"
                model: visible ? look.pages : 0
                spacing: Theme.s4
                clip: true
                cacheBuffer: Math.max(0, height)
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                SmoothScroll { flickable: list }
                readonly property real pageW: Math.min(width - Theme.s5, Theme.px(860))
                delegate: Item {
                    required property int index
                    width: list.width
                    height: sheet.height
                    Rectangle {
                        id: sheet
                        color: "#ffffff"
                        width: list.pageW
                        height: im.implicitWidth > 0 ? width * im.implicitHeight / im.implicitWidth : width * 1.414
                        anchors.horizontalCenter: parent.horizontalCenter
                        Image { id: im; anchors.fill: parent; asynchronous: true; source: Fmt.page(look.item, Math.round(list.pageW * Screen.devicePixelRatio), index) }
                    }
                }
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: look.kind === "text"
                width: Math.min(parent.width, Theme.px(980))
                height: parent.height
                radius: Theme.rounding
                color: Theme.inner
                Flickable {
                    id: textFlick
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    contentHeight: words.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: Scroll {}
                    SmoothScroll { flickable: textFlick }
                    Txt { id: words; width: textFlick.width - Theme.s3; text: look.text; textFormat: look.rich ? Text.RichText : Text.PlainText; wrapMode: Text.WrapAtWordBoundaryOrAnywhere; color: Theme.textBody }
                }
            }
            Icon {
                visible: look.kind === "folder" || look.kind === "file" || (look.kind === "picture" && pic.status === Image.Error)
                anchors.centerIn: parent
                name: look.item.icon || "file"
                weight: "duotone"
                size: Theme.px(140)
                color: Fmt.iconColor(look.item.icon, !!look.item.isDir)
            }
        }
    }
}
