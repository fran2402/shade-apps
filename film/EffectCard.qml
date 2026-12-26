import QtQuick
import Shade
import ShadeOffice

// One effect of the clip: on or off, put back, masked, taken away; and what it is set to.
Column {
    id: c
    required property var app
    property var e: ({ i: 0, id: "", name: "", params: [], masks: [], on: true })
    property var page: null                 // where it stands among others, to change its place
    readonly property bool free: page !== null && page.movable(e) && page.mates(e).length > 1
    property var over: null                 // the one whose place it would take
    function shift(by) { const l = page.mates(e), n = l.findIndex(x => x.i === e.i) + by; if (n >= 0 && n < l.length) app.ask("effects.move", { clip: app.clip.id, from: e.i, to: l[n].i }) }
    property string title: app.us(e.title || e.name)
    property string icon: ({ motion: "=freetransform", opacity: "=opacity", time_remap: "gauge", volume: "speaker-high", channel_volume: "speaker-high", panner: "faders", graphic_text: "text-t", graphic_shape: "=basicshape" })[e.id] || (e.audio ? "waveform" : "magic-wand")
    property bool open: !Store.flag("film/shut/" + e.id, e.id === "time_remap" || e.id === "channel_volume")
    property var hide: []                   // settings that stand elsewhere
    readonly property var groups: {
        const v = {}, out = [], by = {};
        for (const p of e.params) v[p.id] = p.value;
        for (const p of e.params) {
            if (p.off || hide.indexOf(p.id) >= 0 || p.id === "scale_width" && v.uniform_scale !== false) continue;
            const m = /^([a-z]+2?)_/.exec(p.id);
            if (m && v[m[1]] === false || /^gradient_/.test(p.id) && v.fill_kind !== undefined && (v.fill_kind !== 1 || v.fill === false) || p.id === "fill_color" && v.fill_kind === 1) continue;
            const g = p.group || "";
            if (!by[g]) { by[g] = []; out.push({ name: g, list: by[g] }) }
            by[g].push(p);
        }
        return out;
    }
    readonly property bool grouped: groups.length > 1 && e.params.length > 10
    width: parent ? parent.width : 0
    spacing: Theme.px(4)
    property bool under: false              // and would come after it
    z: ha.pulled ? 5 : 0
    property bool aimed: false              // another one is held over it
    Rectangle { width: parent.width; height: c.aimed && !c.under ? Theme.px(2) : 1; color: c.aimed && !c.under ? Theme.primary : Theme.line
        Rectangle { visible: c.aimed && c.under; y: c.height; width: parent.width; height: Theme.px(2); color: Theme.primary } }
    Item {
        width: parent.width; height: Theme.px(28)
        opacity: ha.pulled ? 1 : c.e.on ? 1 : 0.55
        z: ha.pulled ? 2 : 0
        transform: Translate { y: ha.pulled ? ha.dy : 0 }
        Rectangle { visible: ha.pulled || c.free && ha.containsMouse; anchors.fill: parent; anchors.leftMargin: -Theme.px(4); anchors.rightMargin: -Theme.px(4); radius: Theme.rControl; color: ha.pulled ? Theme.solidRaised : Theme.inner; border.width: ha.pulled ? Theme.selOutline : 0; border.color: Theme.primary }
        Icon { id: ic; anchors.verticalCenter: parent.verticalCenter; name: c.icon; size: Theme.px(15); color: Theme.textMuted }
        Txt { x: ic.width + Theme.s2; anchors.verticalCenter: parent.verticalCenter; width: tools.x - x - Theme.px(4); elide: Text.ElideRight; text: c.title; textFormat: Text.PlainText; font.weight: Theme.wStrong }
        MouseArea {
            id: ha
            property real from: 0
            property real dy: 0
            property bool pulled: false
            anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: pulled ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            preventStealing: c.free
            onPressed: (m) => { from = mapToItem(c, m.x, m.y).y; dy = 0 }
            onPositionChanged: (m) => { if (!pressed || !c.free) return; const d = mapToItem(c, m.x, m.y).y - from; dy = d; if (Math.abs(d) > Theme.px(6)) pulled = true; if (pulled) { if (c.over) c.over.aimed = false; c.over = c.page.carry(c, dy); if (c.over) { c.over.under = c.over.y > c.y; c.over.aimed = true } } }
            onReleased: { if (!pulled) return; const o = c.over; if (o) { o.aimed = false; c.app.ask("effects.move", { clip: c.app.clip.id, from: c.e.i, to: o.e.i }) } c.over = null; Qt.callLater(() => { ha.pulled = false; ha.dy = 0 }) }
            onCanceled: { if (c.over) c.over.aimed = false; c.over = null; pulled = false; dy = 0 }
            onClicked: (m) => { if (pulled) return; if (m.button === Qt.RightButton) c.menu(m.x, m.y); else { c.open = !c.open; Store.setValue("film/shut/" + c.e.id, !c.open) } } }
        Row {
            id: tools
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            SmallButton { visible: !c.e.layer || true; icon: c.e.on ? "eye" : "eye-slash"; tip: c.e.on ? "disable" : "enable"; onClicked: c.app.run("effects.toggleEnabled", { clip: c.app.clip.id, index: c.e.i }) }
            SmallButton { id: dots; icon: "dots-three"; tip: "more"; onClicked: c.menu(dots.x + tools.x, height) }
        }
    }
    function menu(x, y) {
        const a = app, id = a.clip.id, i = e.i, pic = !e.audio;
        a.menuAt(c, x, y, [
            { text: "reset", icon: "arrow-counter-clockwise", run: () => a.run("effects.reset", { clip: id, index: i }) },
            { text: "save as preset…", icon: "floppy-disk", run: () => a.rename(c.title, (n) => a.run("presets.save", { clip: id, effects: [i], name: n }, () => a.say("saved as preset " + n, "done"))) },
            { text: "apply preset…", icon: "stack", run: () => a.look("presets.list", {}, (v) => { const l = Array.from(v.presets).filter(x => Array.from(x.effects).indexOf(e.name) >= 0); if (!l.length) { a.say("no presets for this effect"); return } a.menuAt(c, x, y, l.map(x => ({ text: x.name, raw: true, icon: "stack", run: () => a.run("presets.applyEffect", { preset: x.name, clip: id, index: i }) }))) }) },
            free ? { text: "move up", icon: "arrow-up", enabled: page.mates(e)[0].i !== i, run: () => c.shift(-1) } : undefined,
            free ? { text: "move down", icon: "arrow-down", enabled: page.mates(e)[page.mates(e).length - 1].i !== i, run: () => c.shift(1) } : undefined,
            pic && !e.layer && e.id !== "motion" && e.id !== "time_remap" ? { text: "ellipse mask", icon: "circle", run: () => c.mask("ellipse") } : undefined,
            pic && !e.layer && e.id !== "motion" && e.id !== "time_remap" ? { text: "rectangle mask", icon: "rectangle", run: () => c.mask("rectangle") } : undefined,
            e.fixed || e.layer ? undefined : null,
            e.fixed || e.layer ? undefined : { text: "delete", icon: "trash", run: () => a.run("effects.remove", { clip: id, index: i }) }]);
    }
    function mask(shape) { const a = app, id = a.clip.id, i = e.i; a.run("masks.add", { clip: id, effect: i, shape: shape }, () => a.look("masks.select", { clip: id, effect: i, mask: c.e.masks.length })) }
    Column {
        visible: c.open
        width: parent.width
        spacing: Theme.px(4)
        opacity: c.e.on ? 1 : 0.55
        Loader {
            active: c.e.id === "warp_stabilizer"
            visible: active; width: parent.width
            sourceComponent: Row { spacing: Theme.px(6); Button { visible: c.app.jobs.some(j => /stabili/i.test((j.kind || "") + (j.label || ""))); icon: "stop"; text: "stop"; onClicked: c.app.run("effects.stopStabilize", { clip: c.app.clip.id, effect: c.e.i }) } Button { icon: "crosshair"; kind: c.e.analyzed ? "plain" : "primary"; text: c.e.analyzed ? "stabilize again" : "stabilize"; onClicked: c.app.run("effects.stabilize", { clip: c.app.clip.id, effect: c.e.i, wait: false }) } }
        }
        Loader {
            active: c.e.id === "lumetri"
            visible: active; width: parent.width
            sourceComponent: ListRow { icon: "palette"; text: "Edit on the color page"; onClicked: { c.app.page = "color"; c.app.showPanel = true } }
        }
        Repeater {
            model: c.e.id === "lumetri" ? 0 : c.groups.length
            delegate: Column {
                id: gr
                required property int index
                readonly property var g: c.groups[index] || ({ name: "", list: [] })
                property bool shown: !c.grouped || !g.name.length || !Store.flag("film/shut/" + c.e.id + "/" + g.name, index > 1)
                width: parent.width
                spacing: Theme.px(3)
                Item {
                    visible: c.grouped && gr.g.name.length > 0
                    width: parent.width; height: Theme.px(26)
                    Txt { anchors.verticalCenter: parent.verticalCenter; text: c.app.us(gr.g.name); font.pixelSize: Theme.fsSmall; font.weight: Theme.wHeavy; color: Theme.textMuted }
                    Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: "caret-down"; size: Theme.px(10); color: Theme.textFaint; rotation: gr.shown ? 180 : 0 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { gr.shown = !gr.shown; Store.setValue("film/shut/" + c.e.id + "/" + gr.g.name, !gr.shown) } }
                }
                Repeater { model: gr.shown ? gr.g.list.length : 0; delegate: ParamLine { required property int index; app: c.app; effect: c.e.i; p: gr.g.list[index] || ({ id: "", name: "", kind: "" }); onPut: (v, last) => c.app.setParam(c.e.i, p.id, v, last) } }
            }
        }
        Repeater {
            model: c.e.masks.length
            delegate: MaskLine { required property int index; app: c.app; effect: c.e.i; m: c.e.masks[index] || ({ i: 0, name: "", feather: {}, opacity: {}, expansion: {} }) }
        }
    }
}
