import QtQuick
import Shade
import ShadeOffice

// How large the film is, how fast it runs, how it is heard.
PanelPage {
    id: page
    required property var app
    readonly property var q: app.seq
    readonly property var shapes: [["wide", 1920, 1080], ["4K", 3840, 2160], ["upright", 1080, 1920], ["square", 1080, 1080], ["portrait", 1080, 1350], ["cinema", 2048, 858]]
    function set(o) { app.run("sequence.settings", o) }
    Txt { visible: !page.q; width: parent.width; wrapMode: Text.Wrap; text: "No sequence is open"; color: Theme.textMuted }
    Column {
        visible: page.q !== null
        width: parent.width; spacing: Theme.s3
        Field { width: parent.width; text: page.q ? page.q.name || "" : ""; input.onEditingFinished: if (page.q && text.length && text !== page.q.name) page.set({ name: text }); onAccepted: page.app.back(true) }
        Part {
            icon: "frame-corners"; text: "video"
            Choices {
                columns: 3; faceH: Theme.px(62)
                model: page.shapes.map(z => ({ text: z[0], tip: z[1] + " × " + z[2], w: z[1], h: z[2], on: page.q !== null && page.q.w === z[1] && page.q.h === z[2] }))
                face: Component { Item { readonly property var m: parent && parent.m ? parent.m : ({ w: 1, h: 1 }); readonly property bool on: !!parent && parent.on === true; readonly property real k: Math.min((width - Theme.px(20)) / m.w, (height - Theme.px(18)) / m.h); anchors.fill: parent; Rectangle { anchors.centerIn: parent; width: Math.round(parent.m.w * parent.k); height: Math.round(parent.m.h * parent.k); radius: Theme.px(2); color: parent.on ? Theme.primary : Theme.soft(Theme.textPrimary, 0.7) } } }
                onPicked: (i, m) => page.set({ width: m.w, height: m.h, scaleMotion: true })
            }
            Item {
                width: parent.width; height: Theme.px(28)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Size"; font.pixelSize: Theme.fsSmall }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(4); NumBox { width: Theme.px(96); name: "width"; value: page.q ? String(page.q.w) : ""; onTyped: (n) => page.set({ width: Math.max(16, Math.min(16384, Math.round(n))), height: page.q.h }) } Txt { anchors.verticalCenter: parent.verticalCenter; text: "×"; color: Theme.textMuted } NumBox { width: Theme.px(96); name: "height"; value: page.q ? String(page.q.h) : ""; onTyped: (n) => page.set({ width: page.q.w, height: Math.max(16, Math.min(16384, Math.round(n))) }) } }
            }
            Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Frame rate"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(120); implicitHeight: Theme.px(26); options: ["23.976", "24", "25", "29.97", "30", "48", "50", "59.94", "60", "120"]; current: page.q ? String(page.q.fpsLabel).replace(/ fps/, "") : ""; onPicked: (i, v) => page.set({ fps: Number(v) }) } }
            SwitchLine { visible: page.q !== null && (page.q.base === 30 || page.q.base === 60); name: "drop-frame timecode"; on: page.q ? page.q.drop === true : false; onToggled: (v) => page.set({ dropFrame: v }) }
        }
        Part {
            id: cp
            icon: "palette"; text: "color"; fold: true; key: "film/working"
            readonly property string space: { const s = page.app.hasSeq ? page.app.seq.space || "" : ""; return /PQ/.test(s) ? "rec2100-pq" : /HLG/.test(s) ? "rec2100-hlg" : "rec709" }
            Choices { columns: 3; model: [["rec709", "normal", "Standard range, for all screens"], ["rec2100-hlg", "HLG", "HDR for broadcast"], ["rec2100-pq", "PQ", "HDR for cinema and streaming"]].map(x => ({ id: x[0], text: x[1], tip: x[2], raw: x[0] !== "rec709", on: cp.space === x[0] })); onPicked: (i, m) => page.app.run("sequence.colorSettings", { workingSpace: m.id }) }
            ListRow { icon: "sliders-horizontal"; text: "Color management…"; onClicked: page.app.fill("sequence.colorSettings") }
        }
        Part { icon: "speaker-high"; text: "audio"; Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Sample rate"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(120); implicitHeight: Theme.px(26); options: [44100, 48000, 88200, 96000].map(r => ({ text: r / 1000 + " kHz", value: r })); current: page.q ? page.q.rate / 1000 + " kHz" : ""; onPicked: (i, v) => page.set({ sampleRate: v }) } } }
        Part {
            icon: "magic-wand"; text: "sequence tools"; key: "film/whole"
            ListRow { icon: "device-mobile"; text: "Auto reframe…"; visible: page.app.byId["sequence.autoReframe"] !== undefined; onClicked: page.app.fill("sequence.autoReframe") }
            ListRow { icon: "copy"; text: "Duplicate sequence"; onClicked: page.app.begin("sequence.duplicate") ; visible: page.app.byId["sequence.duplicate"] !== undefined }
            ListRow { icon: "broom"; text: "Simplify sequence…"; onClicked: page.app.fill("sequence.simplify") }
            ListRow { icon: "speaker-high"; text: "Normalize mix"; onClicked: page.app.run("sequence.normalizeMixTrack", { db: 0 }) }
            ListRow { icon: "gauge"; text: "Render effects"; onClicked: page.app.run("sequence.renderEffectsInToOut") }
            ListRow { icon: "film-strip"; text: "Render entire sequence"; onClicked: page.app.run("sequence.renderInToOut") }
            ListRow { icon: "waveform"; text: "Render audio"; onClicked: page.app.run("sequence.renderAudio") }
            ListRow { icon: "arrows-merge"; text: "Join through edits"; onClicked: page.app.look("sequence.throughEdits", {}, (v) => v.length ? page.app.run("sequence.joinThroughEdits", { all: true }, () => page.app.say(v.length + " joined", "done")) : page.app.say("no through edits")) }
            ListRow { icon: "scissors"; text: "Create subsequence from in to out…"; onClicked: page.app.rename((page.q.name || "") + " part", (n) => page.app.run("sequence.makeSubsequence", { name: n }, () => page.app.say("added to media", "done"))) }
            ListRow { icon: "stamp"; text: "Save as sequence preset…"; onClicked: page.app.fill("sequence.savePreset"); visible: page.app.byId["sequence.savePreset"] !== undefined }
        }
    }
}
