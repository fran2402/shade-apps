import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Where something is in the film: its clips, markers, captions and media by their names and words.
// The arrows go through what was found, and the picture goes along.
Popup {
    id: c
    required property var app
    property string words
    property string what: Store.value("film/searchIn", "")          // "": everywhere
    onWhatChanged: { Store.setValue("film/searchIn", what); at = 0 }
    property int at: 0
    readonly property var kinds: [["", "everything"], ["clip", "clips"], ["marker", "markers"], ["caption", "captions"], ["item", "media"]]
    readonly property var found: {
        const q = words.trim().toLowerCase(), a = app, out = [];
        if (!visible || !q.length) return out;
        const has = (t) => String(t || "").toLowerCase().indexOf(q) >= 0, s = a.hasSeq ? a.seq : null;
        if (s) {
            for (const [kind, l] of [["video", s.video], ["audio", s.audio]]) Array.from(l).forEach((t, n) => {
                for (const k of t.clips) if (has(k.name)) out.push({ kind: "clip", id: k.id, t: k.s, text: k.name, where: t.tag, icon: kind === "audio" ? "waveform" : k.kind === "title" ? "text-t" : "film-strip", ink: k.color ? a.tone(k.color) : t.color ? a.tone(t.color) : a.trackInk(kind, n + 1) });
            });
            for (const m of s.markers) if (has(m.name) || has(m.comment)) out.push({ kind: "marker", id: m.id, t: m.s, text: m.name || m.comment, where: m.name && has(m.comment) ? m.comment : "", icon: "bookmark-simple", ink: a.tone(m.color) });
            for (const t of s.captions) for (const k of t.items) if (has(k.text) || has(k.who)) out.push({ kind: "caption", id: k.id, t: k.s, text: k.text.replace(/\n/g, " "), where: k.who || t.tag, icon: "chat-circle-text", ink: a.trackInk("captions", 1) });
        }
        out.sort((x, y) => x.t - y.t);
        for (const i of a.bins) if (has(i.name)) out.push({ kind: "item", id: i.id, t: -1, text: i.name, where: i.bin ? "folder" : "", icon: i.bin ? "folder" : i.kind === "audio" ? "waveform" : "film-strip", ink: i.color ? a.tone(i.color) : a.kindInk(i.kind) });
        return out;
    }
    readonly property var shown: what.length ? found.filter(x => x.kind === what) : found
    onShownChanged: at = Math.min(at, Math.max(0, shown.length - 1))
    readonly property var clips: shown.filter(x => x.kind === "clip")
    function start() { open(); box.input.forceActiveFocus(); box.input.selectAll() }
    function show(x) {
        if (!x) return;
        if (x.kind === "clip") app.run("timeline.select", { clips: [x.id] });
        else if (x.kind === "caption") app.run("captions.select", { captions: [x.id] });
        else if (x.kind === "item") { app.library = "media"; app.showLibrary = true; Qt.callLater(() => c.app.reveal(x.id)) }
        if (x.t >= 0) app.seek(x.t);
    }
    function step(d) { if (!shown.length) return; at = (at + d + shown.length) % shown.length; list.positionViewAtIndex(at, ListView.Contain); show(shown[at]) }
    x: parent ? Math.round(parent.width - width - Theme.px(56)) : 0
    y: Theme.px(56)
    width: Theme.px(420)
    padding: Theme.s2
    modal: false
    background: Frost { follow: c; deep: true }
    contentItem: Column {
        spacing: Theme.s2
        Field {
            id: box
            width: parent.width
            icon: "magnifying-glass"
            placeholder: "Search the project"
            onTextChanged: { c.words = text; c.at = 0 }
            onAccepted: { c.show(c.shown[c.at]); c.close() }
            onEscaped: c.close()
            Keys.onDownPressed: c.step(1)
            Keys.onUpPressed: c.step(-1)
        }
        Seg { width: parent.width; fill: true; implicitHeight: Theme.controlSm; model: c.kinds.map(k => ({ text: k[1] })); currentIndex: Math.max(0, c.kinds.findIndex(k => k[0] === c.what)); onActivated: (i) => c.what = c.kinds[i][0] }
        ListView {
            id: list
            width: parent.width; height: Math.min(contentHeight, Theme.px(360))
            clip: true; model: c.shown; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                width: list.width; height: Theme.px(32); radius: Theme.rControl
                color: index === c.at ? Theme.selBg : ra.containsMouse ? Theme.inner : "transparent"
                Accessible.role: Accessible.ListItem; Accessible.name: modelData.text
                Accessible.onPressAction: c.show(modelData)
                Icon { id: ri; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: row.modelData.icon; size: Theme.px(14); color: row.modelData.ink }
                Txt { id: rn; anchors.left: ri.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, row.width - x - rt.width - Theme.s4); elide: Text.ElideRight; text: row.modelData.text; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                Txt { anchors.left: rn.right; anchors.leftMargin: Theme.s2; anchors.right: rt.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: row.modelData.where; textFormat: Text.PlainText; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
                Txt { id: rt; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.t >= 0 ? c.app.tc(row.modelData.t) : ""; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
                MouseArea { id: ra; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { c.at = row.index; c.show(row.modelData) } onDoubleClicked: c.close() }
            }
        }
        Txt { visible: !c.shown.length; x: Theme.s2; bottomPadding: Theme.px(4); color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: c.words.trim().length ? "No results for “" + c.words.trim() + "”" : "Search names, notes and captions" ; textFormat: Text.PlainText }
        Item {
            visible: c.shown.length > 0
            width: parent.width; height: Theme.controlSm
            Txt { x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: c.shown.length + (c.shown.length === 1 ? " place" : " places"); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Button { visible: c.clips.length > 1; anchors.right: parent.right; compact: true; icon: "selection-all"; text: "select all " + c.clips.length + " clips"; onClicked: { c.app.run("timeline.select", { clips: c.clips.map(x => x.id), linked: false }); c.close() } }
        }
    }
}
