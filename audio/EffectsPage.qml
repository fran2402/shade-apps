import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Everything that can be done to sound. One opens with its settings: applied, it changes the selection itself;
// in the rack it is played over the track and can be changed later.
Item {
    id: p
    required property var app
    property string words
    property string open: ""                // the effect that is open
    property var given: ({})                // its settings, as far as they were touched
    readonly property string wanted: app.wanted
    onWantedChanged: if (wanted.length) { find.text = ""; given = ({}); open = wanted; const v = view; Qt.callLater(() => { p.app.wanted = ""; v.positionViewAtIndex(Math.max(0, p.lines.findIndex(l => l.e && l.e.id === p.open)), ListView.Center) }) }
    Component.onCompleted: wantedChanged()
    readonly property var order: ["Eq", "Dynamics", "Reverb", "Delay", "Modulation", "Harmonic", "PitchShift", "Other", "Dither"]
    readonly property var skip: ["gain", "invert", "signal_generator"]        // stand above by what they do to a selection
    readonly property var lines: {
        const q = words.trim().toLowerCase(), out = [], fits = (n, k) => !q.length || (n + " " + k).toLowerCase().indexOf(q) >= 0;
        const group = (name, l) => { if (l.length) { out.push({ head: name }); for (const e of l) out.push({ e: e }) } };
        const own = app.offline;
        for (const k of ["Amplitude", "Time and pitch", "Generate"]) group(k, own.filter(o => o.kind === k && fits(o.name, k)));
        for (const k of order) { const n = app.kinds[k]; group(Theme.cap(n[0]), app.effects.filter(e => e.category === k && skip.indexOf(e.id) < 0 && fits(e.name, n[0])).map(e => ({ id: e.id, name: e.name, icon: n[1], params: e.params, rack: true, use: e.offline !== false, category: k }))) }
        group("Plug-ins", app.hosted.filter(e => fits(e.name, "plug-in " + (e.vendor || ""))).map(e => ({ id: e.id, name: e.name, icon: "plug", params: [], rack: true, use: false, sub: e.vendor || "" })));
        return out;
    }
    function use(e) { app.useEffect(e, given) }
    function rack(e) {
        const t = app.track, free = t ? [0, 1, 2, 3, 4, 5, 6, 7, 8, 9].find(i => !t.inserts.some(x => x.slot === i)) : undefined;
        if (!t) { app.say("Add a track first", "warn"); return }
        if (free === undefined) { app.say("The effects rack is full (10 effects)", "warn"); return }
        app.run("mix.insert", { track: t.id, slot: free, plugin: e.id, params: e.id === open ? given : {} }, () => { app.openPage("rack") });
    }
    Field { id: find; x: Theme.s3; y: Theme.s1; width: parent.width - 2 * x; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search effects"; onTextChanged: p.words = text; onEscaped: { text = ""; p.app.back(true) } }
    ListView {
        id: view
        anchors.top: find.bottom; anchors.topMargin: Theme.px(4); anchors.bottom: parent.bottom
        x: Theme.s2; width: parent.width - 2 * x
        clip: true
        model: p.lines.length
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: Theme.px(400)
        SmoothScroll { flickable: view }
        C.ScrollBar.vertical: Scroll {}
        delegate: Column {
            id: d
            required property int index
            readonly property var l: p.lines[index] || ({ head: "" })
            readonly property var e: l.e || ({ id: "", name: "", icon: "", params: [], rack: false, use: false })
            readonly property bool wide: !!l.e && p.open === e.id
            width: view.width
            Label { visible: !!d.l.head; x: Theme.s2; topPadding: d.index ? Theme.s3 : Theme.px(4); bottomPadding: Theme.px(3); name: d.l.head || "" }
            ListRow {
                visible: !!d.l.e
                width: parent.width
                icon: d.e.icon; text: d.e.name; sub: d.e.sub || ""; on: d.wide
                onClicked: { p.given = ({}); p.open = d.wide ? "" : d.e.id }
                onDoubleClicked: if (d.e.rack) p.rack(d.e); else p.use(d.e)
                tools: Row {
                    SmallButton { visible: d.e.rack; icon: "=audiorack"; tip: "add to rack"; onClicked: p.rack(d.e) }
                    SmallButton { visible: d.e.use; icon: "check"; tip: "apply to selection"; onClicked: p.use(d.e) }
                }
            }
            Loader {
                active: d.wide
                visible: active
                x: Theme.s2; width: parent.width - 2 * x
                sourceComponent: Column {
                    topPadding: Theme.px(4); bottomPadding: Theme.s2
                    spacing: Theme.px(3)
                    Loader { width: parent.width; active: /^eq_[17]band$/.test(d.e.id); visible: active; sourceComponent: EqCurve { app: p.app; fx: d.e; params: p.given; onPut: (o) => p.given = Object.assign({}, p.given, o) } }
                    Repeater { model: /^eq_[17]band$/.test(d.e.id) ? 0 : d.e.params.length; delegate: ParamLine { required property int index; app: page_.app; p: d.e.params[index]; all: d.e.params; value: page_.given[p.id]; readonly property var page_: view.parent; onPut: (v) => { const o = {}; o[p.id] = v; page_.given = Object.assign({}, page_.given, o) } } }
                    Item { width: 1; height: Theme.px(3) }
                    Row {
                        spacing: Theme.s2
                        Button { visible: d.e.use; compact: true; kind: d.e.rack ? "plain" : "primary"; icon: "check"; text: "apply"; tip: "apply to selection"; onClicked: p.use(d.e) }
                        Button { visible: d.e.rack; compact: true; kind: "primary"; icon: "=audiorack"; text: "add to rack"; tip: p.app.track ? "add to rack: " + p.app.track.name : "add to rack"; onClicked: p.rack(d.e) }
                    }
                }
            }
        }
    }
    Txt { visible: !p.lines.length; anchors.centerIn: view; text: "No matching effects"; color: Theme.textMuted }
}
