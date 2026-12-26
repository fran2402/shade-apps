import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The filters as recipe.js lists them: a choice each, and what is typed where the choice is "custom".
PanelPage {
    id: g
    required property var app
    readonly property var p: app.out && !R.isFf(app.out.p) ? app.out.p : ({})
    function put(k, v) { const o = {}; o[k] = v; app.put(o) }
    Repeater {
        model: R.filters
        delegate: Part {
            id: part
            required property var modelData
            icon: modelData.icon; text: modelData.name; key: "encode/" + modelData.name
            Repeater {
                model: part.modelData.lines
                delegate: Column {
                    id: l
                    required property var modelData
                    // [field, name, choices (or choices by another field's value), field of the typed one, that other field]
                    readonly property string under: modelData[4] ? g.p[modelData[4]] || "off" : ""
                    readonly property var from: Array.from((modelData[4] ? modelData[2][under] : modelData[2]) || [])
                    readonly property var now: g.p[modelData[0]]
                    visible: from.length > 0
                    width: parent ? parent.width : 0
                    spacing: Theme.px(4)
                    Pick { name: l.modelData[1]; from: l.from; now: l.now; onPicked: (v) => { if (l.modelData[0] === "PictureDenoiseFilter" && v === "bm3d" && ["medium", "strong"].indexOf(g.p.PictureDenoisePreset) < 0) g.app.put({ PictureDenoiseFilter: v, PictureDenoisePreset: "medium" }); else if (/Filter$/.test(l.modelData[0]) && l.modelData[0] !== "PictureDenoiseFilter") { const o = {}; o[l.modelData[0]] = v; o[l.modelData[0].replace("Filter", "Tune")] = "none"; if (l.modelData[0] === "PictureDeinterlaceFilter") { delete o.PictureDeinterlaceTune; o.PictureDeinterlacePreset = "default" } g.app.put(o) } else g.put(l.modelData[0], v) } }
                    Field { visible: l.now === "custom" && !!l.modelData[3]; width: parent.width; placeholder: "option=value:option=value"; text: l.modelData[3] ? g.p[l.modelData[3]] || "" : ""; onAccepted: g.put(l.modelData[3], text.trim()); input.onActiveFocusChanged: if (!input.activeFocus && l.modelData[3] && text.trim() !== (g.p[l.modelData[3]] || "")) g.put(l.modelData[3], text.trim()) }
                }
            }
            SwitchLine { visible: part.modelData.name === "Color"; name: "grayscale"; on: g.p.VideoGrayScale === true; onToggled: (v) => g.app.put({ VideoGrayScale: v }) }
            Txt { visible: part.modelData.name === "Color" && g.app.job !== null && g.app.job.src.hdr !== ""; width: parent ? parent.width : 0; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "This video is " + (g.app.job ? g.app.job.src.hdr : "") + ". It stays HDR with a 10-bit codec; convert to BT.709 for SDR screens." }
        }
    }
}
