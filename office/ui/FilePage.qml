import QtQuick
import Shade

// The files' panel, the same in every office app.
PanelPage {
    id: page
    required property var app
    Part {
        icon: "folder"
        text: page.app.noun
        context: page.app.doc.dirty ? "not saved" : page.app.path.length ? "saved" : "new"
        Txt { width: parent.width; leftPadding: Theme.px(2); text: page.app.path.length ? page.app.fileName(page.app.path) : page.app.doc.title || "Untitled"; textFormat: Text.PlainText; elide: Text.ElideMiddle; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
        Txt { visible: page.app.path.length > 0; width: parent.width; leftPadding: Theme.px(2); text: page.app.short(page.app.folderOf(page.app.path)); textFormat: Text.PlainText; elide: Text.ElideMiddle; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Choices {
            list: true
            columns: 1
            model: [
                { text: "save", icon: "floppy-disk", tip: "Ctrl+S", run: () => page.app.save() },
                { text: "save as…", icon: "copy-simple", tip: "Ctrl+Shift+S", run: () => page.app.saveCopy() },
                ...page.app.exports.map((x, i) => ({ text: "export as " + x.text + "…", icon: x.icon || "export", tip: i ? "" : "Ctrl+E", run: () => page.app.exportTo(x) })),
                { text: "print…", icon: "printer", tip: "opens in the PDF viewer (Ctrl+P)", run: () => page.app.printOut() }
            ]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        visible: page.app.lost.length > 0
        icon: "clock-counter-clockwise"
        text: "unsaved files"
        context: "from last session"
        Repeater {
            model: page.app.lost
            delegate: ListRow {
                required property var modelData
                icon: "file-text"
                text: modelData.title || "Untitled"
                note: Qt.formatDateTime(new Date(modelData.time * 1000), "d MMM, HH:mm") + (modelData.path ? " · " + page.app.fileName(modelData.path) : "")
                onClicked: page.app.recover(modelData)
                tools: SmallButton { icon: "trash"; tip: "delete this copy"; onClicked: office.ask("forget", { id: modelData.id }, () => page.app.lookForLost()) }
            }
        }
    }
    Part {
        id: about
        fold: true
        icon: "tag"
        text: "properties"
        property var v: ({})
        function load() { if (open) office.run("file.properties", {}, (r) => { if (r) v = r }) }
        onOpenChanged: load()
        Component.onCompleted: load()
        // (what the engines call it, and what it is)
        Repeater {
            model: [["title", "title", ["title"]], ["author", "author", ["creator", "author"]], ["subject", "subject", ["subject"]], ["keywords", "keywords", ["keywords"]], ["comments", page.app.notesKey, ["description", "comments"]]]
            delegate: Field {
                id: line
                required property var modelData
                readonly property string kept: { for (const k of modelData[2]) if (about.v[k]) return String(about.v[k]); return "" }
                width: parent.width
                implicitHeight: Theme.px(28)
                placeholder: Theme.cap(modelData[0])
                Accessible.name: Theme.cap(modelData[0])
                Binding { target: line; property: "text"; value: line.kept; when: !line.input.activeFocus }
                onAccepted: { page.app.run("file.properties", { [modelData[1]]: text.trim() }, () => about.load()); page.app.back() }
                onEscaped: page.app.back()
            }
        }
    }
    Part {
        id: key
        visible: page.app.canLock
        fold: true
        icon: "lock-simple"
        text: "password"
        Field { id: pw; width: parent.width; implicitHeight: Theme.px(28); input.echoMode: TextInput.Password; placeholder: "New password"; onAccepted: key.set(text); onEscaped: page.app.back() }
        function set(t) { page.app.run("file.encrypt", { password: t.length ? t : null }, () => { pw.text = ""; page.app.say(t.length ? "Password is set the next time you save" : "Password is removed the next time you save", "done"); page.app.back() }) }
        Choices { columns: 2; model: [{ text: "set", enabled: pw.text.length > 0 }, { text: "remove" }]; onPicked: (i) => key.set(i ? "" : pw.text) }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "If you forget the password, the file cannot be opened."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
    }
    Part {
        icon: "file-plus"
        text: "new"
        Choices {
            list: true
            columns: 1
            model: page.app.starts
            onPicked: (i, m) => page.app.start(m.arg)
        }
    }
    Part {
        icon: "folder-open"
        text: "open"
        Choices { list: true; columns: 1; model: [{ text: "open…", icon: "folder-open", tip: "Ctrl+O" }]; onPicked: page.app.chooseOpen() }
        Label { visible: page.app.recent.length > 0; name: "recent" }
        Repeater {
            model: page.app.recent
            delegate: ListRow {
                required property var modelData
                visible: Os.exists(modelData)
                height: visible ? Theme.px(38) : 0
                on: modelData === page.app.path
                text: page.app.fileName(modelData)
                note: page.app.short(page.app.folderOf(modelData))
                onClicked: if (!on) page.app.openPath(modelData)
            }
        }
    }
}
