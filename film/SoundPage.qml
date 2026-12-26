import QtQuick
import Shade
import ShadeOffice

// What the chosen sound is (speech, music, …), and what makes that better.
PanelPage {
    id: page
    required property var app
    property var all: ({ clips: [], eqPresets: [], reverbPresets: [], presets: {}, sections: {} })
    readonly property var c: all.clips.length ? all.clips[0] : null
    readonly property var s: c && c.settings ? c.settings : null
    readonly property string kind: c && c.type ? c.type : ""
    readonly property var has: Array.from(all.sections[kind] || [])
    readonly property var kinds: [["dialogue", "dialogue", "chat-circle", "Dialogue"], ["music", "music", "music-notes", "Music"], ["sfx", "SFX", "speaker-high", "SFX"], ["ambience", "ambience", "tree", "Ambience"]]
    function read() { app.look("essentialSound.inspect", {}, (v) => { if (page) page.all = v }) }
    readonly property var watched: [app.sel, app.seq]
    onWatchedChanged: again.restart()
    Timer { id: again; interval: 60; onTriggered: page.read() }
    Component.onCompleted: read()
    function set(key, v, last) { app.live("essentialSound.set", { key: key, value: v }, last !== false); if (last !== false) again.restart() }
    component Amount: Item {
        id: am
        property string name
        property string at
        property var v: ({ on: false, amount: 0 })
        property real most: 10
        width: parent ? parent.width : 0; height: Theme.px(28)
        Toggle { id: tg; anchors.verticalCenter: parent.verticalCenter; on: am.v.on === true; Accessible.name: Theme.cap(am.name); onToggled: (v) => { tg.on = Qt.binding(() => am.v.on === true); page.set(am.at + ".on", v) } }
        SlideLine { anchors.left: tg.right; anchors.leftMargin: Theme.s2; width: parent.width - tg.width - Theme.s2; anchors.verticalCenter: parent.verticalCenter; opacity: am.v.on ? 1 : 0.5; name: am.name; nameW: Theme.px(82); from: 0; to: am.most; step: 0.1; value: am.v && am.v.amount || 0; format: (v) => v.toFixed(1); onMoved: (v) => page.set(am.at + ".amount", v, false); onDone: (v) => { page.set(am.at + ".amount", v); if (!am.v.on) page.set(am.at + ".on", true) } }
    }
    Item {
        visible: page.c === null
        width: parent.width; height: page.height * 0.6
        Column {
            anchors.centerIn: parent; width: parent.width - Theme.s4; spacing: Theme.s2
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "waveform"; size: Theme.px(28); color: Theme.textFaint }
            Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "Select an audio clip to edit its sound"; color: Theme.textMuted }
        }
    }
    Column {
        visible: page.c !== null
        width: parent.width
        spacing: Theme.s3
        Txt { width: parent.width; elide: Text.ElideMiddle; text: page.c ? page.c.name + (page.all.clips.length > 1 ? "   + " + (page.all.clips.length - 1) : "") : ""; textFormat: Text.PlainText; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsTitle }
        Choices { columns: 4; tall: true; model: page.kinds.map(k => ({ id: k[0], text: k[1], icon: k[2], on: page.kind === k[3] })); onPicked: (i, m) => page.app.run(m.on ? "essentialSound.clearType" : "essentialSound.setType", m.on ? {} : { type: m.id }, page.read) }
        Txt { visible: !page.kind.length; width: parent.width; wrapMode: Text.Wrap; text: "Choose an audio type to see its tools"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Column {
            visible: page.s !== null
            width: parent.width
            spacing: Theme.s3
            Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Presets"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(200); implicitHeight: Theme.px(26); options: Array.from(page.all.presets[page.kind] || []).map(x => x.name); current: page.s ? page.s.preset || "" : ""; onPicked: (i, v) => page.app.run("essentialSound.applyPreset", { preset: v }, page.read) } }
            Part {
                icon: "speaker-high"; text: "loudness"
                SlideLine { name: "level"; from: -40; to: 15; step: 0.1; resetTo: 0; value: page.s ? page.s.volume.level_db : 0; format: (v) => v.toFixed(1) + " dB"; onMoved: (v) => page.set("volume.levelDb", v, false); onDone: (v) => page.set("volume.levelDb", v) }
                SwitchLine { name: "mute"; on: page.s ? page.s.mute === true : false; onToggled: (v) => page.set("mute", v) }
                Item {
                    width: parent.width; height: Theme.px(30)
                    Txt { anchors.verticalCenter: parent.verticalCenter; text: page.s && page.s.loudness.measured_lufs !== null ? page.s.loudness.measured_lufs.toFixed(1) + " LUFS measured" : "Not measured yet"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    Button { anchors.right: parent.right; compact: true; icon: "magic-wand"; text: "auto-match"; tip: "match the target loudness for this audio type"; onClicked: page.app.run("essentialSound.autoMatch", {}, page.read) }
                }
            }
            Part {
                visible: page.has.indexOf("Repair") >= 0
                icon: "wrench"; text: "repair"
                Repeater { model: page.s ? [["reduce noise", "noise"], ["reduce rumble", "rumble"], ["remove hum", "dehum"], ["de-ess", "deess"], ["reduce reverb", "reverb"]] : []; delegate: Amount { required property var modelData; name: modelData[0]; at: "repair." + modelData[1]; v: page.s && page.s.repair[modelData[1]] || ({ on: false, amount: 0 }) } }
                Item { visible: page.s !== null && page.s.repair.dehum && page.s.repair.dehum.on === true; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Hum frequency"; font.pixelSize: Theme.fsSmall } Seg { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; raw: true; implicitHeight: Theme.px(26); model: [{ text: "50 Hz" }, { text: "60 Hz" }]; currentIndex: page.s && page.s.repair.hum_hz === 50 ? 0 : 1; onActivated: (i) => page.set("repair.humHz", i ? 60 : 50) } }
            }
            Part {
                visible: page.has.indexOf("Clarity") >= 0
                icon: "sparkle"; text: "clarity"
                Amount { name: "dynamics"; at: "clarity.dynamics"; v: page.s ? page.s.clarity.dynamics : ({}) }
                Amount { name: "EQ"; at: "clarity.eq"; v: page.s ? page.s.clarity.eq : ({}) }
                Item { visible: page.s !== null && page.s.clarity.eq.on === true; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "EQ preset"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(26); options: Array.from(page.all.eqPresets); current: page.s ? page.s.clarity.eq_preset : ""; onPicked: (i, v) => page.set("clarity.eqPreset", v) } }
                Amount { name: "enhance speech"; at: "clarity.enhance"; v: page.s ? page.s.clarity.enhance : ({}) }
            }
            Part {
                visible: page.has.indexOf("Creative") >= 0
                icon: "house-line"; text: "room"
                Amount { name: "echo"; at: "creative.reverb"; v: page.s ? page.s.creative.reverb : ({}) }
                Item { visible: page.s !== null && page.s.creative.reverb.on === true; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Reverb preset"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(190); implicitHeight: Theme.px(26); options: Array.from(page.all.reverbPresets); current: page.s ? page.s.creative.reverb_preset : ""; onPicked: (i, v) => page.set("creative.reverbPreset", v) } }
                Amount { visible: page.kind === "Ambience"; name: "width"; at: "creative.width"; v: page.s ? page.s.creative.width : ({}) }
            }
            Part {
                visible: page.has.indexOf("Ducking") >= 0
                icon: "arrows-in-line-vertical"; text: "ducking"
                SwitchLine { name: "duck under dialogue"; on: page.s ? page.s.ducking.enabled === true : false; onToggled: (v) => page.set("ducking.on", v) }
                SlideLine { name: "sensitivity"; nameW: Theme.px(96); from: 0; to: 10; step: 0.1; resetTo: 6; value: page.s ? page.s.ducking.sensitivity : 6; format: (v) => v.toFixed(1); onDone: (v) => page.set("ducking.sensitivity", v) }
                SlideLine { name: "reduction"; nameW: Theme.px(96); from: -40; to: 0; step: 0.5; resetTo: -15; value: page.s ? page.s.ducking.reduce_db : -15; format: (v) => v.toFixed(1) + " dB"; onDone: (v) => page.set("ducking.reduceDb", v) }
                SlideLine { name: "fade duration"; nameW: Theme.px(96); from: 0; to: 3; step: 0.05; resetTo: 0.8; value: page.s ? page.s.ducking.fade_s : 0.8; format: (v) => v.toFixed(2) + " s"; onDone: (v) => page.set("ducking.fadeS", v) }
                Button { compact: true; icon: "magic-wand"; text: "generate keyframes"; tip: "adds volume keyframes to the clip"; onClicked: page.app.run("essentialSound.generateDucking", {}, () => page.app.say("ducking keyframes added", "done")) }
            }
            Part {
                visible: page.has.indexOf("Duration") >= 0
                icon: "timer"; text: "remix"
                Txt { width: parent.width; wrapMode: Text.Wrap; text: "Remix changes the length of a song by shortening or repeating its middle"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Button { compact: true; icon: "music-notes"; text: "remix…"; onClicked: page.app.fill("clip.remix.properties") }
            }
            ListRow { icon: "floppy-disk"; text: "Save as preset…"; onClicked: page.app.rename("My sound", (n) => page.app.run("essentialSound.savePreset", { name: n }, () => { page.read(); page.app.say("saved as preset " + n, "done") })) }
            Repeater { model: Array.from(page.all.presets[page.kind] || []).filter(x => !x.builtin); delegate: ListRow { required property var modelData; icon: "stack"; text: modelData.name; onClicked: page.app.run("essentialSound.applyPreset", { preset: modelData.name }, page.read); tools: SmallButton { icon: "trash"; tip: "delete"; onClicked: page.app.run("essentialSound.deletePreset", { name: modelData.name }, page.read) } } }
            Part {
                visible: page.has.indexOf("Pan") >= 0
                icon: "arrows-horizontal"; text: "pan"
                SlideLine { name: "left to right"; from: -100; to: 100; bipolar: true; value: page.s ? page.s.pan.value : 0; onDone: (v) => { page.set("pan.value", v); if (!page.s.pan.enabled) page.set("pan.on", true) } }
            }
        }
    }
}
