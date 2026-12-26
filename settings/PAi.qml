import QtQuick
import QtQuick.Dialogs
import Shade
import ShadeSettings

// Local AI: the models Ollama serves on this machine (its user service keeps them on the Samsung
// drive), one picked for each job, every place they show up switched on or off by itself, and the
// index behind search by meaning and asking. Switches go to settings.json ai.* (the apps read them
// through the Ai singleton, live); a model that isn't here yet downloads in its row.
Page {
    id: page
    icon: "sparkle"
    title: "Local AI"
    resetKeys: ["ai."]

    function c(k, d) { return Cfg.get(k, d) }
    readonly property bool on: c("ai.enabled", true)

    // ── the server: running, where its models live, who can reach it
    property string svc: "…"                  // active · inactive · failed
    property bool atLogin: false
    property bool lan: false                  // OLLAMA_HOST=0.0.0.0: other devices can reach it
    property string store: ""
    property real storeBytes: 0
    function probe() {
        Sys.run(["systemctl", "--user", "is-active", "ollama.service"], (code, out) => page.svc = out.trim() || "inactive");
        Sys.run(["systemctl", "--user", "is-enabled", "ollama.service"], (code, out) => page.atLogin = out.trim() === "enabled");
        Sys.run(["systemctl", "--user", "show", "ollama.service", "-p", "Environment", "--value"], (code, out) => {
            const env = {};
            for (const kv of out.trim().split(/\s+/)) { const i = kv.indexOf("="); if (i > 0) env[kv.slice(0, i)] = kv.slice(i + 1) }
            page.lan = /^(https?:\/\/)?0\.0\.0\.0/.test(env.OLLAMA_HOST || "");
            page.store = env.OLLAMA_MODELS || Sys.home + "/.ollama/models";
            Sys.run(["du", "-sb", page.store], (c2, o2) => page.storeBytes = parseFloat(o2) || 0, "", 30000);
        });
        Ai.refresh();
    }
    function svcDo(verb) {
        Sys.run(["systemctl", "--user", verb, "ollama.service"], (code, out, err) => {
            if (code !== 0) Ui.toast("ollama: " + (err.trim() || verb + " failed"), true);
            probe();
        });
    }
    function setAtLogin(v) {
        Sys.run(["systemctl", "--user", v ? "enable" : "disable", "ollama.service"], (code, out, err) => {
            if (code !== 0) Ui.toast(err.trim(), true);
            probe();
        });
    }
    // a drop-in that wins over the unit's own OLLAMA_HOST: only this machine can ask
    function keepLocal() {
        const f = Sys.home + "/.config/systemd/user/ollama.service.d/zz-shade-local.conf";
        if (!Sys.write(f, "# shade (Settings → Local AI): only this machine can reach the models\n[Service]\nEnvironment=OLLAMA_HOST=127.0.0.1:11434\n")) { Ui.toast("Could not write " + f, true); return }
        Sys.run(["systemctl", "--user", "daemon-reload"], () => Sys.run(["systemctl", "--user", "try-restart", "ollama.service"], () => { Ui.toast("the models answer this machine only"); probe() }));
    }
    function letLan() {
        Sys.run(["rm", "-f", Sys.home + "/.config/systemd/user/ollama.service.d/zz-shade-local.conf"], () =>
            Sys.run(["systemctl", "--user", "daemon-reload"], () => Sys.run(["systemctl", "--user", "try-restart", "ollama.service"], () => probe())));
    }

    // ── the index
    property var stats: ({})
    property var indexing: null               // {stage, progress} while shade-ai works (its status file)
    property bool timerOn: false
    readonly property var roots: c("ai.index.roots", null) || ["~/Documents", "~/Downloads", "~/Desktop", "~/Notes", "~/Pictures"].filter(d => Sys.isDir(Sys.expand(d)))
    function readStats() {
        Sys.run(["shade-ai", "stats"], (code, out) => { try { page.stats = JSON.parse(out) } catch (e) {} });
        Sys.run(["systemctl", "--user", "is-enabled", "shade-ai-index.timer"], (code, out) => page.timerOn = out.trim() === "enabled");
    }
    function watchIndex() {
        const found = Ai.activity().find(s => s.state === "indexing" && s.app === "shade-ai") || null;
        const was = !!page.indexing;
        page.indexing = found;
        if (was && !found) readStats();
    }
    function indexNow(fresh) {
        const go = () => Sys.detach(["systemctl", "--user", "start", "shade-ai-index.service"]);
        if (fresh) Sys.run(["shade-ai", "clear"], () => { readStats(); go() }); else go();
        Ui.toast(fresh ? "the index starts over" : "updating the index");
        page.indexing = { progress: 0 };
    }
    function setTimer(v) {
        Sys.run(["systemctl", "--user", v ? "enable" : "disable", "--now", "shade-ai-index.timer"], (code, out, err) => {
            if (code !== 0) Ui.toast(err.trim(), true);
            readStats();
        });
    }
    function addRoot(path) {
        const p = path.replace(/^file:\/\//, "").replace(Sys.home, "~");
        if (page.roots.indexOf(p) < 0) Cfg.set("ai.index.roots", page.roots.concat([p]));
    }

    Component.onCompleted: { probe(); readStats(); watchIndex() }
    Timer { interval: 1500; repeat: true; running: true; onTriggered: page.watchIndex() }
    Timer { interval: 5000; repeat: true; running: true; onTriggered: { Ai.refresh(); Sys.run(["systemctl", "--user", "is-active", "ollama.service"], (code, out) => page.svc = out.trim() || "inactive") } }
    Connections { target: Ai; function onFailed(m) { Ui.toast(m, true) } }

    // ── models: what each role can use, a size per model
    function modelsFor(role) {
        const caps = { text: "completion", quick: "completion", translate: "completion", embed: "embedding", vision: "vision", speech: "speech" }[role];
        const writes = caps === "completion";            // vision-only models don't write mail or translations
        const have = Ai.models.filter(m => m.caps.indexOf(caps) >= 0 && !(writes && m.name.startsWith("moondream")) && !(writes && m.name.startsWith("qwen2.5vl")))
                              .map(m => m.name);
        const picks = (Ai.roles.find(r => r.id === role) || { picks: [] }).picks;
        const all = have.slice();
        for (const p of picks) if (all.indexOf(p) < 0) all.push(p);
        return all;
    }
    function sizeOf(name) {
        const m = Ai.models.find(x => x.name === name);
        if (m) return m.size;
        // what a download weighs, for the ones not here yet
        return ({ "whisper:large-v3-turbo": 1.62e9, "whisper:medium": 1.53e9, "whisper:small": 0.48e9, "qwen3:4b": 2.5e9, "qwen3:8b": 5.2e9,
                  "nomic-embed-text:latest": 0.27e9, "bge-m3:latest": 1.16e9, "qwen2.5vl:7b": 6.0e9, "qwen2.5vl:3b": 3.2e9 })[name] || 0;
    }
    function usedBy(role) {
        const apps = [];
        for (const f of Ai.features) if (f.role === role && apps.indexOf(f.app) < 0) apps.push(f.app);
        return apps.join(", ");
    }
    readonly property var appNames: [["everywhere", "Everywhere", "sparkle"], ["organizer", "Organizer", "envelope-simple"], ["files", "Files", "folder-simple"],
                                     ["editor", "Text Editor", "pencil-simple"], ["pdf", "PDF Viewer", "file-pdf"], ["photos", "Photos", "image"], ["player", "Video Player", "play"]]

    // ── the page
    Masonry {
        Sec {
            iconColor: Theme.ai
            wide: true
            icon: "sparkle"; title: "Local AI"; note: "every model runs on this machine; nothing is sent anywhere"
            Two {
                min: Theme.px(300)
                Tog { accent: Theme.ai; accentInk: Theme.aiInk;
                    icon: "sparkle"; iconColor: Theme.ai; title: page.on ? "On" : "Off"
                    sub: page.on ? "suggestions, summaries and answers in every shade app" : "no model runs, and nothing shows the sparkle"
                    checked: page.on; onToggled: (v) => Cfg.set("ai.enabled", v)
                }
                Box {
                    icon: "palette"; iconColor: Theme.ai
                    title: "Its own color · orchid #e2a6d6"
                    sub: "the wallpaper and Material You don't change it: whatever a model made looks the same in every app, and never like the app's accent"
                    Row {
                        spacing: Theme.px(3)
                        Repeater {
                            model: [Theme.ai, Theme.aiEdge, Theme.aiCardEdge, Theme.aiChip]
                            Rectangle { required property color modelData; width: Theme.px(14); height: Theme.px(22); radius: Theme.px(2); color: modelData }
                        }
                    }
                }
                Box {
                    icon: "hard-drives"
                    title: "Ollama · " + (Ai.online ? "running" : Ai.starting ? "starting…" : page.svc === "failed" ? "failed" : "asleep")
                    sub: (page.store.length ? page.store.replace(Sys.home, "~") : "…") + (page.storeBytes > 0 ? " · " + Cfg.bytes(page.storeBytes) : "")
                    Button { compact: true; text: Ai.online ? "stop" : "start"; icon: Ai.online ? "pause" : "play"; onClicked: page.svcDo(Ai.online ? "stop" : "start") }
                }
                Tog { accent: Theme.ai; accentInk: Theme.aiInk;
                    icon: "power"; title: "Start with the session"
                    sub: page.atLogin ? "ready when you are" : "starts the first time something asks (a few seconds)"
                    checked: page.atLogin; onToggled: (v) => page.setAtLogin(v)
                }
                Box {
                    icon: page.lan ? "warning" : "shield-check"
                    title: page.lan ? "Other devices on your network can reach the models" : "Only this machine can reach the models"
                    sub: page.lan ? "the server listens on 0.0.0.0:11434" : "the server listens on 127.0.0.1"
                    Button { compact: true; visible: page.lan; kind: "primary"; text: "keep it here"; onClicked: page.keepLocal() }
                    Button { compact: true; visible: !page.lan && Sys.exists(Sys.home + "/.config/systemd/user/ollama.service.d/zz-shade-local.conf"); text: "allow network"; onClicked: page.letLan() }
                }
            }
        }

        Sec {
            iconColor: Theme.ai
            wide: true
            icon: "cpu"; title: "Models"; note: "one for each job; switch a job off and every app stops using it"
            Two {
                min: Theme.px(380)
                Repeater {
                    model: Ai.roles
                    delegate: ModelRow { required property var modelData; role: modelData; width: parent.cell }
                }
            }
        }

        Repeater {
            model: page.appNames
            delegate: Sec {
                iconColor: Theme.ai
                id: appSec
                required property var modelData
                readonly property var feats: Ai.features.filter(f => f.app === modelData[0])
                icon: modelData[2]; title: modelData[1]
                note: feats.length + (feats.length === 1 ? " feature" : " features")
                Repeater {
                    model: appSec.feats
                    delegate: Tog { accent: Theme.ai; accentInk: Theme.aiInk;
                        required property var modelData
                        readonly property string need: Ai.revision >= 0 ? Ai.model(modelData.role) : ""
                        readonly property bool missing: Ai.revision >= 0 && !Ai.installed(need)
                        enabled: page.on && Ai.revision >= 0 && Ai.roleOn(modelData.role)
                        opacity: enabled ? 1 : 0.5
                        icon: modelData.icon; iconColor: Theme.ai
                        title: modelData.title
                        sub: modelData.sub + (missing ? " · needs " + Ai.label(need) + ", not here yet" : "")
                        checked: page.c("ai.f." + modelData.id, modelData.id !== "edit.ghost")
                        onToggled: (v) => Cfg.set("ai.f." + modelData.id, v)
                    }
                }
            }
        }

        Sec {
            iconColor: Theme.ai
            icon: "stack"; title: "Index"
            note: page.stats.updated ? "updated " + Qt.formatDateTime(new Date(page.stats.updated * 1000), "d MMM HH:mm") : "not built yet"
            Facts {
                model: [["files", (page.stats.file || 0) + " files, " + (page.stats.note || 0) + " notes"],
                        ["mail", (page.stats.mail || 0) + " messages"],
                        ["size", Cfg.bytes(page.stats.bytes || 0) + " · " + (page.stats.chunks || 0) + " pieces"],
                        ["where", "~/.local/share/shade/ai"]]
            }
            Box {
                visible: !!page.indexing
                icon: "sparkle"; iconColor: Theme.ai; title: "Reading…"
                sub: page.indexing && page.indexing.progress >= 0 ? Math.round(page.indexing.progress * 100) + " % of this pass" : "starting"
                below: [ Meter { width: parent ? parent.width : 0; frac: page.indexing ? page.indexing.progress : 0; fill: Theme.ai } ]
            }
            Box {
                icon: "folders"; title: "Folders it reads"; sub: "cloud folders (rclone, sshfs) are skipped: reading them downloads everything"
                below: [ Flow {
                    width: parent ? parent.width : 0; spacing: Theme.px(6)
                    Repeater {
                        model: page.roots
                        Rectangle {
                            required property string modelData
                            width: rl.implicitWidth + Theme.px(34); height: Theme.px(26); radius: Theme.px(3); color: Theme.inner
                            border.width: 1; border.color: Theme.line
                            Txt { id: rl; x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; text: modelData; font.pixelSize: Theme.fsSmall }
                            Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; name: "x"; size: Theme.px(10); color: Theme.textFaint
                                MouseArea { anchors.fill: parent; anchors.margins: -Theme.px(5); cursorShape: Qt.PointingHandCursor
                                    onClicked: Cfg.set("ai.index.roots", page.roots.filter(r => r !== modelData)) } }
                        }
                    }
                    Rectangle {
                        width: Theme.px(26); height: Theme.px(26); radius: Theme.px(3); color: am.containsMouse ? Theme.hoverBg : "transparent"
                        border.width: 1; border.color: Theme.line
                        Icon { anchors.centerIn: parent; name: "plus"; size: Theme.px(12); color: Theme.textMuted }
                        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: folderPick.open() }
                    }
                } ]
            }
            Choice {
                icon: "envelope-simple"; title: "Mail"; sub: "from shade-organizer's copy on this machine"
                current: page.c("ai.index.mail", true) ? String(page.c("ai.index.mailMonths", 12)) : "off"
                options: [{ n: "off", v: "off" }, { n: "3 mo", v: "3" }, { n: "1 year", v: "12" }, { n: "5 years", v: "60" }]
                onPicked: (v) => { if (v === "off") Cfg.set("ai.index.mail", false); else { Cfg.set("ai.index.mail", true); Cfg.set("ai.index.mailMonths", parseInt(v)) } }
            }
            // pictures are found by their tags (Photos' sidecar and suggestions); this lets the index
            // ask the vision model for tags of the ones without any, a few each run
            Tog { accent: Theme.ai; accentInk: Theme.aiInk; icon: "image"; title: "Describe pictures"
                  sub: "tags untagged pictures with the vision model as it indexes (about 20 s each, 30 a run), so “pictures of a parrot” finds them"
                  checked: page.c("ai.index.pictures", false); onToggled: (v) => Cfg.set("ai.index.pictures", v) }
            Tog { accent: Theme.ai; accentInk: Theme.aiInk; icon: "clock-clockwise"; title: "Keep it up to date"; sub: "reads what changed every hour, quietly"; checked: page.timerOn; onToggled: (v) => page.setTimer(v) }
            Btns { model: [{ n: "update now", icon: "arrows-clockwise", act: () => page.indexNow(false) }, { n: "start over", icon: "trash", act: () => page.indexNow(true) }] }
        }

        Sec {
            iconColor: Theme.ai
            id: driveSec
            icon: "hard-drives"; title: "On the drive"; note: "models no job uses"
            readonly property var spare: Ai.revision >= 0 ? Ai.models.filter(m => !Ai.roles.some(r => Ai.model(r.id) === m.name)) : []
            Txt { visible: driveSec.spare.length === 0; text: "every model here has a job"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: driveSec.spare
                delegate: Box {
                    id: spareRow
                    required property var modelData
                    property bool asking: false
                    icon: "cube"; title: Ai.label(modelData.name)
                    sub: Cfg.bytes(modelData.size) + (modelData.params ? " · " + modelData.params : "") + " · " + modelData.caps.join(", ")
                    Button { compact: true; text: spareRow.asking ? "remove " + Cfg.bytes(modelData.size) + "?" : "remove"; kind: spareRow.asking ? "danger" : "plain"
                             onClicked: { if (spareRow.asking) Ai.remove(modelData.name); else { spareRow.asking = true; disarm.restart() } } }
                    Timer { id: disarm; interval: 4000; onTriggered: spareRow.asking = false }
                }
            }
        }
    }

    FolderDialog {
        id: folderPick
        title: "A folder for the index"
        onAccepted: page.addRoot(String(selectedFolder))
    }

    // one job's model: which one, how big, on or off; a model not here yet downloads in place
    component ModelRow: Box {
        iconColor: Theme.ai
        id: mr
        property var role
        readonly property string name: Ai.revision >= 0 ? Ai.model(role.id) : ""
        readonly property bool here: Ai.revision >= 0 && Ai.installed(name)
        readonly property var pulling: Ai.pulls[name]
        icon: ({ speech: "waveform", vision: "image", embed: "magnifying-glass", quick: "sparkle", translate: "translate" })[role.id] || "text-aa"
        title: Ai.label(name)
        sub: role.title.toLowerCase() + " · " + role.sub + " · " + page.usedBy(role.id)
        Txt { text: page.sizeOf(mr.name) ? Cfg.bytes(page.sizeOf(mr.name)) : ""; color: Theme.textFaint; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        Toggle { accent: Theme.ai; accentInk: Theme.aiInk; on: Ai.revision >= 0 && Ai.roleOn(mr.role.id); onToggled: (o) => Cfg.set("ai.role." + mr.role.id, o) }
        below: [ Column {
            width: parent ? parent.width : 0
            spacing: Theme.px(8)
            Row {
                spacing: Theme.px(8)
                Drop {
                    width: Theme.px(220)
                    current: Ai.label(mr.name) + (mr.here ? "" : " (not here)")
                    options: Ai.revision < 0 ? [] : page.modelsFor(mr.role.id).map(n => ({ text: Ai.label(n), value: n, sub: Ai.installed(n) ? Cfg.bytes(page.sizeOf(n)) : "download" + (page.sizeOf(n) ? " · " + Cfg.bytes(page.sizeOf(n)) : "") }))
                    onPicked: (i, v) => Cfg.set("ai.model." + mr.role.id, v)
                }
                Button {
                    visible: !mr.here && !mr.pulling
                    kind: "ai"; compact: true; icon: "download-simple"
                    text: "download" + (page.sizeOf(mr.name) ? " " + Cfg.bytes(page.sizeOf(mr.name)) : "")
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: Ai.pull(mr.name)
                }
                Txt {
                    visible: mr.here; text: "ready"; color: Theme.green; font.pixelSize: Theme.fsSmall
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Column {
                visible: !!mr.pulling
                width: parent.width
                spacing: Theme.px(4)
                Item {
                    width: parent.width; height: Theme.px(18)
                    Txt { text: mr.pulling ? mr.pulling.status : ""; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter
                          width: parent.width - stopPull.width - Theme.px(80); elide: Text.ElideRight }
                    Txt { anchors.right: stopPull.left; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
                          text: mr.pulling && mr.pulling.total > 0 ? Cfg.bytes(mr.pulling.done) + " of " + Cfg.bytes(mr.pulling.total) : ""
                          color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                    Txt { id: stopPull; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "Stop"; font.weight: Theme.wStrong; color: Theme.textFaint; font.pixelSize: Theme.fsSmall
                          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Ai.stopPull(mr.name) } }
                }
                Meter { width: parent.width; fill: Theme.ai; frac: mr.pulling && mr.pulling.total > 0 ? mr.pulling.done / mr.pulling.total : 0 }
            }
        } ]
    }
}
