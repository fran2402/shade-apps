import QtQuick
import Shade
import ShadeSettings

// PipeWire through pactl: outputs and inputs (default, volume, mute), every app playing now
// with its own volume, and the shell's sound options.
Page {
    id: page
    icon: "speaker-high"
    title: "Sound"
    sub: out ? out.description : "no output found"

    property var sinks: []
    property var sources: []
    property var streams: []
    property string defSink: ""
    property string defSource: ""
    readonly property var out: sinks.find(s => s.name === defSink) || sinks[0] || null
    readonly property var inp: sources.find(s => s.name === defSource) || null

    function pct(v) {
        if (!v) return 0;
        const ch = Object.keys(v);
        if (!ch.length) return 0;
        return Math.round(ch.reduce((a, k) => a + parseInt(v[k].value_percent), 0) / ch.length);
    }
    function load() {
        Sys.run(["pactl", "get-default-sink"], (c, o) => page.defSink = o.trim());
        Sys.run(["pactl", "get-default-source"], (c, o) => page.defSource = o.trim());
        Sys.run(["pactl", "-f", "json", "list", "sinks"], (c, o) => { try { page.sinks = JSON.parse(o); } catch (e) {} });
        Sys.run(["pactl", "-f", "json", "list", "sources"], (c, o) => { try { page.sources = JSON.parse(o).filter(s => !/\.monitor$/.test(s.name)); } catch (e) {} });
        Sys.run(["pactl", "-f", "json", "list", "sink-inputs"], (c, o) => { try { page.streams = JSON.parse(o); } catch (e) {} });
    }
    function devIcon(s) {
        const n = (s.name + " " + (s.description || "") + " " + ((s.properties || {})["device.form_factor"] || "")).toLowerCase();
        return /headset|headphone|bluez|airpods|buds/.test(n) ? "headphones" : /hdmi|displayport/.test(n) ? "monitor" : /mic|input/.test(n) ? "microphone" : "speaker-high";
    }
    Component.onCompleted: load()
    Timer { interval: 3000; running: true; repeat: true; onTriggered: page.load() }

    Band {
        Card { span: 2; title: "Output"; height: Theme.px(190)
            Ring { anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width; frac: page.out ? Math.min(1, page.pct(page.out.volume) / 100) : 0
                color: page.out && page.out.mute ? Theme.textFaint : Theme.primary; center: page.out ? (page.out.mute ? "muted" : page.pct(page.out.volume) + "%") : "–"; centerSub: "volume" } }
        Card { span: 6; title: "Playing now"; sub: "each app's own volume"; note: Ui.plural(page.streams.length, "stream"); height: Theme.px(190)
            BarChart { items: page.streams.map(s => ({ label: (s.properties && (s.properties["application.name"] || s.properties["media.name"])) || "app", value: page.pct(s.volume), hi: true, text: page.pct(s.volume) + "%" })); color: Theme.tertiary }
            Txt { anchors.centerIn: parent; visible: !page.streams.length; text: "nothing is playing"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption } }
        Card { span: 4; title: "Through"; sub: "where sound goes and comes from"; height: Theme.px(190)
            Column { anchors.fill: parent; spacing: Theme.s2
                Repeater { model: [["speaker-high", "out", page.out], ["microphone", "in", page.inp]]
                    Row { required property var modelData; width: parent.width; spacing: Theme.s2
                        Rectangle { width: Theme.px(34); height: width; radius: Theme.rControl; color: Theme.soft(Theme.primary, 0.14)
                            Icon { anchors.centerIn: parent; name: modelData[0]; size: Theme.px(16); color: Theme.primary } }
                        Column { width: parent.width - Theme.px(44); anchors.verticalCenter: parent.verticalCenter
                            Txt { width: parent.width; elide: Text.ElideRight; text: modelData[2] ? (modelData[2].description || modelData[2].name) : "none"; color: Theme.textPrimary; font.weight: Theme.wStrong }
                            Txt { text: modelData[2] ? (modelData[2].mute ? "muted" : page.pct(modelData[2].volume) + " %") + " · " + modelData[1] : ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption } } } } } }
    }

    Well {
        Row {
            width: parent.width
            spacing: Theme.s3
            Tile { icon: page.out ? page.devIcon(page.out) : "speaker-x"; size: Theme.px(44) }
            Column {
                width: parent.width - Theme.px(200)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(3)
                Txt { width: parent.width; elide: Text.ElideRight; text: page.out ? page.out.description : "–"; color: Theme.textPrimary; font.pixelSize: Theme.fsTitle; font.weight: Theme.wStrong }
                Txt { text: page.out ? (page.out.mute ? "muted" : page.pct(page.out.volume) + " %") + " · " + (page.out.sample_specification || "") : ""; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
            }
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            Slide {
                width: parent.width - mute.width - Theme.s2
                icon: page.out && page.out.mute ? "speaker-x" : "speaker-high"; text: "Output volume"
                from: 0; to: 150; value: page.out ? page.pct(page.out.volume) : 0
                format: (v) => Math.round(v) + " %"
                onMoved: (v) => Sys.run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", Math.round(v) + "%"])
            }
            Button { id: mute; kind: page.out && page.out.mute ? "primary" : "outline"; icon: "speaker-x"; text: "mute"
                anchors.verticalCenter: parent.verticalCenter
                onClicked: Sys.run(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"], page.load) }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "speaker-high"; text: "output"; context: page.sinks.length + " devices"
            Repeater {
                model: page.sinks
                delegate: SRow {
                    required property var modelData
                    readonly property bool on: modelData.name === page.defSink
                    clickable: !on; selected: on
                    icon: page.devIcon(modelData); iconColor: on ? Theme.primary : Theme.textMuted
                    text: modelData.description
                    sub: (on ? "in use · " : "") + page.pct(modelData.volume) + " %" + (modelData.mute ? " · muted" : "")
                    onClicked: Ui.run(["pactl", "set-default-sink", modelData.name], page.load)
                    Icon { visible: on; name: "check"; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
        Group {
            width: page.half
            icon: "microphone"; text: "input"; context: page.sources.length + " devices"
            Repeater {
                model: page.sources
                delegate: SRow {
                    required property var modelData
                    readonly property bool on: modelData.name === page.defSource
                    clickable: !on; selected: on
                    icon: "microphone"; iconColor: on ? Theme.primary : Theme.textMuted
                    text: modelData.description
                    sub: (on ? "in use · " : "") + page.pct(modelData.volume) + " %" + (modelData.mute ? " · muted" : "")
                    onClicked: Ui.run(["pactl", "set-default-source", modelData.name], page.load)
                    Icon { visible: on; name: "check"; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Slide {
                visible: page.inp !== null
                icon: page.inp && page.inp.mute ? "microphone-slash" : "microphone"; text: "Input level"
                from: 0; to: 100; value: page.inp ? page.pct(page.inp.volume) : 0
                format: (v) => Math.round(v) + " %"
                onMoved: (v) => Sys.run(["pactl", "set-source-volume", "@DEFAULT_SOURCE@", Math.round(v) + "%"])
            }
            SRow { icon: "microphone-slash"; text: "Mute the microphone"
                Toggle { on: page.inp ? page.inp.mute : false; onToggled: (v) => Sys.run(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", v ? "1" : "0"], page.load) } }
        }
    }

    Flow {
        width: parent.width
        spacing: page.gap
        Group {
            width: page.half
            icon: "sliders-horizontal"; text: "apps"; context: page.streams.length ? page.streams.length + " playing" : "nothing playing"
            Repeater {
                model: page.streams
                delegate: Slide {
                    required property var modelData
                    readonly property var p: modelData.properties || {}
                    icon: modelData.mute ? "speaker-x" : "speaker-high"
                    text: (p["application.name"] || p["media.name"] || "app") + (p["media.name"] && p["application.name"] ? " · " + p["media.name"] : "")
                    from: 0; to: 150; value: page.pct(modelData.volume)
                    format: (v) => Math.round(v) + " %"
                    onMoved: (v) => Sys.run(["pactl", "set-sink-input-volume", String(modelData.index), Math.round(v) + "%"])
                }
            }
            Note { visible: !page.streams.length; text: "Apps playing sound show up here, each with its own volume." }
        }
        Group {
            width: page.half
            icon: "bell"; text: "system sounds"
            SRow { icon: "bell"; text: "Notification sounds"; sub: "set the sound itself in Notifications"
                Toggle { on: Cfg.get("sound.notify", true); onToggled: (v) => Cfg.set("sound.notify", v) } }
            SRow { icon: "speaker-simple-high"; text: "Click when changing volume"
                Toggle { on: Cfg.get("sound.volumeFeedback", false); onToggled: (v) => Cfg.set("sound.volumeFeedback", v) } }
            SRow { icon: "battery-warning"; text: "Sound on low battery"
                Toggle { on: Cfg.get("sound.lowBattery", true); onToggled: (v) => Cfg.set("sound.lowBattery", v) } }
            SRow {
                icon: "equalizer"; text: "Volume step"; sub: "keys and scroll on the bar"
                Seg {
                    model: [{ text: "2 %" }, { text: "5 %" }, { text: "10 %" }]
                    currentIndex: [2, 5, 10].indexOf(Cfg.get("sound.step", 5))
                    onActivated: (i) => Cfg.set("sound.step", [2, 5, 10][i])
                }
            }
            SRow { icon: "sliders"; text: "Advanced mixer"; clickable: true; visible: Sys.has("pavucontrol")
                onClicked: Sys.detach(["pavucontrol"]) }
        }
    }
}
