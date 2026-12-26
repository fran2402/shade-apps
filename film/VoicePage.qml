import QtQuick
import Shade
import ShadeOffice

// A voice over the film: one's own, recorded while it plays, or words read out by the computer.
PanelPage {
    id: p
    required property var app
    property var rec: ({ devices: [], recording: null, settings: { source: "", prerollSeconds: 2, countdownSoundCues: true, name: "" } })
    property var voices: ({ voices: [], "package": null, pace: { min: 0.5, max: 2 }, pitches: [], defaultVoice: "" })
    property string voice: ""
    property real pace: 1
    property string pitch: "default"
    readonly property bool recording: rec.recording !== null && rec.recording !== undefined
    property string onto: ""                // the track that is recorded on
    readonly property var tracks: app.hasSeq ? Array.from(app.seq.audio) : []
    function read() { app.look("audio.voiceover.settings", {}, (v) => { if (p) p.rec = v }); app.look("tts.voices", {}, (v) => { if (!p) return; voices = v; if (!voice.length) voice = v.defaultVoice }) }
    Component.onCompleted: read()
    Component.onDestruction: if (recording) app.run("audio.voiceover.stop", {})
    // a clip that was read aloud, to be changed
    property var told: null
    readonly property real one: app.hasClip && !app.clip.video ? app.clip.id : 0
    onOneChanged: { told = null; if (one) app.engine.ask("run", { id: "tts.inspect", params: { clip: one } }, (v, e) => { if (!p || e.length || !v) return; const n = v.narration || v; if (!n.text) return; p.told = { id: p.one }; say.text = n.text; if (n.voice) p.voice = n.voice; if (n.pace) p.pace = n.pace; if (n.pitch) p.pitch = n.pitch }) }
    // heard before it is put in: read into a file of its own, which is then played
    property bool heard: false
    function listen(o) {
        const f = "/tmp/shade-film-voice-" + Date.now() + ".wav";
        heard = true;
        app.engine.ask("run", { id: "tts.preview", params: Object.assign({ path: f }, o) }, (v, e) => {
            if (e.length) { if (p) p.heard = false; app.say(app.plain(e), "warn"); return }
            Os.run(["sh", "-c", 'pw-play "$1"; s=$?; rm -f "$1"; exit $s', "sh", f], (code) => { if (p) p.heard = false; if (code !== 0) app.say("Couldn't play the voice", "warn") });
        });
    }
    function set(o) { app.run("audio.voiceover.settings", o, (v) => p.read()) }
    function record() {
        if (recording) { app.stop(); app.run("audio.voiceover.stop", {}, () => { p.read(); p.app.say("recorded", "done") }); return }
        const t = app.now;
        app.run("audio.voiceover.start", onto.length ? { track: onto } : {}, () => { p.read(); p.app.play("program", 1, { at: t }) });
    }
    Part {
        icon: "microphone"; text: "voiceover"
        Item {
            width: parent.width; height: Theme.px(72)
            Rectangle {
                id: dot
                width: Theme.px(56); height: width; radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: p.recording ? Theme.soft(Theme.red, 0.22) : dm.containsMouse ? Theme.hoverBg : Theme.inner
                border.width: Theme.px(2); border.color: Theme.red
                Behavior on color { ColorAnimation { duration: Theme.motionMs } }
                Rectangle { anchors.centerIn: parent; width: Theme.px(p.recording ? 18 : 26); height: width; radius: p.recording ? Theme.px(4) : width / 2; color: Theme.red; Behavior on radius { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } }
                Accessible.role: Accessible.Button
                Accessible.name: p.recording ? "Stop recording" : "Record"
                Accessible.onPressAction: p.record()
                MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; enabled: p.app.hasSeq; cursorShape: Qt.PointingHandCursor; onClicked: p.record() }
                KeyTarget { onGo: p.record() }
            }
            Column {
                anchors.left: dot.right; anchors.leftMargin: Theme.s3; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                Txt { text: p.recording ? "Recording" : "Record from the playhead"; font.weight: Theme.wStrong }
                Txt { width: parent.width; wrapMode: Text.Wrap; text: p.recording ? "Recording during playback. Click to stop" : "The sequence plays while you record"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            }
        }
        Item { width: parent.width; height: Theme.px(32); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Input"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: parent.width - Theme.px(70); implicitHeight: Theme.controlSm; options: Array.from(p.rec.devices); current: p.rec.settings.source; placeholder: "default microphone"; onPicked: (i, v) => p.set({ source: v }) } }
        Item { width: parent.width; height: Theme.px(32); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Track"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: parent.width - Theme.px(70); implicitHeight: Theme.controlSm; options: p.tracks.map(t => ({ text: t.tag + "  " + t.name, value: t.tag })); current: { const t = p.tracks.find(t => t.tag === p.onto); return t ? t.tag + "  " + t.name : "" } placeholder: "first available track"; onPicked: (i, v) => p.onto = v } }
    }
    Part {
        icon: "speaker-high"; text: "text to speech"
        Rectangle {
            width: parent.width; height: Math.max(Theme.px(84), say.implicitHeight + Theme.s4)
            radius: Theme.rControl; color: Theme.inner
            border.width: 1; border.color: say.activeFocus ? Theme.primary : Theme.line
            TextEdit { id: say; anchors.fill: parent; anchors.margins: Theme.s2; wrapMode: TextEdit.Wrap; color: Theme.textPrimary; selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody; Keys.onEscapePressed: p.app.back(true) }
            Txt { visible: !say.text.length; x: Theme.s2; y: Theme.s2; text: "Enter text to speak"; color: Theme.textFaint }
        }
        Repeater {
            model: p.voices.voices
            delegate: ListRow { required property var modelData; tools: SmallButton { visible: modelData.installed; icon: "play"; tip: "voice"; onClicked: if (!p.heard) p.listen({ voice: modelData.id, sample: true }) } icon: modelData.installed ? "user" : "download-simple"; text: modelData.name; sub: modelData.installed ? "" : "not downloaded"; on: p.voice === modelData.id; onClicked: if (modelData.installed) p.voice = modelData.id; else p.app.askFirst("Download natural voices?", "About " + Math.round((p.voices["package"].missingBytes || 0) / 1e6) + " MB. After that, they work offline.", [{ text: "download", kind: "primary", run: () => p.app.run("tts.downloadVoices", { wait: false }, () => p.app.say("downloading voices…")) }]) }
        }
        SlideLine { name: "speed"; from: 0.5; to: 2; step: 0.05; resetTo: 1; value: p.pace; format: (v) => v.toFixed(2) + "×"; onMoved: (v) => p.pace = v }
        Seg { id: pi; width: parent.width; fill: true; implicitHeight: Theme.controlSm; readonly property var ids: ["extraLow", "low", "default", "high", "extraHigh"]; model: [{ text: "very low" }, { text: "low" }, { text: "normal" }, { text: "high" }, { text: "very high" }]; currentIndex: Math.max(0, ids.indexOf(p.pitch)); onActivated: (i) => p.pitch = ids[i] }
        Row {
            anchors.right: parent.right; spacing: Theme.px(6)
            Button { icon: "play"; tip: "preview voice"; enabled: say.text.trim().length > 0 && !p.heard; onClicked: p.listen({ text: say.text, voice: p.voice, pace: p.pace, pitch: p.pitch }) }
            Button { visible: p.told !== null; icon: "check"; text: "update selected clip"; enabled: say.text.trim().length > 0; onClicked: p.app.run("tts.edit", { clip: p.told.id, text: say.text, voice: p.voice, pace: p.pace, pitch: p.pitch }, () => p.app.say("speech updated", "done")) }
            Button { kind: "primary"; icon: "plus"; text: "insert at playhead"; enabled: say.text.trim().length > 0 && p.app.hasSeq; onClicked: p.app.run("tts.create", { text: say.text, voice: p.voice, pace: p.pace, pitch: p.pitch }, () => p.app.say("speech added", "done")) }
        }
    }
}
