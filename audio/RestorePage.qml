import QtQuick
import Shade
import ShadeOffice

// Taking out what doesn't belong in a recording: noise, hum, clicks, a single sound in the spectrum.
PanelPage {
    id: page
    required property var app
    property var d: Object.assign({ amount: 12, sensitivity: 6, smoothing: 3, base: 50, harmonics: 8, q: 30, depth: 40, clicks: 6, longest: 2, area: -12 }, Store.value("audio/restore", {}) || {})
    function put(o) { d = Object.assign({}, d, o); keep.restart() }
    Timer { id: keep; interval: 500; onTriggered: Store.setValue("audio/restore", page.d) }
    readonly property bool printed: typeof app.print_ === "number"
    component Line: SlideLine { width: parent ? parent.width : 0; nameW: Theme.px(104); parse: (n) => n.length ? n[0] : NaN }
    component Do: Button { compact: true; kind: "primary"; icon: "check"; text: "apply" }
    Part {
        icon: "=audionoisereduction"; text: "noise reduction"
        ListRow { icon: "=audionoiseprint"; text: page.printed ? "Noise print captured" : "Capture noise print"; note: page.app.ranged ? "From selection" : "Select a range with only noise first"; on: page.printed; onClicked: page.app.ask("print", {}, () => page.app.say("Noise print captured", "done")) }
        Line { name: "reduction"; from: 1; to: 48; step: 1; resetTo: 12; value: page.d.amount; format: (v) => Math.round(v) + " dB"; onDone: (v) => page.put({ amount: v }) }
        Line { name: "sensitivity"; from: 0; to: 24; step: 0.5; resetTo: 6; value: page.d.sensitivity; format: (v) => v.toFixed(1); onDone: (v) => page.put({ sensitivity: v }) }
        Line { name: "smoothing"; from: 0; to: 12; step: 1; resetTo: 3; value: page.d.smoothing; format: (v) => Math.round(v) + (Math.round(v) === 1 ? " band" : " bands"); onDone: (v) => page.put({ smoothing: Math.round(v) }) }
        Row { spacing: Theme.s2; topPadding: Theme.px(4)
            Do { enabled: page.printed; onClicked: page.app.restore({ kind: "noise", amount: page.d.amount, sensitivity: page.d.sensitivity, smoothing: page.d.smoothing }) }
            Button { compact: true; enabled: page.printed; icon: "=audionoiseprint"; text: "output noise only"; tip: "keep only the removed noise"; onClicked: page.app.restore({ kind: "noise", amount: page.d.amount, sensitivity: page.d.sensitivity, smoothing: page.d.smoothing, noiseOnly: true }) } }
    }
    Part {
        icon: "=audiohumremoval"; text: "hum removal"
        Item { width: parent.width; height: Theme.px(30); Txt { anchors.verticalCenter: parent.verticalCenter; text: "Frequency"; font.pixelSize: Theme.fsSmall } Seg { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; raw: true; model: [{ text: "50 Hz" }, { text: "60 Hz" }]; currentIndex: page.d.base === 60 ? 1 : 0; onActivated: (i) => page.put({ base: i ? 60 : 50 }) } }
        Line { name: "harmonics"; from: 1; to: 20; step: 1; resetTo: 8; value: page.d.harmonics; format: (v) => String(Math.round(v)); onDone: (v) => page.put({ harmonics: Math.round(v) }) }
        Line { name: "Q"; from: 5; to: 100; step: 1; resetTo: 30; value: page.d.q; format: (v) => String(Math.round(v)); onDone: (v) => page.put({ q: v }) }
        Line { name: "depth"; from: 3; to: 60; step: 1; resetTo: 40; value: page.d.depth; format: (v) => Math.round(v) + " dB"; onDone: (v) => page.put({ depth: v }) }
        Do { onClicked: page.app.restore({ kind: "hum", base: page.d.base, harmonics: page.d.harmonics, q: page.d.q, depth: page.d.depth }) }
    }
    Part {
        icon: "=audioclickremoval"; text: "click removal"
        Line { name: "sensitivity"; from: 1; to: 10; step: 0.5; resetTo: 6; value: page.d.clicks; format: (v) => v.toFixed(1); onDone: (v) => page.put({ clicks: v }) }
        Line { name: "maximum length"; from: 0.1; to: 10; step: 0.1; resetTo: 2; value: page.d.longest; format: (v) => v.toFixed(1) + " ms"; onDone: (v) => page.put({ longest: v }) }
        Do { onClicked: page.app.restore({ kind: "clicks", sensitivity: page.d.clicks, longest: page.d.longest }, (v) => page.app.say(v.clicks ? v.clicks + (v.clicks === 1 ? " click removed" : " clicks removed") : "No clicks found", v.clicks ? "done" : "info")) }
    }
    Part {
        icon: "=audiospectralrepair"; text: "spectral repair"
        readonly property var a: page.app.area
        ListRow { visible: page.app.area === null; icon: "=audiomarquee"; text: "Spectral marquee"; note: page.app.focused ? "Drag over a sound in the spectrum" : "Double-click a clip to open its spectrum"; on: page.app.tool === "marquee"; onClicked: { if (!page.app.focused) { const t = page.app.track; if (t && t.kind === "audio") page.app.focusOn(t.id) } page.app.spectral = true; page.app.tool = "marquee" } }
        FactLine { visible: page.app.area !== null; name: "Range"; value: page.app.area ? page.app.area.low + " – " + page.app.area.high + " Hz" : "" }
        Line { visible: page.app.area !== null; name: "gain"; from: -60; to: 24; step: 1; value: page.d.area; format: (v) => page.app.dB(v, 0) + " dB"; onDone: (v) => page.put({ area: v }) }
        Row {
            visible: page.app.area !== null
            spacing: Theme.s2; topPadding: Theme.px(4)
            function go(o) { const a = page.app.area; page.app.ask("restore", Object.assign({ tracks: [a.track] }, a, o)); page.app.area = null }
            id: areaDo
            Button { compact: true; kind: "primary"; icon: "=audiospectralrepair"; text: "repair"; tip: "rebuild from the sound before and after"; onClicked: areaDo.go({ kind: "heal" }) }
            Button { compact: true; icon: "=audiogain"; text: "gain"; tip: "apply gain to marked area"; onClicked: areaDo.go({ kind: "gain", db: page.d.area }) }
            Button { compact: true; icon: "trash"; text: "delete"; tip: "remove marked area (Delete)"; onClicked: areaDo.go({ kind: "gain" }) }
        }
    }
    Part {
        icon: "=audiostripsilence"; text: "silence"
        property real level: Store.number("audio/strip", -48)
        id: sil
        Line { name: "threshold"; from: -96; to: -10; step: 1; resetTo: -48; value: sil.level; format: (v) => page.app.dB(v, 0) + " dB"; onDone: (v) => { sil.level = v; Store.setValue("audio/strip", v) } }
        Button { compact: true; icon: "=audiostripsilence"; text: "strip silence"; tip: "remove parts below the threshold"; onClicked: page.app.onSelection(() => page.app.run("edit.strip_silence", { threshold_db: sil.level, min_length_ms: 300 })) }
    }
}
