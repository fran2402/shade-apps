import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The engine's own settings, by part, and which key does what. What this window doesn't use (looks,
// languages: Shade has its own) isn't offered.
Popup {
    id: c
    required property var app
    property var parts: []
    property string part: "keys"
    property var keys: []
    property var presets: ({ active: "", builtin: [], custom: [] })
    property string words
    readonly property var icons: ({ general: "gear-six", audio: "speaker-high", audioHardware: "headphones", autoSave: "clock-counter-clockwise", graphics: "text-t", media: "film-strip", mediaAnalysis: "waveform", mediaCache: "database", memory: "memory", playback: "play", timeline: "rows", trim: "scissors" })
    readonly property var here: { const p = parts.find(p => p.id === part); return p ? p.fields.filter(f => f.wired && !/interfaceLanguage|atStartup|showToolTips/.test(f.key)) : [] }
    function read() { app.look("prefs.schema", {}, (v) => parts = v.categories.filter(p => !/^(appearance|plugins|integrations|color|labels)$/.test(p.id) && p.fields.some(f => f.wired))) }
    function readKeys() {
        app.look("shortcuts.list", { platform: "linux" }, (v) => { if (c) c.keys = v });
        app.look("shortcuts.presets", {}, (v) => { if (c) c.presets = v });
        app.lookAtKeys();
    }
    function put(key, v) { app.run("prefs.set", { key: key, value: v }, () => read()) }
    function start(at) { if (at.length) part = at; read(); readKeys(); open() }
    readonly property var found: { const q = words.toLowerCase(); return keys.filter(k => !q.length ? k.shortcuts.length : (k.label + " " + k.id + " " + k.shortcuts.map(s => s.display).join(" ")).toLowerCase().indexOf(q) >= 0).slice(0, 300) }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    width: Math.min(parent ? parent.width - Theme.px(60) : 800, Theme.px(820))
    height: Math.min(parent ? parent.height - Theme.px(80) : 600, Theme.px(620))
    padding: Theme.s3
    background: Frost { follow: c; deep: true }
    contentItem: Item {
        Column {
            id: nav
            width: Theme.px(190)
            spacing: Theme.px(2)
            ListRow { icon: "keyboard"; text: "Keys"; on: c.part === "keys"; onClicked: c.part = "keys" }
            Repeater { model: c.parts; delegate: ListRow { required property var modelData; icon: c.icons[modelData.id] || "gear-six"; text: modelData.title.replace("Media Analysis & Transcription", "Speech & Analysis"); on: c.part === modelData.id; onClicked: c.part = modelData.id } }
        }
        Rectangle { x: nav.width + Theme.s3; width: 1; height: parent.height; color: Theme.hair }
        PanelPage {
            visible: c.part !== "keys"
            anchors.fill: parent; anchors.leftMargin: nav.width + Theme.s4
            Repeater { model: c.part === "keys" ? 0 : c.here.length; delegate: PrefLine { required property int index; app: c.app; f: c.here[index] || ({ key: "", label: "", kind: ({ type: "" }) }); onPut: (v) => c.put(f.key, v) } }
            Button { text: "reset to defaults"; icon: "arrow-counter-clockwise"; onClicked: c.app.run("prefs.reset", { category: c.part }, () => c.read()) }
        }
        Item {
            visible: c.part === "keys"
            anchors.fill: parent; anchors.leftMargin: nav.width + Theme.s4 + Theme.s3
            Field { id: q; width: parent.width - set.width - km.width - Theme.s2 - Theme.px(4); icon: "magnifying-glass"; placeholder: "Search by command or key"; onTextChanged: c.words = text; onEscaped: c.close() }
            SmallButton { id: km; anchors.verticalCenter: q.verticalCenter; anchors.right: parent.right; icon: "dots-three"; tip: "more"; onClicked: c.app.menuAt(km, 0, height, [
                { text: "undo shortcut change", icon: "arrow-u-up-left", enabled: c.presets.canUndo === true, run: () => c.app.run("shortcuts.undo", {}, c.readKeys) }, { text: "redo shortcut change", icon: "arrow-u-up-right", enabled: c.presets.canRedo === true, run: () => c.app.run("shortcuts.redo", {}, c.readKeys) }, null,
                { text: "save keyboard preset…", icon: "floppy-disk", run: () => c.app.rename("My keys", (n) => c.app.run("shortcuts.savePreset", { name: n }, c.readKeys)) },
                { text: "delete keyboard preset", icon: "trash", enabled: Array.from(c.presets.custom || []).some(p => (p.name || p) === c.presets.active), run: () => c.app.run("shortcuts.deletePreset", { name: c.presets.active }, c.readKeys) },
                { text: "import shortcuts…", icon: "download-simple", run: () => c.app.chooseOne("keys", "import", "Keys", ["*.json", "*.kys", "*"], (f) => c.app.run("shortcuts.import", { path: f }, c.readKeys)) },
                { text: "export shortcuts…", icon: "export", run: () => c.app.chooseSave("export shortcuts", "keys.json", ["*.json"], (f) => c.app.run("shortcuts.export", { path: f }, () => c.app.say("saved", "done"))) }, null,
                { text: "show shortcut conflicts", icon: "warning", run: () => c.app.look("shortcuts.conflicts", { platform: "linux" }, (v) => { const l = Array.from(v.conflicts); if (!l.length) c.app.say("no shortcut conflicts", "done"); else q.text = l[0].keys || "" }) }]) }
            Drop { id: set; anchors.verticalCenter: q.verticalCenter; anchors.right: km.left; anchors.rightMargin: Theme.px(4); width: Theme.px(200); options: Array.from(c.presets.builtin || []).concat(Array.from(c.presets.custom || [])).map(p => typeof p === "string" ? p : p.name); current: c.presets.active || ""; onPicked: (i, v) => c.app.run("shortcuts.loadPreset", { name: v }, () => c.readKeys()) }
            ListView {
                id: kl
                anchors.fill: parent; anchors.topMargin: q.height + Theme.s2
                clip: true
                model: c.found
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                delegate: Item {
                    id: kr
                    required property var modelData
                    property bool hearing: false
                    width: kl.width - Theme.s3; height: Theme.px(32)
                    Rectangle { anchors.fill: parent; radius: Theme.rControl; color: ka.containsMouse || kr.hearing ? Theme.inner : "transparent" }
                    Txt { x: Theme.s2; width: parent.width - keysAt.width - Theme.s4 - Theme.px(28); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: { const g = (c.app.byId[kr.modelData.id] || { group: [] }).group; return kr.modelData.label.replace(/…$/, "") + (g.length ? "   <font color=\"" + Theme.textFaint + "\">" + g.slice(-1)[0] + "</font>" : "") } textFormat: Text.StyledText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                    Txt { id: keysAt; anchors.right: gone.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.fsSmall; color: kr.hearing ? Theme.primary : Theme.textMuted; text: kr.hearing ? "press the keys…" : Array.from(kr.modelData.shortcuts).filter(s => c.app.keyOf(kr.modelData.id) === s.display || !c.app.taken.some(t => t.toLowerCase() === s.display.toLowerCase())).filter((s, i, l) => l.findIndex(x => x.display === s.display) === i).map(s => s.display).join(", ") || "—" }
                    MouseArea { id: ka; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { kr.hearing = true; ear.forceActiveFocus() } }
                    SmallButton { id: gone; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; opacity: kr.modelData.shortcuts.length ? 1 : 0; enabled: opacity > 0; icon: "x"; tip: "remove shortcut"; onClicked: c.app.run("shortcuts.clear", { command: kr.modelData.id }, () => c.readKeys()) }
                    Item {
                        id: ear
                        onActiveFocusChanged: if (!activeFocus) kr.hearing = false
                        Keys.onShortcutOverride: (e) => e.accepted = true
                        Keys.onPressed: (e) => {
                            e.accepted = true;
                            if (e.key === Qt.Key_Escape) { kr.hearing = false; return }
                            const named = { [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down", [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_Delete]: "Delete", [Qt.Key_Backspace]: "Backspace", [Qt.Key_Return]: "Enter", [Qt.Key_Space]: "Space", [Qt.Key_Tab]: "Tab" };
                            const k = named[e.key] || (e.key >= Qt.Key_F1 && e.key <= Qt.Key_F12 ? "F" + (e.key - Qt.Key_F1 + 1) : e.key > 32 && e.key < 127 ? String.fromCharCode(e.key) : "");
                            if (!k.length) return;
                            const m = e.modifiers, keys = (m & Qt.ControlModifier ? "Cmd+" : "") + (m & Qt.AltModifier ? "Alt+" : "") + (m & Qt.ShiftModifier ? "Shift+" : "") + k;
                            kr.hearing = false;
                            c.app.run("shortcuts.set", { command: kr.modelData.id, keys: keys }, () => c.readKeys());
                        }
                    }
                }
            }
        }
    }
}
