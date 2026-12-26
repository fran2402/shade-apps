import QtQuick
import Shade
import ShadeOffice

// What the chosen clip is set to: how long and how fast, what is written in it, where it lies in
// the picture, its effects. Or the chosen transition; or, of a medium, what is known about it.
PanelPage {
    id: p
    required property var app
    readonly property var it: app.hasClip ? app.clip : null
    readonly property var fade: !it && app.hasFade ? app.fade : null
    readonly property var medium: !it && !fade && app.sel.items.length ? Array.from(app.bins).find(b => !b.bin && b.id === app.sel.items[0]) || null : null
    readonly property var all: it ? Array.from(it.effects).filter(e => !e.fixed).concat(Array.from(it.effects).filter(e => e.fixed)) : []
    readonly property bool title: it !== null && it.kind === "title"
    readonly property var layers: all.filter(e => e.layer)
    readonly property int chosen: app.sel.layers.length ? app.sel.layers[0] : layers.length - 1
    readonly property var rest: all.filter(e => !e.layer && !e.essential)
    Item {
        visible: !p.it && !p.fade && !p.medium
        width: parent.width; height: p.height * 0.7
        Column {
            anchors.centerIn: parent; width: parent.width - Theme.s4
            spacing: Theme.s2
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "cursor-click"; size: Theme.px(28); color: Theme.textFaint }
            Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "Select a clip to edit its settings"; color: Theme.textMuted }
        }
    }

    // ── the clip itself
    Loader {
        active: p.it !== null; visible: active; width: parent.width
        sourceComponent: Column {
            spacing: Theme.px(6)
            Item {
                width: parent.width; height: Theme.px(40)
                Column {
                    width: parent.width - onOff.width - Theme.s2; anchors.verticalCenter: parent.verticalCenter
                    Txt { width: parent.width; elide: Text.ElideMiddle; text: p.it.name; textFormat: Text.PlainText; font.weight: Theme.wHeavy; font.pixelSize: Theme.fsTitle; MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onClicked: { const id = p.it.id; p.app.rename(p.it.name, (n) => p.app.run("clip.rename", { clip: id, name: n })) } } }
                    Txt { width: parent.width; elide: Text.ElideRight; text: p.app.us(p.it.type || "") + (p.app.sel.clips.length > 1 ? "   ·   one of " + p.app.sel.clips.length + " selected" : ""); color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
                }
                SmallButton { id: onOff; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: p.it.on === false ? "eye-slash" : "eye"; on: p.it.on === false; tip: p.it.on === false ? "enable" : "disable"; onClicked: p.app.run("clip.enable", {}) }
            }
            Item {
                width: parent.width; height: Theme.px(28)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Length"; font.pixelSize: Theme.fsSmall }
                ValueBox { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; name: "length"; text: p.app.long(p.it.d); onTyped: (n, t) => { const v = p.app.readTime(t, p.it.d, { fd: p.app.fd, base: p.app.seq.base, startFrame: 0 }); if (v >= p.app.fd) p.app.run("timeline.trim", { clip: p.it.id, edge: "out", mode: "regular", delta: Math.round(v - p.it.d), linked: p.app.switches.linked === true }) } }
            }
            SlideLine {
                visible: !/^(title|still|adjustment)$/.test(p.it.kind)
                name: "speed"; from: 10; to: 400; resetTo: 100
                value: Math.min(400, Math.abs(p.it.speed || 1) * 100)
                format: (v) => Math.round(v) + "%"
                onDone: (v) => p.app.run("clip.speedDuration", { speed: Math.max(1, Math.round(v)), reverse: p.it.rev === true, ripple: false })
            }
            SwitchLine { visible: !/^(title|still|adjustment)$/.test(p.it.kind); name: "reverse"; on: p.it.rev === true; onToggled: (v) => p.app.run("clip.speedDuration", { speed: Math.abs(p.it.speed || 1) * 100, reverse: v, ripple: false }) }
            Item { visible: p.it.video && Math.abs(Math.abs(p.it.speed || 1) - 1) > 0.001; width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Frame interpolation"; font.pixelSize: Theme.fsSmall } Drop { anchors.right: parent.right; width: Theme.px(170); implicitHeight: Theme.px(26); options: [{ text: "Repeat", value: "frameSampling" }, { text: "Blend", value: "frameBlending" }, { text: "Optical flow", value: "opticalFlow" }]; current: ({ FrameSampling: "Repeat", FrameBlending: "Blend", OpticalFlow: "Optical flow" })[p.it.blend] || ""; onPicked: (i, v) => p.app.run("clip.setTimeInterpolation", { mode: v }) } }
            SwitchLine { visible: !p.it.video && Math.abs(Math.abs(p.it.speed || 1) - 1) > 0.001; name: "maintain pitch"; on: p.it.pitch === true; onToggled: (v) => p.app.run("clip.speedDuration", { speed: Math.abs(p.it.speed || 1) * 100, reverse: p.it.rev === true, ripple: false, maintainPitch: v }) }
            SwitchLine { visible: p.it.video && !p.title && p.it.kind !== "adjustment"; name: "scale to frame size"; on: p.it.fit === true; onToggled: p.app.run("clip.scaleToFrameSize") }
            Item {
                visible: p.it.held === true; width: parent.width; height: Theme.px(30)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Freeze frame"; font.pixelSize: Theme.fsSmall }
                Drop { anchors.right: parent.right; width: Theme.px(170); implicitHeight: Theme.px(26); options: [{ text: "First frame", value: "in" }, { text: "Last frame", value: "out" }, { text: "The playhead", value: "playhead" }, { text: "Off", value: "" }]; current: "Custom frame"; onPicked: (i, v) => p.app.run("clip.frameHoldOptions", v.length ? { enabled: true, holdOn: v, holdFilters: p.it.holdFilters === true } : { enabled: false }) }
            }
            SwitchLine { visible: p.it.held === true; name: "hold effects"; on: p.it.holdFilters === true; onToggled: (v) => p.app.run("clip.frameHoldOptions", { enabled: true, holdFilters: v }) }
            ListRow { visible: p.it.remixed === true; icon: "music-notes"; text: "Remixed"; sub: "change…"; onClicked: p.app.fill("clip.remix.properties"); tools: SmallButton { icon: "arrow-counter-clockwise"; tip: "remove remix"; onClicked: p.app.run("clip.remix.revert") } }
            Item {
                id: loud
                property var peak: null
                readonly property var one: p.it.id
                onOneChanged: later.restart()
                Timer { id: later; interval: 60; onTriggered: loud.ask() }
                Component.onCompleted: ask()
                function ask() { peak = null; if (p.it && !p.it.video) p.app.look("clip.audioPeak", { clips: [p.it.id] }, (v) => { if (loud) loud.peak = v.peakDb }) }
                visible: !p.it.video; width: parent.width; height: Theme.px(30)
                Txt { anchors.verticalCenter: parent.verticalCenter; text: "Peak level" + (loud.peak !== null ? "  " + loud.peak.toFixed(1) + " dB" : ""); font.pixelSize: Theme.fsSmall }
                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(4)
                    Button { compact: true; icon: "speaker-high"; text: "normalize"; tip: "normalize peak to 0 dB"; onClicked: p.app.run("clip.audioGain", { mode: "normalizeMax", db: 0 }, loud.ask) }
                    Button { compact: true; icon: "waveform"; tip: "gain…"; onClicked: p.app.fill("clip.audioGain") } }
            }
            Row {
                visible: p.it !== null && p.it.video && !p.title
                width: parent.width; spacing: Theme.px(6)
                Button { compact: true; icon: "arrows-out"; text: "fill"; tip: "fill frame"; onClicked: p.app.run("clip.fillFrame") }
                Button { compact: true; icon: "arrows-in"; text: "fit"; tip: "fit to frame"; onClicked: p.app.run("clip.fitToFrame") }
                Button { compact: true; icon: "plus"; text: "effect"; onClicked: { p.app.library = "effects"; p.app.showLibrary = true; Store.setValue("film/effects", "video") } }
            }
            Button { visible: !p.it.video; compact: true; icon: "plus"; text: "effect"; onClicked: { Store.setValue("film/effects", "audio"); p.app.library = "effects"; p.app.showLibrary = true } }
        }
    }
    Loader { active: p.title; visible: active; width: parent.width; sourceComponent: TitlePart { app: p.app; layers: p.layers; chosen: p.chosen } }
    // the effects work from the first to the last: pulled by its name, one goes elsewhere among its kind
    function movable(e) { return !e.fixed && !e.layer && !e.essential }
    function mates(e) { return rest.filter(x => movable(x) && x.audio === e.audio) }
    function carry(card, dy) {
        const y = card.y + dy + Theme.px(14); let to = null;
        for (let i = 0; i < cards.count; i++) { const o = cards.itemAt(i); if (o !== card && movable(o.e) && o.e.audio === card.e.audio && y >= o.y && y < o.y + o.height + Theme.s3) to = o }
        return to;
    }
    Repeater { id: cards; model: p.rest.length; delegate: EffectCard { required property int index; page: p; app: p.app; e: p.rest[index] || ({ i: 0, id: "", name: "", params: [], masks: [], on: true }) } }

    // ── a transition
    Loader {
        active: p.fade !== null; visible: active; width: parent.width
        sourceComponent: Column {
            id: fd
            readonly property var f: p.fade
            function put(o, last) { p.app.live("sequence.setTransition", Object.assign({ transition: f.id }, o), last) }
            spacing: Theme.px(6)
            Txt { width: parent.width; elide: Text.ElideRight; text: p.app.us(fd.f.name); font.weight: Theme.wHeavy; font.pixelSize: Theme.fsTitle }
            SlideLine { name: "length"; from: 1; to: Math.max(75, fd.f.d / p.app.fd); step: 1; value: fd.f.d / p.app.fd; format: (v) => p.app.long(v * p.app.fd); parse: (n, t) => { const v = p.app.readTime(t, 0, { fd: p.app.fd, base: p.app.seq.base, startFrame: 0 }); return isNaN(v) ? NaN : v / p.app.fd } onDone: (v) => p.app.run("sequence.setTransition", { transition: fd.f.id, frames: Math.round(v) }) }
            Choices { columns: 3; model: [["start", "align-left", "end at cut", "End"], ["center", "align-center-horizontal", "center at cut", "Center"], ["end", "align-right", "start at cut", "Start"]].map(x => ({ icon: x[1], tip: x[2], id: x[0] === "start" ? "end" : x[0] === "end" ? "start" : "center", on: fd.f.align === x[3] })); onPicked: (i, m) => p.app.run("sequence.setTransition", { transition: fd.f.id, align: m.id }) }
            SwitchLine { name: "reverse"; on: fd.f.reverse === true; onToggled: (v) => p.app.run("sequence.setTransition", { transition: fd.f.id, reverse: v }) }
            Repeater { model: fd.f.params.length; delegate: ParamLine { required property int index; app: p.app; keyed: false; p: fd.f.params[index] || ({ id: "", name: "", kind: "" }); onPut: (v, last) => fd.put({ params: { [p.id]: v } }, last) } }
            Row { spacing: Theme.px(6); Button { compact: true; icon: "star"; text: "set as default"; onClicked: p.app.run("effects.setDefaultTransition", { effect: fd.f.effect }) } Button { compact: true; icon: "trash"; text: "delete"; onClicked: p.app.run("edit.clear") } }
        }
    }
    // ── a medium
    Loader { active: p.medium !== null; visible: active; width: parent.width; sourceComponent: About { app: p.app; item: p.medium } }
}
