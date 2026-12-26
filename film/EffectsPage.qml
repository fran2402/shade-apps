import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Everything that can be put on a clip or between two, each shown on the picture at the playhead.
// Click puts it on what is chosen; dragged, on what it is dropped on.
Item {
    id: p
    required property var app
    property string words
    property string sort: Store.value("film/effects", "video")          // video, videoFade, audio, audioFade, preset
    onSortChanged: { Store.setValue("film/effects", sort); shut = ({}) }
    property var presets: []
    property var shut: ({})                 // folders that are closed
    property var kept: Store.list("film/kept")
    function read() { app.look("presets.list", {}, (v) => { if (p) p.presets = v.presets }) }
    Component.onCompleted: read()
    readonly property bool faded: sort === "videoFade" || sort === "audioFade"
    readonly property bool drawn: sort !== "audio" && sort !== "audioFade"
    // rows of the list: a folder's name, or up to two effects
    readonly property var lines: {
        const q = words.trim().toLowerCase(), out = [], folders = {}, order = [];
        const all = sort === "preset" ? presets.map(x => ({ id: x.name, name: x.name, folder: x.builtin ? "Built-in presets" : "My presets", tip: x.description, own: !x.builtin }))
                                      : app.effects.filter(e => e.kind === sort && (e.folder !== "Obsolete" || q.length));
        const put = (f, e) => { if (!folders[f]) { folders[f] = []; order.push(f) } folders[f].push(e) };
        for (const e of all) if (kept.indexOf(e.id) >= 0 && !q.length) put("Favorites", e);
        for (const e of all) if (!q.length || (e.name + " " + (e.folder || "") + " " + Array.from(e.aka || []).join(" ")).toLowerCase().indexOf(q) >= 0) put(q.length ? "Found" : e.folder || "Others", e);
        const n = drawn ? 2 : 1;
        for (const f of order) {
            const l = folders[f];
            out.push({ folder: f, count: l.length });
            if (!shut[f]) for (let i = 0; i < l.length; i += n) out.push({ items: l.slice(i, i + n) });
        }
        return out;
    }
    readonly property string standard: sort === "videoFade" ? app.switches.videoFade || "" : app.switches.audioFade || ""
    function use(e) {
        const a = app;
        if (sort === "preset") { a.run("presets.apply", { preset: e.id }); return }
        if (!faded) { a.run("effects.apply", { effect: e.id }, () => { a.page = e.id === "lumetri" ? "color" : "clip"; a.showPanel = true }); return }
        a.run(sort === "videoFade" ? "sequence.applyVideoTransition" : "sequence.applyAudioTransition", { effect: e.id });
    }
    function sample(e) { return sort === "preset" ? ["presets.apply", { preset: e.id }] : sort === "videoFade" ? ["sequence.applyVideoTransition", { effect: e.id }] : ["effects.apply", { effect: e.id }] }
    // one's own, from and to other computers
    function carry(from) {
        const a = app, own = presets.filter(x => !x.builtin).length;
        a.menuAt(from, 0, from.height, [{ text: "import presets…", icon: "download-simple", run: () => a.chooseOne("effect presets", "import", "Effect presets", ["*.json", "*.prfpset", "*"], (f) => a.run("presets.import", { path: f }, () => { p.sort = "preset"; p.read(); a.say("presets imported", "done") })) },
            { text: own ? "export presets…" : "export presets: none saved yet", icon: "export", enabled: own > 0, run: () => a.chooseSave("export presets", "effects.json", ["*.json"], (f) => a.run("presets.export", { path: f }, () => a.say("saved", "done"))) }]);
    }
    function menu(e, item, x, y) {
        const a = app, on = kept.indexOf(e.id) >= 0;
        a.menuAt(item, x, y, [
            { text: faded ? "apply to selected cut" : "apply to selected clips", icon: "plus", run: () => p.use(e) },
            faded ? { text: "set as default transition", icon: "star", enabled: e.id !== p.standard, run: () => a.run("effects.setDefaultTransition", { effect: e.id }) } : undefined,
            { text: on ? "remove from favorites" : "add to favorites", icon: "push-pin", run: () => { const l = on ? p.kept.filter(x => x !== e.id) : p.kept.concat([e.id]); Store.setValue("film/kept", l); p.kept = l } },
            e.own ? { text: "rename", icon: "pencil-simple", run: () => a.rename(e.name, (t) => a.run("presets.rename", { name: e.id, to: t }, p.read)) } : undefined,
            e.own ? { text: "delete", icon: "trash", run: () => a.run("presets.delete", { name: e.id }, p.read) } : undefined
        ]);
    }
    Field { id: find; x: Theme.px(2); width: parent.width - Theme.s2 - Theme.px(30); implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search effects"; onTextChanged: p.words = text; onEscaped: { text = ""; p.app.back(true) } }
    SmallButton { id: cr; anchors.left: find.right; anchors.leftMargin: Theme.px(4); anchors.verticalCenter: find.verticalCenter; icon: "dots-three"; tip: "import and export presets"; onClicked: p.carry(cr) }
    Choices {
        id: seg
        anchors.top: find.bottom; anchors.topMargin: Theme.px(6)
        x: Theme.px(2); width: parent.width - Theme.s2
        columns: 3
        model: [["video", "video"], ["videoFade", "transitions"], ["audio", "audio"], ["audioFade", "crossfades"], ["preset", "presets"]].map(x => ({ text: x[1], id: x[0], on: p.sort === x[0] }))
        onPicked: (i, m) => p.sort = m.id
    }
    ListView {
        id: view
        anchors.top: seg.bottom; anchors.topMargin: Theme.px(6); anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        model: p.lines.length
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 0
        SmoothScroll { flickable: view }
        C.ScrollBar.vertical: Scroll {}
        delegate: Item {
            id: line
            required property int index
            readonly property var l: p.lines[index] || ({})
            readonly property real cw: (view.width - Theme.s2) / 2
            width: view.width; height: l.folder !== undefined ? Theme.px(30) : p.drawn ? Math.round((cw - Theme.px(8)) * 9 / 16) + Theme.px(28) : Theme.px(30)
            Item {
                visible: line.l.folder !== undefined
                anchors.fill: parent
                Label { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; topPadding: 0; name: line.l.folder || "" }
                Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(14); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(11); color: Theme.textFaint; rotation: p.shut[line.l.folder] ? 0 : 180 }
                MouseArea { anchors.fill: parent; enabled: line.l.folder !== undefined; cursorShape: Qt.PointingHandCursor; onClicked: { const s = Object.assign({}, p.shut); s[line.l.folder] = !s[line.l.folder]; p.shut = s } }
            }
            Row {
                visible: line.l.items !== undefined
                anchors.fill: parent
                Repeater {
                    model: line.l.items || []
                    delegate: Item {
                        id: cell
                        required property var modelData
                        width: p.drawn ? line.cw : view.width - Theme.s2; height: line.height
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.name
                        Accessible.onPressAction: p.use(modelData)
                        Rectangle { anchors.fill: parent; anchors.margins: Theme.px(1); radius: Theme.rControl; color: ma.containsMouse ? Theme.inner : "transparent" }
                        Loader {
                            x: Theme.px(4); y: Theme.px(4); width: parent.width - Theme.px(8); height: Math.round(width * 9 / 16)
                            active: p.drawn
                            sourceComponent: Sample {
                                app: p.app; radius: Theme.px(3)
                                run: p.app.hasSeq ? p.sample(cell.modelData)[0] : ""; params: p.sample(cell.modelData)[1]
                                Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: ma.containsMouse ? Theme.selOutline : 1; border.color: ma.containsMouse ? Theme.primary : Theme.hair }
                                Rectangle { visible: p.faded && cell.modelData.id === p.standard; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.px(4); width: Theme.px(18); height: width; radius: Theme.px(3); color: Qt.rgba(0, 0, 0, 0.6); Icon { anchors.centerIn: parent; name: "star"; size: Theme.px(11); color: Theme.primary } }
                            }
                        }
                        Icon { visible: !p.drawn; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; name: cell.modelData.id === p.standard ? "star" : p.faded ? "wave-triangle" : "waveform"; size: Theme.px(14); color: cell.modelData.id === p.standard ? Theme.primary : Theme.textMuted }
                        Txt { x: p.drawn ? Theme.px(5) : Theme.px(30); y: p.drawn ? parent.height - height - Theme.px(5) : (parent.height - height) / 2; width: parent.width - x - Theme.px(5); fontSizeMode: Text.HorizontalFit; minimumPixelSize: Theme.px(8); elide: Text.ElideRight; text: cell.modelData.name; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                        Carrier {
                            id: ma
                            app: p.app
                            load: () => ({ kind: p.sort === "preset" ? "preset" : p.faded ? "fade" : "effect", id: cell.modelData.id, video: p.sort !== "audio" && p.sort !== "audioFade", name: cell.modelData.name, icon: p.faded ? "square-half" : "magic-wand" })
                            onTapped: p.use(cell.modelData)
                            onMenu: (x, y) => p.menu(cell.modelData, cell, x, y)
                            Tip { target: ma; text: cell.modelData.tip || "" }
                        }
                    }
                }
            }
        }
    }
    Txt { visible: !p.lines.length; anchors.centerIn: view; text: p.sort === "preset" && !p.words.length ? "No presets yet. Save a clip's effects\nas a preset to reuse them" : "No matching effects"; horizontalAlignment: Text.AlignHCenter; color: Theme.textMuted }
}
