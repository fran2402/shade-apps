import QtQuick
import Shade
import ShadeDevelop

// Taking things out of the photo: what to do with a spot, its size, and red eyes. The spots
// themselves are on the photo (HealOverlay). With one chosen the sliders are its own.
Column {
    id: p
    required property var app
    required property var develop
    readonly property var brush: app.healBrush
    readonly property var chosen: develop.spot >= 0 ? develop.spots[develop.spot] || null : null
    readonly property var modes: ["remove", "heal", "clone", "fill"]
    readonly property var says: ({ remove: "Fills the area from its surroundings.", heal: "Copies texture from another area and matches the color.",
                                   clone: "Copies another area unchanged.", fill: "Creates new content. Best for larger areas." })
    spacing: Theme.s2
    function put(key, v) { const b = Object.assign({}, brush); b[key] = v; app.healBrush = b }

    Section { width: parent.width; icon: "=toolremove"; text: "remove" }
    Seg {
        id: seg
        width: parent.width
        fill: true
        model: p.modes.map(m => ({ text: m })).concat([{ text: "red eye" }])
        onActivated: (i) => {
            const m = i === 4 ? "eye" : p.modes[i];
            p.put("mode", m);
            if (p.chosen && i < 4) p.develop.run("spot.update", { index: p.develop.spot, mode: m });
        }
        Binding { target: seg; property: "currentIndex"; value: p.brush.mode === "eye" ? 4 : p.modes.indexOf(p.chosen ? p.chosen.mode : p.brush.mode) }
    }
    Txt {
        x: Theme.px(6)
        width: parent.width - x
        wrapMode: Text.WordWrap
        text: p.brush.mode === "eye" ? "Drag from the center of the eye outward." : p.says[p.chosen ? p.chosen.mode : p.brush.mode] + " Click a spot or paint over an area."
        color: Theme.textMuted
    }
    Column {
        visible: p.brush.mode !== "eye"
        width: parent.width
        Repeater {
            model: [["size", "size", 1], ["feather", "feather", 0], ["opacity", "opacity", 0]]
            delegate: Knob {
                required property var modelData
                readonly property string key: modelData[0]
                readonly property bool isSize: key === "size"
                width: p.width
                name: modelData[1]
                from: isSize ? 2 : 0; to: isSize ? 200 : 100
                rest: isSize ? 20 : key === "feather" ? 50 : 100
                // (sizes are parts of the photo's long edge; here, thousandths)
                value: (p.chosen ? p.chosen[key] : p.brush[key]) * (isSize ? 1000 : 1)
                onBegan: if (p.chosen) p.develop.begin("Spot " + name)
                onChanged: (v) => { const n = isSize ? v / 1000 : v; if (p.chosen) p.develop.set("spot." + key, n); p.put(key, n) }
                onEnded: if (p.chosen) p.develop.end()
            }
        }
        Row {
            topPadding: Theme.s2
            spacing: Theme.px(6)
            Button { compact: true; visible: p.chosen !== null && p.chosen.mode !== "fill"; icon: "arrow-clockwise"; text: "new source"; onClicked: p.develop.run("spot.refreshSource", { index: p.develop.spot }) }
            Button { compact: true; visible: p.chosen !== null; icon: "trash"; text: "delete"; tip: "delete spot (Delete)"; onClicked: p.develop.run("spot.delete", { index: p.develop.spot }) }
        }
    }

    Item { width: 1; height: Theme.s1 }
    Section { width: parent.width; icon: "=straypoints"; text: "sensor dust" }
    Row {
        spacing: Theme.px(6)
        Button { compact: true; icon: "magic-wand"; text: "find dust"; tip: "find and heal dust spots"; onClicked: p.develop.run("spot.findDust", { add: true }) }
        Button { compact: true; icon: "eye"; text: "show spots"; checked: p.app.dust; tip: "high-contrast view of dust spots"; onClicked: p.app.dust = !p.app.dust }
    }
    Knob {
        visible: p.app.dust
        width: parent.width
        name: "threshold"; from: 0; to: 100; rest: 50
        value: p.app.dustLevel
        onChanged: (v) => p.app.dustLevel = v
    }

    Item { width: 1; height: Theme.s1 }
    Section {
        visible: p.develop.spots.length + p.develop.redEyes.length > 0
        width: parent.width
        icon: "list-plus"; text: "corrections"
        context: [p.develop.spots.length ? p.develop.spots.length + (p.develop.spots.length === 1 ? " spot" : " spots") : "", p.develop.redEyes.length ? p.develop.redEyes.length + (p.develop.redEyes.length === 1 ? " eye" : " eyes") : ""].filter(s => s).join(", ")
        IconButton {
            compact: true; icon: "trash"; tip: "delete all"
            onClicked: {
                p.develop.begin("Delete all corrections");
                for (let i = p.develop.spots.length - 1; i >= 0; i--) p.develop.run("spot.delete", { index: i });
                for (let i = p.develop.redEyes.length - 1; i >= 0; i--) p.develop.run("redeye.delete", { index: i });
                p.develop.end();
            }
        }
    }
}
