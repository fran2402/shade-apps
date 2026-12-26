import QtQuick
import Shade
import ShadeOffice

// What is known about a medium; some of it can be written.
Column {
    id: b
    required property var app
    property var item: null
    property var fields: []
    readonly property int which: item ? item.id : 0
    readonly property var parts: { const o = []; for (const f of fields) if (f.name !== "Label") if (o.indexOf(f.section) < 0) o.push(f.section); return o }
    property var facts: []                  // of the file itself
    function look() {
        if (!which) return;
        const id = which, out = [], put = (n, v) => { if (v !== null && v !== undefined && String(v).length) out.push([n, String(v)]) };
        app.engine.ask("run", { id: "file.mediaProperties", params: { items: [id] } }, (l, e) => {
            const f = e.length || !b || b.which !== id ? null : Array.from(l || [])[0];
            if (!f) { if (b) b.facts = []; return }
            put("format", f.container);
            if (f.fileSize) put("size", f.fileSize > 1e9 ? (f.fileSize / 1e9).toFixed(2) + " GB" : (f.fileSize / 1e6).toFixed(1) + " MB");
            if (f.dataRateKbps) put("data rate", (f.dataRateKbps / 1000).toFixed(1) + " Mbit/s");
            put("start timecode", f.startTimecode);
            if (f.video) { put("video codec", f.video.codec); put("resolution", f.video.width + " × " + f.video.height + ", " + f.video.frameRateLabel + " fps"); put("pixel format", f.video.pixelFormat); if (f.video.alpha) put("alpha channel", "yes") }
            if (f.audio) { put("audio codec", f.audio.codec); put("sample rate", (f.audio.sampleRate / 1000) + " kHz, " + (f.audio.channels === 1 ? "mono" : f.audio.channels === 2 ? "stereo" : f.audio.channels + " channels")) }
            b.app.engine.ask("run", { id: "media.colorInfo", params: { item: id } }, (c, e2) => { if (!b || b.which !== id) return; if (!e2.length && c && f.video) put("color space", c.effectiveLabel + (c.assumed ? ", assumed" : "")); b.facts = out });
        });
    }
    function read() { look(); if (which) app.look("metadata.get", { item: which }, (v) => { if (b) b.fields = v.fields || [] }) }
    onItemChanged: read()
    Component.onCompleted: read()
    spacing: Theme.s2
    Thumb { width: parent.width; height: Math.round(width * 9 / 16); radius: Theme.rControl; app: b.app; item: b.item; tall: 180 }
    Txt { width: parent.width; elide: Text.ElideMiddle; text: b.item ? b.item.name : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
    Row { spacing: Theme.px(6); Button { compact: true; icon: "eye"; text: "open in source monitor"; onClicked: b.app.run("source.open", { item: b.which }) } Button { compact: true; icon: "sliders-horizontal"; text: "interpret footage…"; onClicked: b.app.fill("clip.interpretFootage", { items: [b.which] }) } }
    Part {
        visible: b.facts.length > 0
        icon: "file"; text: "file info"; key: "film/about/file"
        Repeater { model: b.facts; delegate: Item { id: fa; required property var modelData; width: parent.width; height: Theme.px(24); Txt { id: fn; anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(fa.modelData[0]); color: Theme.textMuted; font.pixelSize: Theme.fsSmall } Txt { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - fn.width - Theme.s2); elide: Text.ElideRight; text: fa.modelData[1]; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall } } }
    }
    Repeater {
        model: b.parts
        delegate: Part {
            id: part
            required property var modelData
            required property int index
            icon: "info"; text: b.app.us(modelData); fold: index > 0; key: "film/about/" + modelData
            Repeater {
                model: b.fields.filter(f => f.section === part.modelData && f.name !== "Label" && (f.editable || String(f.value).length))
                delegate: Item {
                    id: ln
                    required property var modelData
                    width: parent.width; height: Theme.px(28)
                    Txt { id: nm; anchors.verticalCenter: parent.verticalCenter; text: b.app.us(ln.modelData.name); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    Txt { visible: !ln.modelData.editable; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - nm.width - Theme.s2); elide: Text.ElideMiddle; text: String(ln.modelData.value); textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall }
                    Field { id: fl; visible: ln.modelData.editable; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Math.min(Theme.px(180), parent.width - nm.width - Theme.s2); implicitHeight: Theme.px(24); text: String(ln.modelData.value || ""); input.onEditingFinished: if (text !== String(ln.modelData.value || "")) b.app.run("metadata.set", { item: b.which, field: ln.modelData.id, value: text }, b.read); onAccepted: b.app.back(true) }
                }
            }
        }
    }
}
