import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The finished film as a file. Shade Encode makes it, with any of its presets, of a master that is
// rendered here; "quick export" is FilmCraft's own encoder, without the second app.
PanelPage {
    id: page
    required property var app
    property var presets: ({ presets: [], "default": "" })
    property var formats: []
    property string preset: Store.value("film/preset", "")
    property var over: ({})                 // what is set differently from it
    property var says: null                 // what comes of it
    property string wrong: ""
    property var queue: []
// ── with shade-encode
    readonly property bool hasEncode: Os.has("shade-encode")
    property bool quick: !hasEncode || Store.value("film/exportWith", "encode") === "quick"
    readonly property bool hb: Os.has("HandBrakeCLI")
    property var stock: []
    readonly property string encodeFiles: Os.home + "/.local/share/shade-encode"
    readonly property var mine: Array.from(Os.readJson(encodeFiles + "/presets.json") || [])
    readonly property var stars: Array.from(Os.readJson(encodeFiles + "/favorites.json") || [])
    readonly property var encodePresets: R.presetList(mine, stock)
    readonly property var encodeGroups: { const o = encodePresets.some(p => stars.indexOf(p.name) >= 0) ? ["Favorites"] : []; for (const p of encodePresets) if (o.indexOf(p.group) < 0) o.push(p.group); return o }
    property string encodePreset: Store.value("film/encodePreset", "Fast 1080p30")
    property string encodeGroup: Store.value("film/encodeGroup", "General")
    readonly property var encodeHere: encodePresets.find(p => p.name === encodePreset) || null
    property var encodeP: null              // the settings of that preset
    property string fileName: ""            // "": the name of the sequence
    property string folder: Store.value("film/exportFolder", Os.home + "/Videos")
    property string captions: "none"        // or track, burn
    property real loud: 0                   // LUFS; 0: not changed
    readonly property bool hdr: app.hasSeq && /2100/.test(app.seq.space || "")
    readonly property bool canTrack: encodeP !== null && !R.isFf(encodeP)
    onEncodePresetChanged: Store.setValue("film/encodePreset", encodePreset)
    onEncodeHereChanged: readEncodePreset()
    onEncodeGroupChanged: Store.setValue("film/encodeGroup", encodeGroup)
    onFolderChanged: Store.setValue("film/exportFolder", folder)
    onQuickChanged: { Store.setValue("film/exportWith", quick ? "quick" : "encode"); again.restart() }
    function groupHas(g) { return encodePresets.filter(p => g === "Favorites" ? stars.indexOf(p.name) >= 0 : p.group === g) }
    function readStock() {
        if (!hasEncode || !hb) return;
        Os.run(["HandBrakeCLI", "--help"], (c, out, err) => { const cards = R.cardsIn(out + err); Os.run(["HandBrakeCLI", "--preset-list"], (c, out, err) => { if (page) page.stock = R.presetsIn(out + "\n" + err, cards) }) });
    }
    function readEncodePreset() {
        const h = encodeHere;
        encodeP = null;
        if (!h) return;
        if (h.own) encodeP = mine.find(m => m.name === h.name).p;
        else if (h.kind) encodeP = { xFf: Object.assign({ kind: h.kind }, R.outside[h.kind].d) };
        else Os.run(["HandBrakeCLI", "-Z", h.name, "--preset-export", h.name], (c, out) => { if (page && page.encodePreset === h.name) page.encodeP = R.presetIn(out) });
    }
    function masterParams() { return Object.assign({ range: part }, captions === "burn" ? { burnCaptions: true } : captions === "track" && canTrack ? { captionSidecar: "srt" } : {}, loud < 0 ? { loudnessLufs: loud } : {}) }
    function encode(start) {
        const a = app;
        app.encode({ name: fileName.trim(), start: start, params: masterParams(), then: () => { if (page) page.readQueue(); a.say(start ? "exporting with Encoder" : "rendering for Encoder") } });
    }

    // ── quick export
    // what ffmpeg makes of a ProRes master, since the engine can't
    property var outside: ({})
    readonly property var more: [["H.265", "hevc", "Web & Social", "mp4", "About half the size of H.264, for newer devices"], ["AV1", "av1", "Web & Social", "mp4", "Smallest files, for recent browsers and TVs"], ["AVI, Motion JPEG", "avi", "Broadcast", "avi", "Large files, for older software and devices"]].filter(x => outside[x[1]]).map(x => ({ name: x[0], to: x[1], format: x[1] + "+", formatLabel: x[1] === "avi" ? "AVI" : "MP4", category: x[2], extension: x[3], description: x[4], builtin: true }))
    readonly property var all: Array.from(presets.presets).concat(more)
    readonly property string to: here && here.to ? here.to : ""
    property string quality: Store.value("film/exportQuality", "middle")
    onQualityChanged: Store.setValue("film/exportQuality", quality)
    property string part: "entire"          // or inOut
    readonly property var here: all.find(p => p.name === preset) || null
    readonly property var groups: { const o = []; for (const p of presets.presets) if (o.indexOf(p.category) < 0) o.push(p.category); return o }
    property string group: Store.value("film/presetGroup", "Web & Social")
    readonly property var got: says ? says.settings : null
    readonly property var cut: app.hasSeq && (app.seq["in"] !== null || app.seq.out !== null)
    readonly property var usable: { const s = {}; for (const f of formats) s[f.id] = f.available; return s }
    function params() { return Object.assign({ preset: to.length ? "Apple ProRes 422 HQ" : preset, range: part }, over) }
    function put(o) { over = Object.assign({}, over, o) }
    onPresetChanged: { Store.setValue("film/preset", preset); over = ({}); again.restart() }
    onOverChanged: again.restart()
    onPartChanged: again.restart()
    onToChanged: again.restart()
    readonly property var watched: app.seq
    onWatchedChanged: again.restart()
    function read() {
        if (!app.hasSeq || (quick && !here)) return;
        app.engine.ask("run", { id: "export.resolve", params: quick ? params() : Object.assign({ preset: "Apple ProRes 422 HQ" }, masterParams()) }, (v, e) => { page.wrong = e.length ? app.plain(e) : ""; if (!e.length) page.says = v });
    }
    function readPresets() { app.look("export.presets.list", {}, (v) => { if (page) page.presets = v }) }
    function readQueue() { app.ask("making", {}, (v) => { if (page) page.queue = Array.from(v) }) }
    Timer { id: again; interval: 120; onTriggered: page.read() }
    Timer { interval: 700; repeat: true; triggeredOnStart: true; running: page.app.jobs.length > 0 || page.queue.some(q => q.status === "encoding"); onTriggered: page.readQueue() }
    Component.onCompleted: {
        readStock();
        app.look("export.formats", {}, (v) => { if (page) page.formats = v });
        app.ask("outside", {}, (v) => { if (page) page.outside = v });
        app.look("export.presets.list", {}, (v) => { if (!page) return; presets = v; if (!/^(H\.265|AV1|AVI, Motion JPEG)$/.test(preset) && !v.presets.some(p => p.name === preset)) preset = v.presets.some(p => p.name === "High Quality 1080p HD") ? "High Quality 1080p HD" : v["default"] });
        readQueue();
    }
    // for another editor: [command, name, ending, what for]
    readonly property var others: [["file.exportFcp7Xml", "Final Cut Pro 7 XML", "xml", "Works with most editors, including Premiere and Resolve"], ["file.exportFcpxml", "FCPXML", "fcpxml", "For Final Cut Pro"], ["file.exportOtio", "OpenTimelineIO", "otio", "For Resolve and other tools"], ["file.exportAaf", "AAF", "aaf", "For Avid and Pro Tools"], ["file.exportOmf", "OMF (audio only)", "omf", "For older audio software"], ["file.exportEdl", "EDL", "edl", "Cuts from one video track"], ["file.exportAle", "Avid Log Exchange", "ale", "Media list without the edit"]]
    property var handed: null
    function hand(o, more) {
        app.chooseSave("export for another editor", (app.seq.name || "film").replace(/\//g, "-") + "." + o[2], ["*." + o[2]], (f) => {
            if (f.lastIndexOf(".") <= f.lastIndexOf("/")) f += "." + o[2];
            app.run(o[0], Object.assign({ path: f }, more), (v) => { if (page) page.handed = { path: f, report: Array.from(v && v.report || []) }; page.app.say("saved as " + page.app.fileName(f), "done") });
        });
    }
    function send(later) {
        const ext = here ? here.extension : "mp4";
        app.chooseSave("export video", (app.seq.name || app.doc.title || "film").replace(/\//g, "-") + "." + ext, ["*." + ext], (f) => {
            if (f.lastIndexOf(".") <= f.lastIndexOf("/")) f += "." + ext;
            const said = () => { page.readQueue(); app.say((later ? "queued: " : "exporting ") + app.fileName(f)) };
            if (to.length) { app.ask("outside.export", { to: to, quality: quality, path: f, start: !later, params: params() }, said); return }
            app.run("export.queue.add", Object.assign(params(), { path: f, start: !later, wait: false }), said);
        });
    }
    Txt { visible: !page.app.hasSeq; text: "No sequence is open"; color: Theme.textMuted }
    Choices { visible: page.app.hasSeq && page.hasEncode; columns: 2; model: [{ id: "encode", raw: true, text: "Encoder", tip: "All presets of Encoder and HandBrake", on: !page.quick }, { id: "quick", text: "quick export", tip: "Video Editor's own encoder, also for transparent video", on: page.quick }]; onPicked: (i, m) => page.quick = m.id === "quick" }
    // what is being made
    Part {
        visible: page.queue.length > 0
        icon: "queue"; text: "export queue"
        tools: Row {
            SmallButton { visible: page.queue.some(q => q.status === "queued" || q.status === "ready" || q.status === "encoding"); icon: page.queue.some(q => q.status === "encoding") ? "pause" : "play"; tip: page.queue.some(q => q.status === "encoding") ? "pause queue" : "start queue"; onClicked: page.app.run(page.queue.some(q => q.status === "encoding") ? "export.queue.stop" : "export.queue.start", {}, page.readQueue) }
            SmallButton { icon: "broom"; tip: "clear finished"; onClicked: page.app.run("export.queue.clear", {}, () => page.app.ask("outside.act", { "do": "clear" }, page.readQueue)) }
        }
        Repeater {
            model: page.queue.length
            delegate: Column {
                id: q
                required property int index
                readonly property var it: page.queue[index] || ({ path: "", status: "", progress: 0 })
                readonly property bool going: it.status === "encoding"
                width: parent.width; spacing: Theme.px(4)
                ListRow {
                    icon: ({ done: "check-circle", failed: "warning", cancelled: "x-circle", encoding: "film-reel" })[q.it.status] || "clock"
                    ink: q.it.status === "failed" ? Theme.orange : Theme.textPrimary
                    text: q.it.to === "encode" ? q.it.name : page.app.fileName(q.it.path)
                    note: q.going ? (q.it.to === "encode" ? "Rendering " : "") + Math.round((q.it.progress || 0) * 100) + "%" + (q.it.etaSeconds ? ", " + page.app.clockOf(q.it.etaSeconds * page.app.second) + " left" : "") : q.it.error ? page.app.plain(q.it.error) : q.it.status === "done" ? (q.it.to === "encode" ? "Sent to Encoder" : "Finished") : q.it.status === "cancelled" ? "Stopped" : "Waiting"
                    onClicked: if (q.it.status === "done") Os.detach(q.it.to === "encode" ? ["shade-encode"] : ["shade-files", q.it.path])
                    tools: Row {
                        SmallButton { visible: q.index > 0 && !q.it.outside && !q.going && !/done|failed|cancelled/.test(q.it.status); icon: "arrow-up"; tip: "move up"; onClicked: page.app.run("export.queue.move", { id: q.it.id, by: -1 }, page.readQueue) }
                        SmallButton { visible: q.it.status === "done" && q.it.to !== "encode"; icon: "play"; tip: "play"; onClicked: Os.openUrl("file://" + q.it.path) }
                        SmallButton { visible: q.it.status === "failed" || q.it.status === "cancelled"; icon: "arrow-clockwise"; tip: "retry"; onClicked: q.it.outside ? page.app.ask("outside.act", { "do": "again", id: q.it.id }, page.readQueue) : page.app.run("export.queue.retry", { id: q.it.id, start: true }, page.readQueue) }
                        SmallButton { icon: "x"; tip: q.going ? "stop" : "remove from queue"; onClicked: q.it.outside ? page.app.ask("outside.act", { "do": q.going || /queued|ready/.test(q.it.status) ? "stop" : "forget", id: q.it.id }, page.readQueue) : page.app.run(q.going ? "export.queue.cancel" : "export.queue.remove", { id: q.it.id }, page.readQueue) }
                    }
                }
                Meter { visible: q.going; width: parent.width; frac: q.it.progress || 0 }
            }
        }
    }
    Column {
        visible: page.app.hasSeq && !page.quick
        width: parent.width; spacing: Theme.s3
        Column {
            visible: !page.hb
            width: parent.width; spacing: Theme.s2
            Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; text: "Encoder needs HandBrake, which isn't installed. You can install it there, or use quick export." }
            Button { width: parent.width; icon: "download-simple"; text: "open Encoder"; onClicked: Os.detach(["shade-encode"]) }
        }
        Part {
            visible: page.hb
            icon: "file-video"; text: "preset"
            Drop { width: parent.width; anchors.verticalCenter: undefined; options: page.encodeGroups; current: page.encodeGroup; onPicked: (i, v) => { page.encodeGroup = v; const l = page.groupHas(v); if (l.length && !l.some(p => p.name === page.encodePreset)) page.encodePreset = l[0].name } }
            Drop { width: parent.width; anchors.verticalCenter: undefined; options: page.groupHas(page.encodeGroup).map(p => p.name); current: page.encodePreset; onPicked: (i, v) => page.encodePreset = v }
            Txt { width: parent.width; wrapMode: Text.Wrap; font.pixelSize: Theme.fsSmall; text: page.encodeP ? R.says(page.encodeP) : ""; visible: text.length > 0 }
            Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: page.encodeHere && !page.encodeHere.own ? page.encodeHere.note : ""; visible: text.length > 0 }
            Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.orange; font.pixelSize: Theme.fsSmall; visible: page.hdr && page.encodeP !== null && !/10bit|12bit|prores|dnx|ffv1/.test(page.encodeP.VideoEncoder || ""); text: "This preset can't keep HDR. Choose a 10-bit H.265 or AV1 preset." }
        }
        Part {
            visible: page.hb
            icon: "scissors"; text: "range"
            Choices { columns: 2; model: [{ id: "entire", text: "entire sequence", on: page.part === "entire" }, { id: "inOut", text: "in to out", enabled: !!page.cut, on: page.part === "inOut" }]; onPicked: (i, m) => page.part = m.id }
        }
        Part {
            visible: page.hb
            icon: "folder"; text: "save to"
            Field { width: parent.width; placeholder: page.app.hasSeq ? page.app.filmName(page.app.seq) : ""; text: page.fileName; onTextChanged: page.fileName = text }
            ListRow { boxed: true; icon: "folder"; text: page.folder.indexOf(Os.home) === 0 ? "~" + page.folder.slice(Os.home.length) : page.folder; tip: "change folder"; onClicked: page.app.choose("folder", ["--title", "export folder"], (l) => page.folder = l[0]) }
        }
        Part {
            visible: page.hb
            icon: "sliders-horizontal"; text: "captions and loudness"; fold: true; key: "film/encodeMore"
            Txt { visible: page.app.hasSeq && page.app.seq.captions.length > 0; text: "Captions"; font.pixelSize: Theme.fsSmall }
            Choices { visible: page.app.hasSeq && page.app.seq.captions.length > 0; columns: 3; model: [{ id: "none", text: "none" }, { id: "track", text: "subtitles", enabled: page.canTrack, tip: "A subtitle track that can be turned off" }, { id: "burn", text: "burn in", tip: "Always visible, part of the picture" }].map(m => Object.assign(m, { on: (page.captions === "track" && !page.canTrack ? "none" : page.captions) === m.id })); onPicked: (i, m) => page.captions = m.id }
            SwitchLine { name: "normalize loudness"; on: page.loud < 0; onToggled: (v) => page.loud = v ? -14 : 0 }
            SlideLine { visible: page.loud < 0; name: "target loudness"; from: -31; to: -8; step: 0.5; resetTo: -14; value: page.loud < 0 ? page.loud : -14; format: (v) => v.toFixed(1) + " LUFS"; onDone: (v) => page.loud = v }
        }
        Column {
            visible: page.hb
            width: parent.width; spacing: Theme.s2
            Rectangle { width: parent.width; height: 1; color: Theme.line }
            Txt { width: parent.width; wrapMode: Text.Wrap; color: page.wrong.length ? Theme.orange : Theme.textMuted; font.pixelSize: Theme.fsSmall; text: page.wrong.length ? page.wrong : page.says ? page.app.clockOf(page.says.range.duration) + (page.says.summary.estimated_size ? "   ·   needs " + page.says.summary.estimated_size + " of temporary space" : "") : "" }
            Button { width: parent.width; kind: "primary"; icon: "export"; text: "export"; enabled: page.says !== null && !page.wrong.length && page.encodeP !== null; onClicked: page.encode(true) }
            Button { width: parent.width; icon: "sliders-horizontal"; text: "edit settings in Encoder"; tip: "renders the film and adds it to the queue without starting it"; enabled: page.says !== null && !page.wrong.length; onClicked: page.encode(false) }
        }
    }
    Column {
        visible: page.app.hasSeq && page.quick
        width: parent.width; spacing: Theme.s3
        Part {
            icon: "export"; text: "format"
            Choices { columns: 3; tall: true; model: page.groups.concat(page.presets.presets.some(p => p.favorite) ? ["*"] : []).map(g => ({ id: g, raw: true, text: ({ "*": "favorites", "Match Source": "match source", "Web & Social": "web", Broadcast: "broadcast", "Image Sequence": "images", "Animated GIF": "GIF", "Audio Only": "audio" })[g] || g, icon: ({ "*": "star", "Match Source": "equals", "Web & Social": "globe", Broadcast: "film-reel", "Image Sequence": "images", "Animated GIF": "gif", "Audio Only": "music-notes" })[g] || "file", on: page.group === g })); onPicked: (i, m) => { page.group = m.id; Store.setValue("film/presetGroup", m.id); const f = page.presets.presets.find(p => p.category === m.id); if (f && (!page.here || page.here.category !== m.id)) page.preset = f.name } }
            Repeater {
                model: page.group === "*" ? page.presets.presets.filter(p => p.favorite) : page.all.filter(p => p.category === page.group)
                delegate: ListRow {
                    id: pr
                    required property var modelData
                    readonly property bool can: page.usable[modelData.format] !== false
                    icon: page.preset === modelData.name ? "check-circle" : "circle"
                    text: page.app.us(modelData.name).replace(/^Match Source – Adaptive /, "").replace(/ (Bitrate|Sequence)$/, "")
                    sub: modelData.formatLabel; on: page.preset === modelData.name
                    tip: can ? page.app.us(modelData.description || "") : "No encoder available on this computer"
                    opacity: can ? 1 : 0.45
                    onClicked: if (can) page.preset = modelData.name
                    tools: Row { SmallButton { visible: !pr.modelData.to; icon: "star"; on: pr.modelData.favorite === true; tip: pr.modelData.favorite ? "remove from favorites" : "add to favorites"; onClicked: page.app.run("export.presets.favorite", { name: pr.modelData.name, favorite: !pr.modelData.favorite }, page.readPresets) } SmallButton { visible: pr.modelData.builtin === false; icon: "trash"; tip: "delete"; onClicked: page.app.run("export.presets.delete", { name: pr.modelData.name }, () => page.app.look("export.presets.list", {}, (v) => page.presets = v)) } }
                }
            }
        }
        Part {
            visible: page.to.length > 0
            icon: "gauge"; text: "quality"
            Choices { columns: 3; model: [["small", "smaller file"], ["middle", "balanced"], ["best", "best quality"]].map(x => ({ id: x[0], text: x[1], on: page.quality === x[0] })); onPicked: (i, m) => page.quality = m.id }
            Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "Exports in two steps" + (page.says && page.says.summary ? ", using " + page.says.summary.estimated_size + " of temporary space" : "") }
        }
        Part {
            icon: "scissors"; text: "range"
            Choices { columns: 2; model: [{ id: "entire", text: "entire sequence", on: page.part === "entire" }, { id: "inOut", text: "in to out", enabled: !!page.cut, on: page.part === "inOut" }]; onPicked: (i, m) => page.part = m.id }
        }
        Part {
            icon: "sliders-horizontal"; text: "advanced settings"; fold: true; key: "film/export"
            readonly property bool pic: page.here !== null && page.here.category !== "Audio Only"
            Item {
                visible: parent.parent.pic; width: parent.width; height: Theme.px(28)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Size"; font.pixelSize: Theme.fsSmall }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(4)
                    readonly property var o: page.says ? page.says.output : ({ width: 0, height: 0 })
                    NumBox { width: Theme.px(96); name: "width"; value: String(parent.o.width || ""); onTyped: (n) => page.put({ width: Math.round(n / 2) * 2, height: Math.round(n * parent.o.height / Math.max(1, parent.o.width) / 2) * 2 }) } Txt { anchors.verticalCenter: parent.verticalCenter; text: "×"; color: Theme.textMuted } NumBox { width: Theme.px(96); name: "height"; value: String(parent.o.height || ""); onTyped: (n) => page.put({ height: Math.round(n / 2) * 2, width: Math.round(n * parent.o.width / Math.max(1, parent.o.height) / 2) * 2 }) } }
            }
            Item { visible: parent.parent.pic; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Frame rate"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(120); implicitHeight: Theme.px(26); options: ["12", "15", "23.976", "24", "25", "29.97", "30", "50", "59.94", "60"]; current: page.says ? String(page.says.output.fps) : ""; onPicked: (i, v) => page.put({ fps: Number(v) }) } }
            SlideLine { visible: page.got !== null && page.got.format === "h264"; name: "Mbit/s"; from: 1; to: 100; resetTo: NaN; value: page.says && page.says.output.targetKbps ? page.says.output.targetKbps / 1000 : 20; format: (v) => v < 10 ? v.toFixed(1) : Math.round(v) + ""; onDone: (v) => page.put({ bitrateKbps: Math.round(v * 1000) }) }
            SwitchLine { name: "include audio"; visible: parent.parent.pic; on: page.got ? page.got.includeAudio !== false : true; onToggled: (v) => page.put({ audio: v }) }
            SwitchLine { name: "burn in captions"; visible: page.app.hasSeq && page.app.seq.captions.length > 0; on: page.got ? page.got.burnCaptions === true : false; onToggled: (v) => page.put({ burnCaptions: v }) }
            Item { visible: page.app.hasSeq && page.app.seq.captions.length > 0; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Caption file"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(120); implicitHeight: Theme.px(26); options: ["none", "srt", "vtt", "scc", "ttml"].map(x => ({ text: x === "none" ? "None" : x.toUpperCase(), value: x })); current: page.got && page.got.captionSidecar ? page.got.captionSidecar.toUpperCase() : "None"; onPicked: (i, v) => page.put({ captionSidecar: v }) } }
            SwitchLine { name: "normalize loudness"; on: page.got ? page.got.effects.loudness.enabled === true : false; onToggled: (v) => page.put(v ? { loudnessLufs: -14 } : { settings: { effects: { loudness: { enabled: false } } }, loudnessLufs: undefined }) }
            SlideLine { visible: page.got !== null && page.got.effects.loudness.enabled === true; name: "target loudness"; from: -31; to: -8; step: 0.5; resetTo: -14; value: page.got ? page.got.effects.loudness.target_lufs : -14; format: (v) => v.toFixed(1) + " LUFS"; onDone: (v) => page.put({ loudnessLufs: v }) }
            SwitchLine { visible: page.here !== null && /4444|PNG|EXR|TIFF/i.test(page.here.name); name: "transparent background"; on: page.got ? page.got.alpha === true : false; onToggled: (v) => page.put({ alpha: v }) }
            ListRow { icon: "download-simple"; text: "Import presets…"; onClicked: page.app.chooseOne("export presets", "import", "Presets", ["*.json", "*.fcpreset", "*"], (f) => page.app.run("export.presets.import", { path: f }, page.readPresets)) }
            ListRow { visible: page.presets.presets.some(p => p.builtin === false); icon: "export"; text: "Export presets…"; onClicked: page.app.chooseSave("export presets to a file", "exports.json", ["*.json"], (f) => page.app.run("export.presets.export", { path: f }, () => page.app.say("saved", "done"))) }
            ListRow { visible: !page.to.length; icon: "floppy-disk"; text: "Save as preset…"; onClicked: page.app.rename("My export", (n) => page.app.run("export.presets.save", Object.assign({}, page.over, { name: n, from: page.preset, category: page.group }), () => page.app.look("export.presets.list", {}, (v) => { page.presets = v; page.preset = n }))) }
        }
        Column {
            width: parent.width; spacing: Theme.s2
            Rectangle { width: parent.width; height: 1; color: Theme.line }
            Txt { width: parent.width; wrapMode: Text.Wrap; color: page.wrong.length ? Theme.orange : Theme.textMuted; font.pixelSize: Theme.fsSmall
                text: page.wrong.length ? page.wrong : page.says ? (page.says.output.width && page.here && page.here.category !== "Audio Only" ? page.says.output.width + " × " + page.says.output.height + ", " + page.says.output.fps + " fps   ·   " : "") + page.app.clockOf(page.says.range.duration) + (page.says.summary.estimated_size && !page.to.length ? "   ·   about " + page.says.summary.estimated_size : "") : "" }
            Button { width: parent.width; kind: "primary"; icon: "export"; text: "export…"; enabled: page.says !== null && !page.wrong.length; onClicked: page.send() }
            Button { width: parent.width; icon: "queue"; text: "add to queue…"; tip: "export later"; enabled: page.says !== null && !page.wrong.length; onClicked: page.send(true) }
        }
    }
    Column {
        visible: page.app.hasSeq
        width: parent.width; spacing: Theme.s3
        Part {
            icon: "swap"; text: "export for other editors"; fold: true; key: "film/others"
            Repeater {
                model: page.others
                delegate: ListRow {
                    id: ot
                    required property var modelData
                    icon: "file"; text: modelData[1]; sub: "." + modelData[2]; tip: modelData[3]
                    onClicked: page.hand(modelData, {})
                    tools: SmallButton { visible: /Aaf|Omf/.test(ot.modelData[0]); icon: "sliders-horizontal"; tip: "audio options"; onClicked: page.app.fill(ot.modelData[0]) }
                }
            }
            // what the other one won't know of
            Column {
                visible: page.handed !== null
                width: parent.width; spacing: Theme.px(4)
                ListRow { icon: "check-circle"; text: page.handed ? page.app.fileName(page.handed.path) : ""; tip: "show it in files"; onClicked: Os.detach(["shade-files", page.handed.path]) }
                Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: page.handed && page.handed.report.length ? "Changed or left out:" : "Everything was exported" }
                Repeater { model: page.handed ? page.handed.report : []; delegate: Txt { required property var modelData; x: Theme.s2; width: parent.width - x; wrapMode: Text.Wrap; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; text: "· " + page.app.us(modelData) } }
            }
        }
    }
}
