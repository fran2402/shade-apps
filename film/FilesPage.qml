import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The files on this computer, to look through before they are brought in.
Item {
    id: p
    required property var app
    property var at: ({ dir: "", entries: [], canUp: false, canBack: false, favorite: false })
    property var roots: ({ favorites: [], localDrives: [], recent: [], home: "" })
    property var chosen: []
    property string words
    readonly property var shown: Array.from(at.entries).filter(e => !words.length || e.name.toLowerCase().indexOf(words.toLowerCase()) >= 0)
    function read(v) { at = v; chosen = []; Store.setValue("film/browse", v.dir) }
    function go(how) { app.run("mediaBrowser.navigate", how, () => app.look("mediaBrowser.list", {}, read)) }
    function bring(l) { app.run("mediaBrowser.import", { paths: l }, (v) => { app.say(l.length === 1 ? app.fileName(l[0]) + " imported" : l.length + " files imported", "done") }) }
    Component.onCompleted: {
        app.look("mediaBrowser.roots", {}, (v) => { if (!p || !p.go) return; roots = v; go({ path: Store.value("film/browse", app.here) }) });
    }
    function icon(e) { return e.isDir ? "folder-simple" : ({ video: "film-strip", audio: "waveform", image: "image", project: "film-slate", caption: "subtitles" })[e.kind] || "file" }
    function size(n) { return n > 1e9 ? (n / 1e9).toFixed(1) + " GB" : n > 1e6 ? Math.round(n / 1e6) + " MB" : Math.max(1, Math.round(n / 1e3)) + " kB" }
    Row {
        id: head
        x: Theme.px(2); width: parent.width - Theme.s2
        spacing: Theme.px(4)
        IconButton { compact: true; icon: "arrow-up"; enabled: p.at.canUp; tip: "parent folder"; onClicked: p.go({ up: true }) }
        Field { width: parent.width - 3 * Theme.controlSm - 3 * parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search this folder"; onTextChanged: p.words = text; onEscaped: { text = ""; p.app.back(true) } }
        IconButton {
            id: places
            compact: true; icon: "map-pin"; tip: "places"
            onClicked: p.app.menuAt(places, 0, height + Theme.px(4), [{ text: "Home", raw: true, icon: "house", run: () => p.go({ path: p.roots.home }) }]
                .concat(Array.from(p.roots.favorites).map(f => ({ text: p.app.fileName(f.path || f), raw: true, icon: "star", run: () => p.go({ path: f.path || f }) })))
                .concat([null]).concat(Array.from(p.roots.localDrives).map(d => ({ text: d.name, raw: true, icon: "hard-drive", run: () => p.go({ path: d.path }) }))))
        }
        IconButton { compact: true; icon: "star"; checked: p.at.favorite === true; tip: p.at.favorite ? "remove from favorites" : "add to favorites"; onClicked: p.app.run("mediaBrowser.favorite", { path: p.at.dir, remove: p.at.favorite === true }, () => { p.app.look("mediaBrowser.roots", {}, (v) => p.roots = v); p.app.look("mediaBrowser.list", {}, (v) => p.at = v) }) }
    }
    Txt { id: where; x: Theme.px(6); anchors.top: head.bottom; anchors.topMargin: Theme.s2; width: parent.width - Theme.s4; elide: Text.ElideLeft; text: p.app.short(p.at.dir); textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
    ListView {
        id: view
        anchors.top: where.bottom; anchors.topMargin: Theme.px(4)
        anchors.bottom: foot.visible ? foot.top : parent.bottom; anchors.bottomMargin: foot.visible ? Theme.px(6) : 0
        width: parent.width - Theme.s2
        clip: true
        model: p.shown.length
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: view }
        C.ScrollBar.vertical: Scroll {}
        delegate: Item {
            id: row
            required property int index
            readonly property var e: p.shown[index] || ({ name: "", path: "", isDir: true })
            readonly property bool on: p.chosen.indexOf(e.path) >= 0
            width: view.width; height: Theme.px(30)
            Accessible.role: Accessible.ListItem
            Accessible.name: e.name
            Rectangle { anchors.fill: parent; radius: Theme.rControl; color: row.on ? Theme.selBg : ma.containsMouse ? Theme.inner : "transparent" }
            Icon { id: ic; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: p.icon(row.e); size: Theme.px(14); color: row.on ? Theme.primary : Theme.textMuted }
            Txt { x: ic.x + ic.width + Theme.s2; width: sz.x - x - Theme.s2; elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter; text: row.e.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            Txt { id: sz; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: row.e.isDir ? "" : p.size(row.e.size || 0); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Carrier {
                id: ma
                app: p.app
                load: () => row.e.isDir ? null : ({ kind: "files", paths: row.on ? p.chosen : [row.e.path], name: row.on && p.chosen.length > 1 ? p.chosen.length + " files" : row.e.name, icon: p.icon(row.e) })
                onTapped: (m) => {
                    if (row.e.isDir) { p.go({ path: row.e.path }); return }
                    const add = m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier);
                    p.chosen = add ? (row.on ? p.chosen.filter(x => x !== row.e.path) : p.chosen.concat([row.e.path])) : [row.e.path];
                }
                onTwice: if (!row.e.isDir) p.app.run("mediaBrowser.openInSource", { path: row.e.path })
                onMenu: (x, y) => { if (!row.e.isDir) p.app.menuAt(row, x, y, [{ text: "open in source monitor", icon: "eye", run: () => p.app.run("mediaBrowser.openInSource", { path: row.e.path }) }, { text: "import", icon: "plus", run: () => p.bring(row.on ? p.chosen : [row.e.path]) }, { text: "import as image sequence", icon: "images", enabled: row.e.numbered === true, run: () => p.app.run("mediaBrowser.import", { paths: [row.e.path], imageSequence: true }) }, { text: "show in files", icon: "folder", run: () => Os.detach(["shade-files", row.e.path]) }]) }
            }
        }
    }
    Txt { visible: !p.shown.length && p.at.dir.length > 0; anchors.centerIn: view; text: p.words.length ? "No matching files" : "No media in this folder"; color: Theme.textMuted }
    Button { id: foot; visible: p.chosen.length > 0; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "plus"; text: p.chosen.length === 1 ? "import" : "import " + p.chosen.length; onClicked: p.bring(p.chosen) }
}
