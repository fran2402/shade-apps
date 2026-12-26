import QtQuick
import Shade
import ShadeOffice

// What concerns the project as a whole: its files and where they are, taking all of it somewhere
// else, the copies kept of it, the room it takes, what went wrong.
Popup {
    id: c
    required property var app
    property string part: "film"
    property var files: []
    property var small: ({ enabled: false, action: "createProxies", preset: "" })
    property var sizes: []
    property var kept: ({ dir: "", files: [] })
    property var cache: ({ bytes: 0, files: 0, location: "" })
    property var disks: ({})
    property var log: ({ counts: ({}), entries: [] })
    property var fonts: []
    property var general: ({})
    property var gather: ({ mode: "collect", excludeUnused: true, handles: 30, preset: "prores_lt", includeProxies: false, includePreviews: false })
    property var would: null
    property bool working: false
    readonly property var items: Array.from(app.bins).filter(i => !i.bin)
    readonly property var lost: files.filter(f => /missing|offline/.test(f.status))
    readonly property var nav: [["film", "film-slate", "Project"], ["files", "film-strip", "Media"], ["gather", "archive", "Collect files"], ["copies", "clock-counter-clockwise", "Auto-saves"], ["storage", "hard-drives", "Storage"], ["log", "list-bullets", "Event log"]]
    function start(at) { if (at.length) part = at; read(); open() }
    function read() {
        const a = app, get = (id, k, p) => a.look(id, p || {}, (v) => { if (c) c[k] = v });
        a.look("media.status", {}, (v) => { if (c) c.files = Array.from(v).filter(f => f.status !== "generated") });
        get("project.ingestSettings", "small"); get("media.proxyPresets", "sizes"); get("mediaCache.info", "cache");
        get("file.listAutoSaves", "kept"); get("file.projectSettings.scratchDisks", "disks"); get("events.list", "log"); get("graphics.fonts.used", "fonts"); get("file.projectSettings.general", "general");
    }
    function bytes(n) { const u = ["bytes", "KB", "MB", "GB", "TB"]; let i = 0; while (n >= 1000 && i < 4) { n /= 1000; i++ } return (i ? n.toFixed(n < 10 ? 1 : 0) : n) + " " + u[i] }
    function go(id, p, said) { app.run(id, p || {}, (v) => { read(); if (said) app.say(typeof said === "function" ? said(v) : said, "done") }) }
    function put(o) { gather = Object.assign({}, gather, o); would = null }
    function weigh(then) { app.choose("folder", ["--title", "choose destination folder"], (l) => { const p = Object.assign({}, gather, { destination: l[0] }); app.run("file.projectManager", Object.assign({ dryRun: true }, p), (v) => { c.would = Object.assign({ p: p }, v) }) }) }
    readonly property var watched: app.bins
    onWatchedChanged: if (visible) read()
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    width: Math.min(parent ? parent.width - Theme.px(60) : 800, Theme.px(820))
    height: Math.min(parent ? parent.height - Theme.px(80) : 600, Theme.px(600))
    padding: Theme.s3
    background: Frost { follow: c; deep: true }
    component Say: Txt { width: parent ? parent.width : 0; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    component Pick: Item { id: pk; property string name; property var from: []; property string now; signal picked(string v); width: parent ? parent.width : 0; height: Theme.px(30)
        Txt { anchors.verticalCenter: parent.verticalCenter; text: pk.name; font.pixelSize: Theme.fsSmall }
        Drop { anchors.right: parent.right; width: Theme.px(240); implicitHeight: Theme.px(26); options: pk.from.map(x => ({ text: x[1], value: x[0] })); current: { const x = pk.from.find(x => x[0] === pk.now); return x ? x[1] : "" } onPicked: (i, v) => pk.picked(v) } }
    contentItem: Item {
        Column { id: nav; width: Theme.px(180); spacing: Theme.px(2); Repeater { model: c.nav; delegate: ListRow { required property var modelData; icon: modelData[1]; text: modelData[2]; sub: modelData[0] === "files" && c.lost.length ? c.lost.length + " missing" : modelData[0] === "log" && (c.log.counts.error || 0) ? c.log.counts.error : ""; on: c.part === modelData[0]; onClicked: c.part = modelData[0] } } }
        Rectangle { x: nav.width + Theme.s3; width: 1; height: parent.height; color: Theme.hair }
        Loader {
            anchors.fill: parent; anchors.leftMargin: nav.width + Theme.s4
            sourceComponent: ({ film: film, files: media, gather: along, copies: copies, storage: storage, log: log })[c.part]
        }
        Component { id: film; PanelPage {
            Column { width: parent.width; spacing: Theme.px(2)
                Txt { width: parent.width; elide: Text.ElideRight; text: c.app.doc.title; textFormat: Text.PlainText; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                Say { text: (c.app.path.length ? c.app.short(c.app.path) : "Not saved yet") + "   ·   " + c.items.length + (c.items.length === 1 ? " clip" : " clips") } }
            Part { icon: "broom"; text: "tidy"
                ListRow { icon: "trash"; text: "Remove unused media"; onClicked: c.go("edit.removeUnused", {}, (v) => v.removed.length ? v.removed.length + " removed" : "no unused media") }
                ListRow { icon: "copy"; text: "Merge duplicate media"; onClicked: c.go("edit.consolidateDuplicates", {}, (v) => v.removed.length ? v.removed.length + " merged" : "no duplicates") }
                ListRow { icon: "arrows-clockwise"; text: "Reload changed files"; onClicked: c.go("media.refreshChanged", {}, "files reloaded") } }
            Part { visible: c.fonts.length > 0; icon: "text-t"; text: "fonts used"
                Repeater { model: c.fonts; delegate: ListRow { id: fr; required property var modelData; readonly property string fam: modelData.family || modelData.font || String(modelData); text: fam; face: fam; sub: "replace font…"; onClicked: c.app.rename(fam, (t) => c.go("file.replaceFonts", { from: fr.fam, to: t }, "replaced with " + t)) } } }
            Part { icon: "tag"; text: "color labels"; fold: true; key: "film/labels"
                Repeater { model: c.app.labels; delegate: Item { id: lb; required property var modelData; width: parent.width; height: Theme.px(30)
                    Rectangle { id: dot; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(14); height: width; radius: width / 2; color: lb.modelData.color }
                    Field { anchors.left: dot.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; implicitHeight: Theme.px(26); placeholder: lb.modelData.plain; text: c.app.labelNames[lb.modelData.name] || ""; onAccepted: c.app.nameLabel(lb.modelData.name, text); input.onActiveFocusChanged: if (!input.activeFocus && text !== (c.app.labelNames[lb.modelData.name] || "")) c.app.nameLabel(lb.modelData.name, text) } } }
                Row { spacing: Theme.s2
                    Button { compact: true; icon: "download-simple"; text: "import names…"; tip: "from a FilmCraft label preset; the colors stay your theme's"; onClicked: c.app.chooseOne("import label names", "import", "Label presets", ["*.json"], (f) => { const v = Os.readJson(f), l = v && v.labels ? Array.from(v.labels) : []; if (l.length !== 16) { c.app.say("this isn't a label preset", "warn"); return } const order = ["Violet", "Iris", "Caribbean", "Lavender", "Cerulean", "Forest", "Rose", "Mango", "Purple", "Blue", "Teal", "Magenta", "Tan", "Green", "Brown", "Yellow"]; for (const x of c.app.labels) { const n = l[order.indexOf(x.name)]; if (n && n.name) c.app.nameLabel(x.name, n.name === x.name ? "" : n.name) } c.app.say("label names imported", "done") }) }
                    Button { compact: true; icon: "export"; text: "export names…"; onClicked: c.app.chooseSave("export label names", "labels.json", ["*.json"], (f) => { const order = ["Violet", "Iris", "Caribbean", "Lavender", "Cerulean", "Forest", "Rose", "Mango", "Purple", "Blue", "Teal", "Magenta", "Tan", "Green", "Brown", "Yellow"]; Os.writeJson(f, { name: f.replace(/^.*\//, "").replace(/\.json$/, ""), labels: order.map(n => { const l = c.app.labelOf(n); return { name: l && c.app.labelNames[l.name] && l.name === n ? l.text : n, color: String(l ? l.color : Theme.textMuted).slice(0, 7) } }) }); c.app.say("saved", "done") }) } } }
            Part { icon: "clock"; text: "Time display"
                Pick { name: "Video"; from: [["Timecode", "Timecode"], ["Feet + Frames 16mm", "Feet, 16 mm"], ["Feet + Frames 35mm", "Feet, 35 mm"], ["Frames", "Frames"]]; now: c.general.videoDisplay || ""; onPicked: (v) => c.go("file.projectSettings.general", { videoDisplay: ({ Timecode: "timecode", Frames: "frames", "Feet + Frames 16mm": "feet16", "Feet + Frames 35mm": "feet35" })[v] }) }
                Pick { name: "Audio"; from: [["Audio Samples", "Samples"], ["Milliseconds", "Milliseconds"]]; now: c.general.audioDisplay || ""; onPicked: (v) => c.go("file.projectSettings.general", { audioDisplay: v === "Milliseconds" ? "milliseconds" : "samples" }) } }
            Row { spacing: Theme.s2
                Button { icon: "floppy-disk"; text: "save a copy…"; onClicked: c.app.chooseSave("save a copy", c.app.doc.title + " copy.fcproj", ["*.fcproj"], (f) => c.go("file.saveCopy", { path: f }, "copy saved")) }
                Button { icon: "stamp"; text: "save as template…"; tip: "use it to start new projects"; onClicked: c.app.rename(c.app.doc.title, (n) => c.go("file.saveAsTemplate", { name: n }, "template saved")) } }
        } }
        Component { id: media; PanelPage {
            Say { visible: !c.files.length; text: "This project doesn't use any media files" }
            Part { visible: c.lost.length > 0; icon: "link-break"; text: "missing"
                Repeater { model: c.lost; delegate: ListRow { required property var modelData; icon: "link-break"; ink: Theme.orange; text: modelData.name; note: modelData.path ? c.app.short(modelData.path) : ""; sub: "find…"; onClicked: c.app.choose("open", ["--title", "relink " + modelData.name], (l) => { c.close(); c.app.relink(modelData.item, modelData.name, l[0]) }) } }
                Row { spacing: Theme.s2
                    Button { kind: "primary"; icon: "folder-open"; text: "search a folder…"; tip: "relinks every missing file found there"; onClicked: c.app.choose("folder", ["--title", "choose a folder to search"], (l) => c.go("media.autoRelink", { folder: l[0] }, () => "folder searched")) }
                    Button { text: "keep offline"; tip: "keep these clips offline and don't ask again"; onClicked: c.go("media.offlineAll", {}, "kept offline") } } }
            Part { visible: c.files.length > 0; icon: "film-strip"; text: "found"
                Repeater { model: c.files.filter(f => c.lost.indexOf(f) < 0); delegate: ListRow { required property var modelData; icon: "check-circle"; text: modelData.name; note: modelData.path ? c.app.short(modelData.path) : ""; sub: modelData.proxy ? "proxy" : ""; onClicked: { c.close(); c.app.library = "media"; c.app.showLibrary = true; Qt.callLater(() => c.app.reveal(modelData.item)) } } } }
            Part { icon: "gauge"; text: "proxies"
                SwitchLine { name: "process media on import"; on: c.small.enabled === true; onToggled: (v) => c.go("project.ingestSettings", { enabled: v }) }
                Pick { name: "Action"; from: [["createProxies", "Create proxies"], ["copy", "Copy the files"], ["transcode", "Convert the files"], ["copyAndCreateProxies", "Copy and create proxies"]]; now: c.small.action; onPicked: (v) => c.go("project.ingestSettings", { action: v }) }
                Pick { name: "Format"; from: Array.from(c.sizes).filter(p => c.small.action === "transcode" ? !p.proxy : p.proxy).map(p => [p.id, p.label]); now: c.small.preset || (c.small.action === "transcode" ? "prores_lt" : "prores_proxy_half"); onPicked: (v) => c.go("project.ingestSettings", { preset: v }) }
                ListRow { icon: "folder"; text: "Destination"; sub: c.small.destination ? c.app.short(c.small.destination) : "next to project"; onClicked: c.app.choose("folder", ["--title", "choose proxy folder"], (l) => c.go("project.ingestSettings", { destination: l[0] })) }
                SwitchLine { name: "use proxies"; on: c.app.switches.proxies === true; onToggled: c.app.look("media.toggleProxies", {}) }
                Button { visible: c.files.some(f => !f.proxy && c.lost.indexOf(f) < 0); icon: "gauge"; text: "create proxies for all media"; onClicked: c.go("media.createProxies", Object.assign({ items: c.files.filter(f => !f.proxy && c.lost.indexOf(f) < 0).map(f => f.item), wait: false }, /quarter|half/.test(c.small.preset || "") ? { preset: c.small.preset } : {}), "creating proxies") } }
        } }
        Component { id: along; PanelPage {
            Say { text: "Collects the project and its media in one folder for backup or moving to another computer" }
            Choices { columns: 2; tall: true; model: [{ id: "collect", icon: "copy", text: "copy all files", on: c.gather.mode === "collect" }, { id: "consolidate", icon: "scissors", text: "trim to used parts", on: c.gather.mode === "consolidate" }]; onPicked: (i, m) => c.put({ mode: m.id }) }
            SwitchLine { name: "exclude unused media"; on: c.gather.excludeUnused; onToggled: (v) => c.put({ excludeUnused: v }) }
            SlideLine { visible: c.gather.mode === "consolidate"; nameW: Theme.px(150); name: "handles"; from: 0; to: 250; step: 1; resetTo: 30; value: c.gather.handles; format: (v) => Math.round(v) + " frames"; onDone: (v) => c.put({ handles: Math.round(v) }) }
            Pick { visible: c.gather.mode === "consolidate"; name: "Format"; from: Array.from(c.sizes).filter(p => !p.proxy).map(p => [p.id, p.label]); now: c.gather.preset; onPicked: (v) => c.put({ preset: v }) }
            SwitchLine { name: "include proxies"; on: c.gather.includeProxies; onToggled: (v) => c.put({ includeProxies: v }) }
            SwitchLine { name: "include previews"; on: c.gather.includePreviews; onToggled: (v) => c.put({ includePreviews: v }) }
            Button { visible: c.would === null; icon: "folder-open"; kind: "primary"; text: "choose a folder…"; onClicked: c.weigh() }
            Column { visible: c.would !== null; width: parent.width; spacing: Theme.s2
                Txt { width: parent.width; wrapMode: Text.Wrap; font.weight: Theme.wStrong; text: c.would ? c.would.files.length + (c.would.files.length === 1 ? " file, " : " files, ") + c.bytes(c.would.resultBytes) + ", into " + c.app.short(c.would.p.destination) : "" }
                Row { spacing: Theme.s2; Button { kind: "primary"; icon: "archive"; text: "collect files"; onClicked: { const p = c.would.p; c.app.run("file.projectManager", Object.assign({ wait: false }, p), () => c.app.say("collecting files in " + c.app.short(p.destination))); c.would = null } } Button { text: "change folder…"; onClicked: c.weigh() } } }
        } }
        Component { id: copies; PanelPage {
            Say { text: c.app.path.length ? "The project is auto-saved every few minutes" : "Save the project to turn on auto-save" }
            Repeater { model: c.kept.files; delegate: ListRow { required property var modelData; icon: "clock-counter-clockwise"; text: Qt.formatDateTime(new Date((modelData.modifiedUnix || modelData.unix || modelData.modified || 0) * 1000), "d MMMM, HH:mm"); sub: modelData.bytes ? c.bytes(modelData.bytes) : ""; note: modelData.name || c.app.fileName(modelData.path || ""); onClicked: { c.close(); c.app.openPath(modelData.path) } tip: "open this auto-save"
                tools: SmallButton { icon: "download-simple"; tip: "import its sequences into this project"; onClicked: { c.close(); c.app.run("file.import", { paths: [modelData.path] }, (v) => { const n = Array.from(v.sequences || []).length; c.app.say(n + (n === 1 ? " sequence" : " sequences") + " imported from the auto-save", "done") }) } } } }
            Txt { visible: c.app.path.length > 0 && !c.kept.files.length; text: "None yet"; color: Theme.textFaint }
            Row { spacing: Theme.s2; Button { icon: "floppy-disk"; text: "auto-save now"; enabled: c.app.path.length > 0; onClicked: c.go("file.autoSaveNow", {}, (v) => v && v.path ? "auto-saved" : "no changes since the last auto-save") } Button { icon: "gear-six"; text: "auto-save settings…"; onClicked: { c.close(); c.app.settings("autoSave") } } }
        } }
        Component { id: storage; PanelPage {
            Part { icon: "database"; text: "media cache"
                Say { text: c.bytes(c.cache.bytes) + " in " + c.cache.files + " files, in " + c.app.short(c.cache.location || "") }
                Row { spacing: Theme.s2; Button { icon: "broom"; text: "delete unused cache"; onClicked: c.go("mediaCache.clean", {}, "unused cache deleted") } Button { icon: "trash"; text: "delete all cache"; tip: "cache files are recreated when needed"; onClicked: c.go("mediaCache.clean", { all: true }, "deleted") } } }
            Part { icon: "gauge"; text: "previews"
                Row { spacing: Theme.s2; Button { icon: "trash"; text: "delete previews for this sequence"; enabled: c.app.hasSeq; onClicked: c.go("sequence.deleteRenderFiles", {}, "deleted") } } }
            Part { icon: "folder"; text: "file locations"
                Repeater { model: [["captured", "Recordings"], ["videoPreviews", "Video previews"], ["audioPreviews", "Audio previews"], ["autoSave", "Auto-saves"]]; delegate: ListRow { required property var modelData; readonly property var d: c.disks[modelData[0]] || ({}); icon: "folder"; text: modelData[1]; note: d.setting ? c.app.short(d.path) : "Next to project"; onClicked: c.app.choose("folder", ["--title", modelData[1]], (l) => c.go("file.projectSettings.scratchDisks", { [modelData[0]]: l[0] })); tools: SmallButton { visible: !!parent && !!d.setting; icon: "arrow-counter-clockwise"; tip: "reset to project folder"; onClicked: c.go("file.projectSettings.scratchDisks", { [modelData[0]]: null }) } } } }
        } }
        Component { id: log; PanelPage {
            Say { visible: !c.log.entries.length; text: "No events" }
            Repeater { model: Array.from(c.log.entries).slice().reverse().slice(0, 100); delegate: Column { required property var modelData; width: parent.width; spacing: Theme.px(1)
                Row { spacing: Theme.s2; Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData.level === "error" ? "warning" : modelData.level === "warning" ? "warning-circle" : "info"; size: Theme.px(14); color: modelData.level === "error" ? Theme.red : modelData.level === "warning" ? Theme.orange : Theme.textMuted } Txt { text: Qt.formatTime(new Date(modelData.timeMs), "HH:mm:ss") + (modelData.count > 1 ? "   " + modelData.count + " times" : ""); color: Theme.textMuted; font.pixelSize: Theme.fsCaption } }
                Txt { width: parent.width; wrapMode: Text.Wrap; text: c.app.plain(modelData.message); textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall } } }
            Row { spacing: Theme.s2; Button { visible: c.log.entries.length > 0; icon: "broom"; text: "clear log"; onClicked: c.go("events.clear") } Button { icon: "copy"; text: "copy system report"; tip: "system details and supported formats"; onClicked: c.app.look("help.systemReport", {}, (v) => { Os.copy(typeof v === "string" ? v : v.text || JSON.stringify(v, null, 2)); c.app.say("copied", "done") }) } }
        } }
    }
}
