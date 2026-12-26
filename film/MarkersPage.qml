import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Notes along the film, in order. The one at the playhead opens to be written in.
Item {
    id: page
    required property var app
    property string words
    readonly property bool src: app.active_ === "source"
    readonly property var all: src ? Array.from(app.source.markers || []) : app.hasSeq ? Array.from(app.seq.markers) : []
    readonly property var shown: all.filter(m => hidden.indexOf(m.colorName) < 0).filter(m => !words.length || (m.name + " " + m.comment).toLowerCase().indexOf(words.toLowerCase()) >= 0)
    property real open: 0
    readonly property string to: src ? "source" : "program"
    property var hidden: []                 // colors that aren't shown
    function colors(from) { const a = app; a.menuAt(from, 0, from.height, a.labels.map(l => ({ l: l, all: [l.name].concat(Object.keys(a.olds).filter(o => a.olds[o] === l.name)) })).map(q => ({ text: q.l.text, ink: hidden.indexOf(q.l.name) < 0 ? q.l.color : Theme.inner, run: () => { const h = hidden.indexOf(q.l.name) < 0 ? hidden.concat(q.all) : hidden.filter(n => q.all.indexOf(n) < 0); hidden = h; a.run("markers.filterColors", { hidden: h }) } })).concat([null, { text: "all markers", icon: "eye", enabled: hidden.length > 0, run: () => { hidden = []; a.run("markers.showAllMarkerColors") } }])) }
    function edit(m, o) { app.run("markers.edit", Object.assign({ target: to, marker: m.id }, o)) }
    Row {
        id: head
        x: Theme.s3; y: Theme.s2; width: parent.width - 2 * x; spacing: Theme.px(4)
        Field { width: parent.width - 2 * Theme.controlSm - 2 * parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search markers"; onTextChanged: page.words = text; onEscaped: { text = ""; page.app.back(true) } }
        IconButton { compact: true; icon: "plus"; tip: "add marker at playhead (M)"; onClicked: page.app.run("markers.add", { target: page.to }) }
        IconButton { id: more; compact: true; icon: "dots-three"; tip: "more"; onClicked: page.app.menuAt(more, 0, height + Theme.px(4), [
            page.app.item("add marker from in to out", "arrows-horizontal", "markers.addRangeInOut"), page.app.item("add chapter marker…", "book-open", "markers.addChapter", undefined, { run: () => page.app.rename("Chapter", (n) => page.app.run("markers.addChapter", { name: n })) }), page.app.item("add cue point…", "lightning", "markers.addFlashCue", undefined, { run: () => page.app.rename("Cue", (n) => page.app.run("markers.addFlashCue", { name: n })) }), null,
            { text: "export markers as CSV…", icon: "export", run: () => page.app.chooseSave("export markers", page.app.doc.title + " markers.csv", ["*.csv"], (f) => page.app.run("markers.exportCsv", { path: f }, () => page.app.say("saved as " + page.app.fileName(f), "done"))) }, page.app.item("filter by color…", "tag", "markers.showAllMarkerColors", undefined, { enabled: true, run: () => Qt.callLater(() => page.colors(more)) }), page.app.item("copy markers with clips", "copy", "markers.copyPasteIncludesSequenceMarkers"), page.app.item("ripple sequence markers", page.app.switches.rippleMarkers ? "check" : "", "markers.rippleSequenceMarkers"), null, page.app.item("delete all markers", "trash", "markers.clearAll", { target: page.to })]) }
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
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var m: page.shown[index] || ({ id: 0, s: 0, d: 0, name: "", comment: "", color: "", kind: "" })
            readonly property bool here: Math.abs(m.s - (page.src ? page.app.sourceNow : page.app.now)) < page.app.fd / 2
            readonly property bool wide: page.open === m.id
            width: list.width; height: wide ? inner.height + Theme.px(40) : Theme.px(m.comment.length ? 44 : 32)
            radius: Theme.rControl
            color: wide ? Theme.inner : here ? Theme.selBg : ra.containsMouse ? Theme.inner : "transparent"
            Icon { x: Theme.s2; y: Theme.px(9); name: ({ Chapter: "book-open", WebLink: "link", FlashCue: "lightning", Segmentation: "square-split-horizontal" })[row.m.kind] || "bookmark-simple"; size: Theme.px(14); color: page.app.tone(row.m.color) }
            Txt { x: Theme.px(30); y: Theme.px(7); width: tm.x - x - Theme.s2; elide: Text.ElideRight; text: row.m.name.length ? row.m.name : "Marker"; textFormat: Text.PlainText; color: row.m.name.length ? Theme.textPrimary : Theme.textMuted; font.weight: Theme.wStrong }
            Txt { visible: !row.wide; x: Theme.px(30); y: Theme.px(24); width: parent.width - x - Theme.s2; elide: Text.ElideRight; text: row.m.comment.replace(/\n/g, " "); textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
            Txt { id: tm; anchors.right: parent.right; anchors.rightMargin: Theme.s2; y: Theme.px(8); text: page.app.tc(row.m.s); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            MouseArea { id: ra; width: parent.width; height: Theme.px(32); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { page.app.seek(row.m.s, page.to); page.open = row.wide ? 0 : row.m.id } }
            Column {
                id: inner
                visible: row.wide
                x: Theme.s2; y: Theme.px(34); width: parent.width - 2 * x; spacing: Theme.px(6)
                Field { width: parent.width; text: row.m.name; placeholder: "Name"; input.onEditingFinished: if (text !== row.m.name) page.edit(row.m, { name: text }); onAccepted: page.app.back(true) }
                Writing { width: parent.width; text: row.m.comment; placeholder: "Note"; onDone: (s) => page.edit(row.m, { comment: s }) }
                Flow { width: parent.width; spacing: Theme.px(4); Repeater { model: page.app.labels; delegate: Rectangle { required property var modelData; width: Theme.px(18); height: width; radius: Theme.px(4); color: modelData.color; border.width: page.app.labelOf(String(row.m.colorName)) === modelData ? Theme.selOutline : 0; border.color: Theme.textPrimary; Accessible.role: Accessible.Button; Accessible.name: modelData.text; MouseArea { id: ca; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.edit(row.m, { color: modelData.name }) } Tip { target: ca; text: modelData.text } } } }
                Item {
                    width: parent.width; height: Theme.px(28)
                    Drop { width: Theme.px(150); implicitHeight: Theme.px(26); options: [["comment", "Note"], ["chapter", "Chapter"], ["segmentation", "Section"], ["webLink", "Link"], ["flashCue", "Cue"]].map(x => ({ text: x[1], value: x[0] })); current: ({ Comment: "Note", Chapter: "Chapter", Segmentation: "Section", WebLink: "Link", FlashCue: "Cue" })[row.m.kind] || ""; onPicked: (i, v) => page.edit(row.m, { kind: v }) }
                    ValueBox { anchors.right: del.left; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: "duration"; size: Theme.fsSmall; text: row.m.d ? page.app.long(row.m.d) : "no duration"; onTyped: (n, t) => { const v = page.app.readTime(t, 0, { fd: page.app.fd, base: page.app.hasSeq ? page.app.seq.base : 25, startFrame: 0 }); if (v >= 0) page.edit(row.m, { durationFrames: Math.round(v / page.app.fd) }) } }
                    SmallButton { id: del; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; tip: "delete"; onClicked: page.app.run("markers.delete", { target: page.to, marker: row.m.id }) }
                }
            }
        }
    }
    Txt { visible: !page.shown.length; anchors.centerIn: list; width: parent.width - Theme.px(60); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: page.words.length ? "No matching markers" : "No markers yet. Press M to add one at the playhead"; color: Theme.textMuted }
}
