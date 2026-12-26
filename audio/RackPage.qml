import QtQuick
import Shade
import ShadeOffice

// The effects a track is played through, from the first to the last, and where else it is sent.
PanelPage {
    id: page
    required property var app
    readonly property var t: app.track
    readonly property var inserts: t ? Array.from(t.inserts) : []
    readonly property var free: { const l = []; for (let i = 0; i < 10; i++) if (!inserts.some(x => x.slot === i)) l.push(i); return l }
    // the list is by place, the engine by slot: the one at `from` goes where `to` is, those between move up
    function shift(from, to) {
        const s = inserts.map(i => i.slot), l = [], d = to > from ? 1 : -1;
        for (let i = from; i !== to; i += d) l.push({ id: "mix.insert_move", params: { track: t.id, from: s[i], to: s[i + d] } });
        app.ask("all", { list: l });
    }
    Part {
        icon: "=audiorack"; text: page.t ? page.t.name : "effects rack"
        tools: Row {
            SmallButton { visible: page.inserts.length > 1; icon: "power"; on: page.inserts.some(i => i.on); tip: page.inserts.some(i => i.on) ? "bypass all" : "enable all"; onClicked: { const off = page.inserts.some(i => i.on); page.app.ask("all", { list: page.inserts.map(i => ({ id: "mix.insert_bypass", params: { track: page.t.id, slot: i.slot, value: off } })) }) } }
            SmallButton { id: plus; enabled: page.t !== null && page.free.length > 0; icon: "plus"; tip: "add effect"; onClicked: page.app.showEffects() }
        }
        Hollow { visible: !page.inserts.length; icon: "=audiorack"; text: "No effects on this track. Effects in the rack play in real time and can be changed at any time."; Button { icon: "plus"; text: "add effect"; onClicked: page.app.showEffects() } }
        Repeater { model: page.inserts.length; delegate: EffectCard { required property int index; app: page.app; t: page.t; i: page.inserts[index] || ({ slot: 0, plugin: "", params: {}, on: true, info: null }); nth: index; count: page.inserts.length; onMoveTo: (n) => page.shift(index, n) } }
    }
    Part {
        visible: page.t !== null && page.t.kind !== "master"
        icon: "=audiobus"; text: "sends"
        tools: SmallButton { id: sp; icon: "plus"; tip: "add send"; onClicked: page.app.menuAt(sp, 0, height, Array.from(page.app.song.busses).map(b => ({ text: b.name, raw: true, icon: "=audiobus", run: () => page.send(b.name) })).concat([page.app.song.busses.length ? null : undefined, { text: "new bus track", icon: "plus", run: () => { const id = page.t.id; page.app.addBus((n) => page.app.run("mix.send", { track: id, slot: page.nextSend(), bus: n, level_db: -6 }, () => page.app.select({ tracks: [id] }))) } }]).filter(x => x !== undefined)) }
        Txt { visible: !!page.t && !page.t.sends.length; text: "No sends"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.t ? page.t.sends.length : 0
            delegate: Column {
                id: sd
                required property int index
                readonly property var s: page.t && page.t.sends[index] || ({ slot: 0, bus: "", level: 0, mute: false, pre: false })
                width: parent.width
                SlideLine { width: parent.width; name: sd.s.bus; from: 0; to: 1; step: 0.001; resetTo: page.app.faderPos(0); value: page.app.faderPos(sd.s.level); format: (k) => page.app.dB(page.app.faderDb(k)); parse: (n) => n.length ? page.app.faderPos(n[0]) : NaN; onMoved: (k) => page.level(sd.s, k, false); onDone: (k) => page.level(sd.s, k, true) }
                SwitchLine { name: "pre-fader"; on: sd.s.pre === true; onToggled: (v) => page.app.run("mix.send_level", { track: page.t.id, slot: sd.s.slot, pre_fader: v }) }
                ListRow { icon: "trash"; text: "Remove send"; onClicked: page.app.run("mix.send_remove", { track: page.t.id, slot: sd.s.slot }) }
            }
        }
    }
    function nextSend() { for (let i = 0; i < 10; i++) if (!t.sends.some(s => s.slot === i)) return i; return 0 }
    function send(bus) { app.run("mix.send", { track: t.id, slot: nextSend(), bus: bus, level_db: -6 }) }
    function level(s, k, last) { app.live("mix.send_level", { track: t.id, slot: s.slot, db: app.faderDb(k) }, last) }
}
