import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// What the film is made of: folders, clips, sounds, sequences. Pointing along a picture runs
// through it; dragging one to the timeline puts it there.
Item {
    id: p
    required property var app
    property string words
    property real folder: 0                 // 0: the project itself
    property string how: Store.value("film/how", "pictures")            // pictures, rows, table, board
    onHowChanged: Store.setValue("film/how", how)
    readonly property bool rows: how === "rows"
    property string by: Store.value("film/sort", "")                    // "": as they came
    property bool back_: Store.flag("film/sortBack", false)
    onByChanged: Store.setValue("film/sort", by)
    onBack_Changed: Store.setValue("film/sortBack", back_)
    readonly property var ways: [["", "import order", "list"], ["name", "name", "text-t"], ["type", "kind", "film-strip"], ["d", "duration", "clock"], ["fps", "frame rate", "gauge"], ["color", "color", "tag"], ["used", "usage", "rows"]]
    function sorted(l) {
        const k = by, s = back_ ? -1 : 1;
        return l.slice().sort((a, b) => (b.bin ? 1 : 0) - (a.bin ? 1 : 0) || (!k.length ? 0 : s * (typeof a[k] === "number" && typeof b[k] === "number" ? a[k] - b[k] : String(a[k] || "").localeCompare(String(b[k] || ""), undefined, { numeric: true }))));
    }
    // a folder that fills itself
    property var gathered: []
    readonly property var watched: app.bins
    onWatchedChanged: gather()
    onFolderChanged: gather()
    function gather() { if (bin && bin.search) app.look("project.searchBinItems", { bin: folder }, (v) => { if (p) p.gathered = Array.from(v.items || v || []).map(x => typeof x === "object" ? x.id || x.item : x) }); else gathered = [] }
    readonly property var all: Array.from(app.bins)
    readonly property var bin: all.find(b => b.bin && b.id === folder) || null
    readonly property var shown: {
        const q = words.trim().toLowerCase();
        if (q.length) return sorted(all.filter(i => (i.name + " " + (i.type || "")).toLowerCase().indexOf(q) >= 0));
        if (bin && bin.search) return sorted(all.filter(i => !i.bin && gathered.indexOf(i.id) >= 0));
        return sorted(all.filter(i => (i.parent || 0) === (bin ? folder : 0)));
    }
    readonly property var chosen: new Set(Array.from(app.sel.items))
    readonly property var lostOnes: all.filter(i => !i.bin && i.offline)
    // ways to look at the media, kept under names
    function looks(at) {
        const all = Array.from(Store.value("film/viewPresets", []) || []), put = (l) => Store.setValue("film/viewPresets", l), a = app;
        const set = (v) => { how = v.how; by = v.by; back_ = v.back === true; a.wide = Theme.px(v.wide || 304); Store.setValue("film/wide", v.wide || 304); if (v.columns) a.run("project.columns.set", { columns: v.columns }, () => { if (table.item) table.item.read() }) };
        const now = () => ({ how: how, by: by, back: back_, wide: Math.round(a.wide / Theme.px(1)) });
        a.menuAt(at, 0, at.height + Theme.px(4), all.map(v => ({ text: v.name, raw: true, icon: v.how === how && v.by === by && (v.back === true) === back_ ? "check" : "stack", run: () => set(v) })).concat([all.length ? null : undefined,
            { text: "save current view…", icon: "floppy-disk", run: () => a.rename("My view", (n) => a.look("project.columns.list", {}, (c) => put(all.filter(v => v.name !== n).concat([Object.assign(now(), { name: n, columns: Array.from(c.available).filter(x => x.shown).map(x => x.name) })])))) },
            all.length ? { text: "delete preset…", icon: "trash", run: () => Qt.callLater(() => a.menuAt(at, 0, at.height + Theme.px(4), all.map(v => ({ text: v.name, raw: true, icon: "trash", run: () => put(all.filter(x => x !== v)) })))) } : undefined]));
    }
    function search() { find.input.forceActiveFocus(); find.input.selectAll() }
    function choose(i, m) {
        const add = m && m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier);
        let l = add ? Array.from(chosen) : [];
        if (add && chosen.has(i.id)) l = l.filter(x => x !== i.id); else l.push(i.id);
        app.run("project.select", { items: l });
        app.back(true);
    }
    function open(i) {
        if (i.bin) { folder = i.id; words = ""; find.text = "" }
        else if (i.kind === "sequence" || i.kind === "multicam") app.run("sequence.open", { item: i.id });
        else app.run("source.open", { item: i.id });
    }
    function load(i) {
        const l = chosen.has(i.id) ? all.filter(x => !x.bin && chosen.has(x.id)).map(x => x.id) : [i.id];
        return { kind: i.bin ? "bin" : "item", ids: l, bin: i.bin ? i.id : 0, name: l.length > 1 ? l.length + " clips" : i.name, icon: icon(i), d: i.d || 0, video: i.video, audio: i.audio };
    }
    function ink(i) { return i.color ? app.tone(i.color) : app.kindInk(i.kind) }
    function icon(i) { return i.bin ? "folder-simple" : ({ video: "film-strip", audio: "waveform", still: "image", sequence: "rows", multicam: "squares-four", title: "text-t", adjustment: "circle-half-tilt", generated: "film-slate", script: "article" })[i.kind] || "file" }
    // something dragged over here: into the folder under it
    function take(c, at) {
        if (c.kind !== "item" && c.kind !== "bin") return false;
        const g = view.mapFromItem(p, at.x, at.y), n = view.indexAt(g.x + view.contentX, g.y + view.contentY), i = shown[n];
        if (i && i.bin && i.id !== c.bin) app.run("project.moveToBin", { items: c.kind === "bin" ? [c.bin] : c.ids, bin: i.id });
        return true;
    }
    function menu(i, item, x, y) {
        if (!chosen.has(i.id) && !i.bin) app.run("project.select", { items: [i.id] });
        const a = app, one = i.id, many = chosen.has(i.id) && chosen.size > 1 ? Array.from(chosen) : [i.id];
        if (i.bin) { a.menuAt(item, x, y, [
            { text: "open", icon: "folder-open", run: () => p.open(i) },
            { text: "rename", icon: "pencil-simple", run: () => a.rename(i.name, (t) => a.run("project.renameBin", { bin: one, name: t })) },
            i.search ? { text: "edit search…", icon: "list-magnifying-glass", run: () => a.fill("project.editSearchBin", { bin: one }) } : undefined,
            i.search ? undefined : { text: "import media here…", icon: "plus", run: () => a.chooseMedia(one) },
            { text: "move out of folder", icon: "arrow-up", enabled: !!i.parent, run: () => a.run("project.moveToBin", { items: [one], bin: null }) },
            { text: "export sequences…", icon: "queue", run: () => a.exportsWithEncode() ? a.encodeAll(a.bins.filter(b => b.parent === one && b.kind === "sequence")) : a.choose("folder", ["--title", "destination"], (l) => a.run("export.queue.addBin", { bin: one, path: l[0] }, () => a.showPage("export"))) },
            null, { text: "delete", icon: "trash", run: () => i.search ? a.run("project.deleteSearchBin", { bin: one }) : a.run("project.delete", { items: [one] }) }]); return }
        const seq = i.kind === "sequence" || i.kind === "multicam";
        a.menuAt(item, x, y, [
            { text: seq ? "open" : "open in source monitor", icon: seq ? "rows" : "eye", run: () => p.open(i) },
            i.kind === "sequence" && a.exportsWithEncode() ? { text: many.length > 1 ? "export sequences" : "export sequence", icon: "export", run: () => a.encodeAll(a.bins.filter(b => many.indexOf(b.id) >= 0 && b.kind === "sequence")) } : undefined,
            { text: "insert at playhead", icon: "arrow-line-down", enabled: a.hasSeq, run: () => a.run("timeline.place", { items: many, time: a.now, insert: false }) },
            { text: "new sequence from clip", icon: "plus", run: () => a.run("file.newSequenceFromClip", { items: many }) },
            null,
            { text: "rename", icon: "pencil-simple", run: () => a.rename(i.name, (t) => a.run("clip.rename", { item: one, name: t })) },
            { text: "color label", icon: "tag", run: () => Qt.callLater(() => p.labels(item, x, y, many)) },
            { text: "new folder from selection", icon: "folder-simple-plus", run: () => a.run("file.newBinFromSelection", { items: many }) },
            !seq ? { text: "create subclip…", icon: "crop", run: () => a.fill("clip.makeSubclip", { item: one }) } : undefined,
            many.length > 1 ? { text: "create multicam sequence…", icon: "squares-four", run: () => a.fill("clip.createMulticam", { items: many }) } : undefined,
            many.length > 1 ? { text: "sync video and audio…", icon: "arrows-merge", run: () => a.fill("clip.mergeClips", { items: many }) } : undefined,
            null,
            i.path ? { text: i.offline ? "relink media…" : "replace media…", icon: "link", run: () => a.choose("open", ["--title", "relink " + i.name], (l) => i.offline ? a.relink(one, i.name, l[0]) : a.run("media.replaceFootage", { item: one, path: l[0] })) } : undefined,
            i.path ? { text: i.proxy ? "detach proxy" : "create proxy…", icon: "gauge", run: () => i.proxy ? a.run("media.detachProxies", { items: many }) : a.fill("media.createProxies", { items: many }) } : undefined,
            i.audio ? { text: "transcribe", icon: "chat-circle-text", run: () => { a.library = "words"; a.run("transcript.generate", { items: many, wait: false }) } } : undefined,
            { text: "file info…", icon: "wrench", run: () => Qt.callLater(() => p.deeper(i, item, x, y, many)) },
            { text: "interpret footage…", icon: "sliders-horizontal", run: () => a.fill("clip.interpretFootage", { items: many }) },
            { text: "metadata…", icon: "info", run: () => { a.run("edit.deselectAll", {}, () => a.run("project.select", { items: many })); a.page = "clip"; a.showPanel = true } },
            i.path ? { text: "show in files", icon: "folder", run: () => Os.detach(["shade-files", i.path]) } : undefined,
            null,
            { text: "delete", icon: "trash", key: "Del", run: () => a.run("project.delete", { items: many }) }
        ]);
    }
    function deeper(i, item, x, y, many) {
        const a = app, one = i.id, o = { items: many };
        a.menuAt(item, x, y, [
            a.hasSource && a.source.item === one ? { text: "set current frame as thumbnail", icon: "image", run: () => a.run("clip.setPosterFrame", { item: one, time: Math.round(a.sourceNow) }) } : undefined,
            { text: "reset thumbnail", icon: "arrow-counter-clockwise", run: () => a.run("clip.clearPosterFrame", { item: one }) },
            i.sub ? { text: "edit subclip…", icon: "crop", run: () => a.fill("clip.editSubclip", { item: one }) } : undefined,
            i.audio ? { text: "audio channels…", icon: "speaker-high", run: () => a.fill("clip.audioChannels", o) } : undefined,
            i.audio ? { text: "split audio channels into clips", icon: "split-vertical", run: () => a.run("clip.breakoutToMono", o) } : undefined,
            i.audio && i.video ? { text: "extract audio", icon: "waveform", run: () => a.run("clip.extractAudio", o) } : undefined,
            i.path ? { text: "save metadata to .xmp file", icon: "note-pencil", run: () => a.run("clip.updateMetadata", o, (v) => { const n = Array.from(v.written || []).length; a.say(n ? "metadata saved for " + n + (n === 1 ? " clip" : " clips") : "no metadata was saved", n ? "done" : "warn") }) } : undefined,
            { text: "modify timecode…", icon: "clock", run: () => a.fill("clip.modifyTimecode", { item: one }) },
            i.offline ? { text: "edit offline clip…", icon: "pencil-simple", run: () => a.fill("clip.editOffline", { item: one }) } : undefined,
            /\.(dng|cr2|cr3|nef|arw|raf|r3d|braw|ari|mxf)$/i.test(i.path || "") ? { text: "raw settings…", icon: "aperture", run: () => a.fill("clip.sourceSettings", o) } : undefined,
            null,
            i.path && !i.offline ? { text: "open in default app", icon: "arrow-square-out", run: () => a.run("edit.editOriginal", o) } : undefined,
            i.path && !i.proxy ? { text: "attach proxy…", icon: "gauge", run: () => a.choose("open", ["--title", "attach proxy for " + i.name], (l) => a.run("media.attachProxies", { item: one, path: l[0] })) } : undefined,
            i.proxy ? { text: "relink original…", icon: "link", run: () => a.choose("open", ["--title", "relink original for " + i.name], (l) => a.run("media.reconnectFullRes", { item: one, path: l[0] })) } : undefined,
            i.path && !i.offline ? { text: "make offline", icon: "link-break", run: () => a.run("media.makeOffline", o) } : undefined,
            { text: "automate to sequence…", icon: "list-numbers", enabled: a.hasSeq, run: () => a.fill("clip.automateToSequence", o) },
            { text: "export as project…", icon: "export", run: () => a.chooseSave("export as project", i.name.replace(/\.[^.]*$/, "") + ".fcproj", ["*.fcproj"], (f) => a.run("file.exportSelectionProject", { path: f, items: many }, () => a.say("saved as " + a.fileName(f), "done"))) }]);
    }
    function labels(item, x, y, ids) { const i = all.find(q => q.id === ids[0]) || ({}); app.menuAt(item, x, y, app.inkMenu("automatic", (n) => app.run("edit.label", { label: n || (i.video ? "Iris" : "Caribbean"), items: ids }), String(i.color || "").slice(1), i.kind === "title").concat([null, { text: "another color…", icon: "palette", run: () => app.pickColor(item, "", false, (v, last) => { if (last !== false) app.run("edit.label", { label: v, items: ids }) }) }])) }
    function makeMenu(item) {
        const a = app, b = p.bin ? { bin: p.folder } : {};
        a.menuAt(item, 0, item.height + Theme.px(4), [
            { text: "import media…", icon: "film-strip", run: () => a.chooseMedia(p.bin ? p.folder : undefined) },
            { text: "import image sequence…", icon: "images", run: () => a.choose("open", ["--title", "select the first image"], (l) => a.run("file.importImageSequence", Object.assign({ path: l[0] }, b))) },
            null,
            { text: "new sequence…", icon: "rows", run: () => a.fill("file.newSequence", b) },
            { text: "folder", icon: "folder-simple-plus", run: () => a.rename("New folder", (t) => a.run("file.newBin", Object.assign({ name: t }, p.bin ? { parent: p.folder } : {}))) },
            { text: "new search folder…", icon: "list-magnifying-glass", run: () => a.fill("file.newSearchBin") },
            null,
            { text: "adjustment layer", icon: "circle-half-tilt", run: () => a.run("file.newAdjustmentLayer", b) },
            { text: "color matte…", icon: "paint-bucket", run: () => a.fill("file.newColorMatte", b) },
            { text: "transparent video", icon: "checkerboard", run: () => a.run("file.newTransparentVideo", b) },
            { text: "offline clip…", icon: "link-break", run: () => a.fill("file.newOfflineFile") },
            { text: "black", icon: "square", run: () => a.run("file.newBlackVideo", Object.assign({ seconds: 5 }, b)) },
            { text: "bars and tone", icon: "chart-bar", run: () => a.run("file.newBarsAndTone", b) },
            { text: "countdown leader", icon: "clock-countdown", run: () => a.run("file.newCountingLeader", b) },
            { text: "script", icon: "article", run: () => a.fill("script.create") },
            { text: "sample media…", icon: "film-slate", run: () => a.fill("file.importDemoFootage") }
        ]);
    }
    Connections { target: p.app; function onReveal(id) { const i = p.all.find(x => x.id === id); if (!i) return; find.text = ""; p.folder = i.parent || 0; p.app.run("project.select", { items: [id] }); Qt.callLater(() => view.positionViewAtIndex(p.shown.findIndex(x => x.id === id), GridView.Contain)) } }

    Row {
        id: head
        width: parent.width - Theme.s2; x: Theme.px(2)
        spacing: Theme.px(4)
        Field { id: find; width: parent.width - add.width - lay.width - 2 * parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search media"; onTextChanged: p.words = text; onEscaped: { text = ""; p.app.back(true) } }
        IconButton { id: lay; compact: true; icon: ({ pictures: "squares-four", rows: "rows", table: "table", board: "cards" })[p.how] || "squares-four"; tip: "view options"; onClicked: {
                const w = (n, id, ic) => ({ text: n, icon: p.how === id ? "check" : ic, run: () => p.how = id });
                p.app.menuAt(lay, 0, lay.height + Theme.px(4), [w("pictures", "pictures", "squares-four"), w("list view", "rows", "rows"), w("table view", "table", "table"), w("freeform view", "board", "cards"), null].concat(p.ways.map(x => ({ text: x[1], icon: p.by === x[0] ? "check" : x[2], run: () => p.by = x[0] })), [null, { text: "reverse order", icon: p.back_ ? "check" : "arrows-down-up", enabled: p.by.length > 0, run: () => p.back_ = !p.back_ }, p.how === "table" ? { text: "columns…", icon: "columns", run: () => Qt.callLater(() => table.item.columns(lay)) } : undefined, null, { text: "view presets…", icon: "stack", run: () => Qt.callLater(() => p.looks(lay)) }])) } }
        IconButton { id: add; compact: true; icon: "plus"; tip: "import or create"; onClicked: p.makeMenu(add) }
    }
    Column {
        id: way
        anchors.top: head.bottom; anchors.topMargin: Theme.px(6)
        width: head.width; x: head.x
        spacing: Theme.px(4)
        ListRow { visible: p.bin !== null && !p.words.length; icon: "arrow-left"; text: p.bin ? p.bin.name : ""; sub: p.shown.length === 1 ? "1 thing" : p.shown.length + " things"; onClicked: p.folder = p.bin && p.bin.parent || 0 }
        ListRow { visible: p.lostOnes.length > 0; icon: "link-break"; ink: Theme.orange; text: p.lostOnes.length === 1 ? "One file is missing" : p.lostOnes.length + " files are missing"; note: "Click to find them"; onClicked: p.app.project("files") }
    }
    GridView {
        id: view
        anchors.top: way.bottom; anchors.topMargin: Theme.px(4)
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        visible: p.how !== "table" && p.how !== "board"
        boundsBehavior: Flickable.StopAtBounds
        readonly property int across: Math.max(2, Math.floor(width / Theme.px(190)))
        cellWidth: p.rows ? width - Theme.s2 : Math.floor((width - Theme.s2) / across)
        cellHeight: p.rows ? Theme.px(40) : Math.round((cellWidth - Theme.px(8)) * 9 / 16 + Theme.px(30))
        model: visible ? p.shown.length : 0
        SmoothScroll { flickable: view }
        C.ScrollBar.vertical: Scroll {}
        delegate: Item {
            id: cell
            required property int index
            readonly property var i: p.shown[index] || ({ id: 0, name: "", bin: true })
            readonly property bool on: p.chosen.has(i.id) || !i.bin && p.app.hasSource && p.app.sourceShown && p.app.source.item === i.id && !p.chosen.size
            width: view.cellWidth; height: view.cellHeight
            Accessible.role: Accessible.ListItem
            Accessible.name: i.name
            Accessible.selected: on
            Accessible.onPressAction: p.open(cell.i)
            Rectangle { anchors.fill: parent; anchors.margins: Theme.px(1); radius: Theme.rControl; color: cell.on ? Theme.selBg : ma.containsMouse ? Theme.inner : "transparent" }
            Thumb {
                id: pic
                x: Theme.px(4); y: Theme.px(4)
                width: p.rows ? Math.round(height * 16 / 9) : parent.width - Theme.px(8); height: p.rows ? parent.height - Theme.px(8) : Math.round(width * 9 / 16)
                radius: Theme.px(3)
                app: p.app
                item: cell.i.bin ? null : cell.i
                // along the picture is along the clip, in steps
                readonly property real along: ma.containsMouse && !cell.i.still && !ma.moving ? Math.floor(Math.max(0, Math.min(0.999, (ma.mouseX - x) / width)) * 24) / 24 : -1
                t: !cell.i.d ? 0 : Math.round(cell.i.d * (along >= 0 ? along : 0.12))
                Icon { visible: cell.i.bin; anchors.centerIn: parent; name: "folder-simple"; size: p.rows ? Theme.px(16) : Theme.px(30); color: Theme.textMuted }
                Txt { visible: cell.i.bin && !p.rows; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(5); text: cell.i.count || ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                Rectangle { visible: pic.along >= 0 && cell.i.video === true; x: pic.along * parent.width; width: Math.max(1, Theme.px(1)); height: parent.height; color: Theme.primary }
                Rectangle { anchors.fill: parent; color: "transparent"; radius: parent.radius; border.width: cell.on ? Theme.selOutline : 1; border.color: cell.on ? Theme.primary : Theme.hair }
                Rectangle {
                    visible: !p.rows && !cell.i.bin && !cell.i.still
                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(4)
                    width: dur.width + Theme.px(8); height: Theme.px(16); radius: Theme.px(3)
                    color: Qt.rgba(0, 0, 0, 0.62)
                    Txt { id: dur; anchors.centerIn: parent; text: cell.i.d ? p.app.clockOf(cell.i.d) : ""; color: "white"; font.pixelSize: Theme.fsMicro }
                }
            }
            Icon { id: kindIcon; x: p.rows ? pic.x + pic.width + Theme.s2 : Theme.px(5); y: p.rows ? (parent.height - height) / 2 : pic.y + pic.height + Theme.px(6); name: p.icon(cell.i); size: Theme.px(12); color: cell.i.bin ? Theme.textFaint : p.ink(cell.i) }
            Txt {
                anchors.left: kindIcon.right; anchors.leftMargin: Theme.px(5)
                anchors.verticalCenter: kindIcon.verticalCenter
                width: (p.rows ? side.x : parent.width) - x - Theme.px(6)
                elide: Text.ElideRight
                text: cell.i.name; textFormat: Text.PlainText
                font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
                color: cell.i.used || cell.i.bin ? Theme.textBody : Theme.textPrimary
            }
            Txt { id: side; visible: p.rows; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: cell.i.bin ? cell.i.count : cell.i.still ? "" : p.app.clockOf(cell.i.d || 0); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
            Carrier { id: ma; app: p.app; load: () => p.load(cell.i); onTapped: (m) => { if (cell.i.bin) p.open(cell.i); else p.choose(cell.i, m) } onTwice: p.open(cell.i); onMenu: (x, y) => p.menu(cell.i, cell, x, y) }
        }
    }
    Loader { id: table; anchors.fill: view; active: p.how === "table"; sourceComponent: Table { app: p.app; page: p } }
    Loader { anchors.fill: view; active: p.how === "board"; sourceComponent: Board { app: p.app; page: p } }
    Column {
        visible: !p.shown.length
        anchors.centerIn: parent
        width: parent.width - Theme.px(48)
        spacing: Theme.s3
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: p.words.length ? "magnifying-glass" : "film-strip"; size: Theme.px(30); color: Theme.textFaint }
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textMuted; text: p.words.length ? "No matching media" : "Drop video, audio or images here" }
        Button { visible: !p.words.length; anchors.horizontalCenter: parent.horizontalCenter; icon: "plus"; text: "import media…"; onClicked: p.app.chooseMedia(p.bin ? p.folder : undefined) }
    }
}
