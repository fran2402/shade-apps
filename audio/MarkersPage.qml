import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Points and ranges along the session, in order.
Item {
    id: page
    required property var app
    property string words
    readonly property var shown: Array.from(app.song.markers).filter(m => !words.length || m.name.toLowerCase().indexOf(words.toLowerCase()) >= 0)
    // the ranges between the markers, as clips of their own
    function splitAll() { const a = app, t = a.track; if (!t) return; const l = Array.from(a.song.markers).map(m => ({ id: "edit.separate", params: { at: m.start, tracks: [t.id] } })); a.ask("all", { list: l }) }
    Row {
        id: head
        x: Theme.s3; y: Theme.s1; width: parent.width - 2 * x; spacing: Theme.px(4)
        Field { width: parent.width - 2 * Theme.controlSm - 2 * parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search markers"; onTextChanged: page.words = text; onEscaped: { text = ""; page.app.back(true) } }
        IconButton { compact: true; icon: "plus"; tip: page.app.ranged ? "add marker for selection (M)" : "add marker at playhead (M)"; onClicked: page.app.marker() }
        IconButton { id: more; compact: true; icon: "dots-three"; tip: "more"; onClicked: page.app.menuAt(more, 0, height + Theme.px(4), [
            { text: "split at markers", icon: "=audiosplit", enabled: page.shown.length > 0, run: page.splitAll },
            { text: "delete all markers", icon: "trash", enabled: page.app.song.markers.length > 0, run: () => page.app.ask("all", { list: Array.from(page.app.song.markers).map(m => ({ id: "markers.delete", params: { id: m.id } })) }) }]) }
    }
    ListView {
        id: list
        anchors.top: head.bottom; anchors.topMargin: Theme.s2; anchors.bottom: parent.bottom
        x: Theme.s2; width: parent.width - 2 * x
        clip: true; spacing: Theme.px(2)
        model: page.shown.length
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: list }
        C.ScrollBar.vertical: Scroll {}
        delegate: ListRow {
            id: row
            required property int index
            readonly property var m: page.shown[index] || ({ id: 0, name: "", start: 0, end: 0, range: false })
            width: list.width
            icon: m.range ? "arrows-horizontal" : "bookmark-simple"
            text: m.name
            note: m.range ? page.app.fmt(m.start) + " – " + page.app.fmt(m.end) : page.app.fmt(m.start)
            on: Math.abs(m.start - page.app.now) < 1
            onClicked: { if (m.range) page.app.select({ start: m.start, end: m.end }); page.app.seek(m.start) }
            onDoubleClicked: page.app.rename(m.name, (n) => page.app.run("markers.edit", { id: m.id, name: n }))
            tools: Row {
                SmallButton { icon: "pencil-simple"; tip: "rename"; onClicked: page.app.rename(row.m.name, (n) => page.app.run("markers.edit", { id: row.m.id, name: n })) }
                SmallButton { icon: "trash"; tip: "delete"; onClicked: page.app.run("markers.delete", { id: row.m.id }) }
            }
        }
    }
    Txt { visible: !page.shown.length; anchors.centerIn: list; width: parent.width - Theme.px(60); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: page.words.length ? "No matching markers" : "No markers yet. Press M to add one at the playhead"; color: Theme.textMuted }
}
