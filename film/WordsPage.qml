import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// What is said, as text: choosing words chooses that part of the film, deleting them cuts it. And
// the captions, line by line.
Item {
    id: p
    required property var app
    property bool captions: Store.flag("film/captions", false)
    onCaptionsChanged: { Store.setValue("film/captions", captions); read() }
    property var said: ({ words: [], paragraphs: [], speakers: [], items: [] })
    property var models: ({ models: [], "default": "" })
    property var tracks: []
    property int from: -1
    property int to: -1
    property string words
    property int track: 0
    readonly property var lines: tracks.length ? Array.from((tracks[Math.min(track, tracks.length - 1)] || { captions: [] }).captions) : []
    readonly property var style: tracks.length ? tracks[Math.min(track, tracks.length - 1)].style : null
    readonly property bool installed: Array.from(models.models).some(m => m.installed)
    readonly property bool busy: app.jobs.some(j => /transcri|speech|model/i.test((j.kind || "") + (j.label || "")))
    onBusyChanged: if (!busy) read()
    function read() {
        app.look("transcript.models", {}, (v) => { if (p) p.models = v });
        app.look(captions ? "captions.list" : "transcript.inspect", {}, (v) => { if (p.captions) p.tracks = v.tracks || []; else { p.said = v; p.from = p.to = -1 } });
    }
    Connections { target: p.app; function onSeqChanged() { again.restart() } }
    Timer { id: again; interval: 120; onTriggered: p.read() }
    Component.onCompleted: read()
    readonly property int first: Math.min(from, to)
    readonly property int last: Math.max(from, to)
    readonly property int spoken: {
        const w = said.words, t = app.now;
        let a = 0, b = w.length - 1;
        while (a <= b) { const m = (a + b) >> 1; if (w[m].start > t) b = m - 1; else if (w[m].end <= t) a = m + 1; else return m }
        return -1;
    }
    Seg {
        id: seg
        x: Theme.px(2); width: parent.width - Theme.s2
        fill: true; implicitHeight: Theme.controlSm
        model: [{ text: "transcript" }, { text: "captions" }]
        onActivated: (i) => p.captions = i === 1
        Binding { target: seg; property: "currentIndex"; value: p.captions ? 1 : 0 }
    }

    // ── the transcript
    Item {
        visible: !p.captions
        anchors.fill: parent; anchors.topMargin: seg.height + Theme.s2
        Column {
            visible: !p.said.words.length
            anchors.centerIn: parent
            width: parent.width - Theme.px(48)
            spacing: Theme.s3
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "chat-circle-text"; size: Theme.px(30); color: Theme.textFaint }
            Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textMuted; text: p.busy ? "Transcribing…" : "Transcribe the sequence, then edit it by its text" }
            Button { visible: !p.busy && p.app.hasSeq; anchors.horizontalCenter: parent.horizontalCenter; icon: "microphone"; text: p.installed ? "transcribe" : "download speech recognition"; tip: p.installed ? "runs on this computer and sends nothing" : "about 145 MB, runs on this computer"; onClicked: p.installed ? p.app.run("sequence.transcribe", { wait: false }) : p.app.run("transcript.downloadModel", { wait: false }, () => p.app.say("downloading speech recognition…")) }
        }
        Row {
            id: acts
            visible: p.said.words.length > 0
            x: Theme.px(2); width: parent.width - Theme.s2
            spacing: Theme.px(4)
            Field { width: parent.width - 2 * Theme.controlSm - 2 * parent.spacing; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search transcript"; onTextChanged: p.words = text; onAccepted: { const q = p.words.toLowerCase(), n = Array.from(p.said.words).findIndex((w, i) => i > p.from && w.text.toLowerCase().indexOf(q) >= 0); if (n >= 0) { p.from = p.to = n; p.app.seek(p.said.words[n].start) } } onEscaped: { text = ""; p.app.back(true) } }
            IconButton { compact: true; icon: "subtitles"; tip: "create captions"; onClicked: p.app.run("transcript.createCaptions", {}, () => p.captions = true) }
            IconButton {
                id: more
                compact: true; icon: "dots-three"; tip: "more"
                onClicked: p.app.menuAt(more, 0, height + Theme.px(4), [
                    { text: "remove pauses", icon: "scissors", run: () => p.app.run("transcript.removePauses", {}, (v) => p.app.say("pauses removed", "done")) },
                    { text: "remove filler words", icon: "scissors", run: () => p.app.run("transcript.removeFillers", {}, () => p.app.say("filler words removed", "done")) }, null,
                    { text: "search all clips…", icon: "magnifying-glass", run: () => p.app.rename(p.words, (q) => p.app.look("transcript.search", { query: q, scope: "project" }, (v) => { const l = Array.from(v.matches || v.results || []).slice(0, 20); if (!l.length) { p.app.say("no matches"); return } p.app.menuAt(more, 0, more.height + Theme.px(4), l.map(m => ({ text: (m.context || m.text || q) + "   " + (m.name || m.itemName || ""), raw: true, icon: "chat-circle-text", run: () => p.app.look("transcript.openSearchResult", { item: m.item, from: m.from, to: m.to }) }))) })) },
                    { text: "transcribe in another language…", icon: "globe", run: () => p.app.fill("sequence.transcribe") },
                    { text: "transcribe again", icon: "arrow-clockwise", run: () => p.app.run("sequence.transcribe", { wait: false }) },
                    { text: "rename speakers…", icon: "users", run: () => p.app.fill("transcript.renameSpeaker") },
                    { text: "speech model…", icon: "gear-six", run: () => Qt.callLater(() => p.app.menuAt(more, 0, more.height + Theme.px(4), Array.from(p.models.models).map(m => ({ text: m.name + (m.installed ? "" : "  " + Math.round(m.size / 1e6) + " MB"), raw: true, icon: m.installed ? "trash" : "download-simple", run: () => m.installed ? p.app.askFirst("Remove " + m.name + "?", "You can download it again later.", [{ text: "remove", kind: "danger", run: () => p.app.look("transcript.removeModel", { model: m.id }, p.read) }]) : p.app.run("transcript.downloadModel", { model: m.id, wait: false }) })))) },
                    { text: "delete transcript", icon: "trash", run: () => p.app.run("transcript.delete", { items: Array.from(p.said.items || []).map(i => typeof i === "object" ? i.item || i.id : i) }, p.read) },
                    { text: "export transcript…", icon: "file-text", run: () => p.app.chooseSave("export transcript", p.app.doc.title + ".txt", ["*.txt", "*.docx"], (f) => p.app.run("transcript.export", { path: f }, () => p.app.say("saved as " + p.app.fileName(f), "done"))) }])
            }
        }
        ListView {
            id: text
            visible: p.said.words.length > 0
            anchors.fill: parent; anchors.topMargin: acts.height + Theme.s2; anchors.bottomMargin: cut.visible ? cut.height + Theme.s2 : 0
            clip: true
            spacing: Theme.s3
            model: p.said.paragraphs
            boundsBehavior: Flickable.StopAtBounds
            SmoothScroll { flickable: text }
            C.ScrollBar.vertical: Scroll {}
            delegate: Column {
                id: para
                required property var modelData
                readonly property int a: modelData.from !== undefined ? modelData.from : modelData.first || 0
                readonly property int b: modelData.to !== undefined ? modelData.to : modelData.last || 0
                width: text.width - Theme.s3
                spacing: Theme.px(3)
                Txt { x: Theme.px(6); text: (para.modelData.speaker && para.modelData.speaker.length ? para.modelData.speaker + "  " : "") + p.app.clockOf(p.said.words[para.a] ? p.said.words[para.a].start : 0); color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                Flow {
                    x: Theme.px(4); width: parent.width - x
                    Repeater {
                        model: Math.max(0, para.b - para.a + 1)
                        delegate: Rectangle {
                            id: word
                            required property int index
                            readonly property int n: para.a + index
                            readonly property var w: p.said.words[n] || ({ text: "" })
                            readonly property bool on: p.from >= 0 && n >= p.first && n <= p.last
                            width: wt.width + Theme.px(5); height: wt.height + Theme.px(4)
                            color: on ? Theme.soft(Theme.primary, 0.3) : n === p.spoken ? Theme.selBg : wm.containsMouse ? Theme.inner : "transparent"
                            Txt { id: wt; anchors.centerIn: parent; text: word.w.text; textFormat: Text.PlainText; color: p.words.length && word.w.text.toLowerCase().indexOf(p.words.toLowerCase()) >= 0 ? Theme.primary : n === p.spoken ? Theme.textPrimary : Theme.textBody }
                            MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.IBeamCursor; onClicked: (m) => { if (m.modifiers & Qt.ShiftModifier && p.from >= 0) p.to = word.n; else { p.from = p.to = word.n; p.app.seek(word.w.start) } p.app.back(true) } }
                        }
                    }
                }
            }
        }
        Row {
            id: cut
            visible: p.from >= 0
            anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.s2
            Button { compact: true; icon: "scissors"; text: "extract"; tip: "delete the selection and close the gap"; onClicked: p.app.run("transcript.extract", { from: p.first, to: p.last }) }
            Button { compact: true; icon: "minus"; text: "lift"; onClicked: p.app.run("transcript.lift", { from: p.first, to: p.last }) }
            Button { compact: true; icon: "selection"; text: "set in and out"; tip: "set in and out points around the selection"; onClicked: p.app.run("transcript.select", { from: p.first, to: p.last }) }
        }
    }

    // ── the captions
    Item {
        visible: p.captions
        anchors.fill: parent; anchors.topMargin: seg.height + Theme.s2
        Row {
            id: caps
            x: Theme.px(2); width: parent.width - Theme.s2
            spacing: Theme.px(4)
            Drop { width: parent.width - 3 * Theme.controlSm - 3 * parent.spacing; implicitHeight: Theme.controlSm; enabled: p.tracks.length > 0; options: p.tracks.map((t, i) => ({ text: t.label + "  " + t.name, value: i })); current: p.tracks.length ? (p.tracks[Math.min(p.track, p.tracks.length - 1)].label + "  " + p.tracks[Math.min(p.track, p.tracks.length - 1)].name) : ""; placeholder: "No captions yet"; onPicked: (i) => p.track = i }
            IconButton { compact: true; icon: "plus"; tip: p.app.tipOf("add caption at playhead", "captions.add"); onClicked: p.tracks.length ? p.app.run("captions.add", { track: p.tracks[Math.min(p.track, p.tracks.length - 1)].id, text: "" }) : p.app.run("captions.newTrack", { format: "Subtitle" }, () => p.app.run("captions.add", {})) }
            IconButton { compact: true; icon: "text-aa"; enabled: p.style !== null; checked: look.shown; tip: "caption style"; onClicked: look.shown = !look.shown }
            IconButton {
                id: capMore
                compact: true; icon: "dots-three"; tip: "more"
                readonly property var t: p.tracks.length ? p.tracks[Math.min(p.track, p.tracks.length - 1)] : null
                onClicked: p.app.menuAt(capMore, 0, height + Theme.px(4), [
                    { text: "import captions…", icon: "download-simple", run: () => p.app.chooseOne("captions", "import", "Captions", ["*.srt", "*.vtt", "*.ass", "*.scc", "*.mcc", "*.stl", "*.ttml", "*.dfxp"], (f) => p.app.run("captions.import", { path: f })) },
                    { text: "export captions…", icon: "export", enabled: t !== null, run: () => p.app.chooseSave("export captions", p.app.doc.title + ".srt", ["*.srt", "*.vtt", "*.scc", "*.stl", "*.ttml"], (f) => p.app.run("captions.export", { path: f, track: t.id }, () => p.app.say("saved as " + p.app.fileName(f), "done"))) },
                    null,
                    { text: "add caption track…", icon: "plus", run: () => p.app.fill("captions.newTrack") },
                    { text: t && t.enabled ? "hide track" : "show track", icon: t && t.enabled ? "eye-slash" : "eye", enabled: t !== null, run: () => p.app.run("captions.setTrack", { track: t.id, enabled: !t.enabled }) },
                    { text: "show only this track", icon: "eye", enabled: t !== null, run: () => p.app.run("captions.showActiveOnly", { track: t.id }) },
                    { text: "show all tracks", icon: "eye", enabled: t !== null, run: () => p.app.run("captions.showAll") }, null,
                    { text: "copy style", icon: "=copystyle", enabled: t !== null, run: () => p.app.run("captions.copyStyle", { track: t.id }) },
                    { text: "paste style", icon: "=pastestyle", enabled: t !== null, run: () => p.app.run("captions.pasteStyle", { track: t.id }) },
                    { text: "restore captions from source clips", icon: "arrow-counter-clockwise", run: () => p.app.run("clip.restoreCaptionsFromSource") }, null,
                    { text: "convert selected to titles", icon: "text-t", enabled: p.app.sel.captions.length > 0, run: () => p.app.run("graphics.upgradeCaption") },
                    { text: "delete track", icon: "trash", enabled: t !== null, run: () => p.app.run("captions.deleteTrack", { track: t.id }) }])
            }
        }
        Column {
            id: look
            property bool shown: false
            readonly property var s: p.style || ({ size: 54, margin: 0.08, color: "#ffffffff", backgroundColor: "#000000bf", background: true, align: "center", anchor: "bottom", outline: 0, font: "Inter" })
            property var sets: []
            property string set: ""
            property bool fonts: false
            function readSets() { p.app.look("captions.stylePreset.list", {}, (v) => { if (p) look.sets = Array.from(v.presets).map(x => typeof x === "string" ? x : x.name) }) }
            onShownChanged: if (shown) readSets()
            readonly property int t: p.tracks.length ? p.tracks[Math.min(p.track, p.tracks.length - 1)].id : 0
            function put(o) { p.app.run("captions.setStyle", Object.assign({ track: t }, o)) }
            visible: shown && p.style !== null
            anchors.top: caps.bottom; anchors.topMargin: Theme.s2
            x: Theme.px(6); width: parent.width - Theme.px(18)
            spacing: Theme.px(5)
            Row {
                width: parent.width; spacing: Theme.px(4)
                Drop { width: parent.width - 2 * Theme.px(26) - 2 * parent.spacing; implicitHeight: Theme.px(26); placeholder: look.sets.length ? "Saved style" : "No saved styles"; enabled: look.sets.length > 0; options: look.sets; current: look.set; onPicked: (i, v) => { look.set = typeof v === "string" ? v : look.sets[i]; p.app.run("captions.stylePreset.apply", { name: look.set, track: look.t }) } }
                SmallButton { icon: "floppy-disk"; tip: "save style"; onClicked: p.app.rename("My captions", (n) => p.app.run("captions.stylePreset.save", { name: n, track: look.t }, () => { look.set = n; look.readSets() })) }
                SmallButton { icon: "trash"; tip: "delete saved style"; enabled: look.set.length > 0; onClicked: p.app.run("captions.stylePreset.delete", { name: look.set }, () => { look.set = ""; look.readSets() }) }
            }
            Item { width: parent.width; height: Theme.px(28); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Font"; font.pixelSize: Theme.fsSmall } SmallButton { id: fo; anchors.right: parent.right; icon: look.fonts ? "caret-up" : "caret-down"; tip: "choose font"; onClicked: look.fonts = !look.fonts } Txt { anchors.right: fo.left; anchors.rightMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; text: look.s.font; font.family: look.s.font } }
            Loader { active: look.fonts; visible: active; width: parent.width; sourceComponent: FontField { app: p.app; current: look.s.font; rows: 4; onUse: (f) => look.put({ font: f }) } }
            SlideLine { name: "size"; from: 16; to: 160; resetTo: 54; value: look.s.size; format: (v) => Math.round(v) + " px"; onDone: (v) => look.put({ size: v }) }
            SlideLine { name: "margin"; nameW: Theme.px(92); from: 0; to: 0.45; step: 0.01; resetTo: 0.08; value: look.s.margin; format: (v) => Math.round(v * 100) + "%"; parse: (n) => n.length ? n[0] / 100 : NaN; onDone: (v) => look.put({ margin: v }) }
            SlideLine { name: "outline"; from: 0; to: 12; step: 0.5; resetTo: 0; value: look.s.outline; format: (v) => v.toFixed(1); onDone: (v) => look.put({ outline: v }) }
            ColorLine { app: p.app; name: "text color"; current: String(look.s.color).slice(0, 7); onPicked: (v, last) => { if (last) look.put({ color: v }) } }
            SwitchLine { name: "background"; on: look.s.background === true; onToggled: (v) => look.put({ background: v }) }
            ColorLine { visible: look.s.background === true; app: p.app; name: "background color"; current: String(look.s.backgroundColor).slice(0, 7); onPicked: (v, last) => { if (last) look.put({ backgroundColor: v + (String(look.s.backgroundColor).slice(7, 9) || "bf") }) } }
            Choices { columns: 3; model: [["left", "text-align-left"], ["center", "text-align-center"], ["right", "text-align-right"]].map(x => ({ icon: x[1], tip: x[0], id: x[0], on: look.s.align === x[0] })); onPicked: (i, m) => look.put({ align: m.id }) }
            Choices { columns: 3; model: [["top", "align-top"], ["middle", "align-center-vertical"], ["bottom", "align-bottom"]].map(x => ({ icon: x[1], tip: x[0], id: x[0], on: look.s.anchor === x[0] })); onPicked: (i, m) => look.put({ anchor: m.id }) }
        }
        ListView {
            id: list
            anchors.top: look.visible ? look.bottom : caps.bottom; anchors.topMargin: Theme.s2; anchors.bottom: parent.bottom
            width: parent.width - Theme.s2
            clip: true
            spacing: Theme.px(2)
            model: p.lines.length
            boundsBehavior: Flickable.StopAtBounds
            SmoothScroll { flickable: list }
            C.ScrollBar.vertical: Scroll {}
            delegate: Rectangle {
                id: cap
                required property int index
                readonly property var k: p.lines[index] || ({ id: 0, text: "", start: 0, end: 0 })
                readonly property bool on: Array.from(p.app.sel.captions).indexOf(k.id) >= 0
                readonly property bool now: p.app.now >= k.start && p.app.now < k.end
                width: list.width; height: edit.height + Theme.px(36)
                radius: Theme.rControl
                color: on ? Theme.selBg : cma.containsMouse ? Theme.inner : "transparent"
                MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; onClicked: { p.app.run("captions.goTo", { caption: cap.k.id }); p.app.run("captions.select", { captions: [cap.k.id] }) } }
                Row {
                    x: Theme.s2; y: Theme.px(2); spacing: Theme.px(2)
                    Repeater { model: ["start", "end"]; delegate: ValueBox { required property var modelData; name: modelData; size: Theme.fsCaption; text: p.app.tc(cap.k[modelData]); onTyped: (n, t) => { const v = p.app.readTime(t, cap.k[modelData]); if (v >= 0) p.app.run("captions.setTimes", { caption: cap.k.id, [modelData + "Time"]: v }) } } }
                    Txt { visible: !!cap.k.speaker; anchors.verticalCenter: parent.verticalCenter; text: cap.k.speaker || ""; color: cap.now ? Theme.primary : Theme.textFaint; font.pixelSize: Theme.fsCaption }
                }
                TextEdit {
                    id: edit
                    x: Theme.s2; y: Theme.px(29); width: parent.width - 2 * x
                    text: cap.k.text
                    wrapMode: TextEdit.Wrap
                    color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
                    font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody
                    function keep() { if (text !== cap.k.text) p.app.run("captions.setText", { caption: cap.k.id, text: text }) }
                    onActiveFocusChanged: { if (activeFocus) p.app.run("captions.select", { captions: [cap.k.id] }); else keep() }
                    Keys.onEscapePressed: { text = cap.k.text; p.app.back(true) }
                    Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ShiftModifier) e.accepted = false; else { keep(); p.app.back(true) } }
                }
                Txt { visible: !edit.text.length && !edit.activeFocus; x: Theme.s2; y: edit.y; text: "Enter caption text"; color: Theme.textFaint }
                Row {
                    visible: cma.containsMouse || cap.on
                    anchors.right: parent.right; anchors.rightMargin: Theme.px(4); y: 0
                    SmallButton { icon: "split-horizontal"; tip: "split at playhead"; enabled: cap.now; onClicked: p.app.run("captions.split", { caption: cap.k.id }) }
                    SmallButton { icon: "arrows-merge"; tip: "merge with next"; enabled: cap.index < p.lines.length - 1; onClicked: p.app.run("captions.merge", { captions: [cap.k.id, p.lines[cap.index + 1].id] }) }
                    SmallButton { icon: "trash"; tip: "delete"; onClicked: p.app.run("captions.delete", { captions: [cap.k.id] }) }
                }
            }
        }
        Txt { visible: !p.lines.length; anchors.centerIn: list; width: parent.width - Theme.px(48); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "No captions yet. Add one at the playhead, import a file, or create them from the transcript"; color: Theme.textMuted }
    }
}
