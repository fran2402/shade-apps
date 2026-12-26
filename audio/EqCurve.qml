import QtQuick
import QtQuick.Shapes
import Shade
import ShadeOffice

// What an equalizer does to each frequency, with a handle for every band: drag for its frequency and gain, the
// wheel for its width, a double-click turns it on or off. Below it the settings of the band that is chosen.
Column {
    id: q
    required property var app
    property var fx: ({ id: "", params: [] })
    property var params: ({})
    signal put(var o, bool last)
    property int at: seven ? 3 : 0
    readonly property bool seven: fx.id === "eq_7band"
    property var held: ({})                 // what is being dragged
    function v(id) { if (held[id] !== undefined) return held[id]; if (params[id] !== undefined) return params[id]; const p = def(id); return p ? p["default"] : 0 }
    function def(id) { return Array.from(fx.params).find(p => p.id === id) || null }
    readonly property var bands: seven ? [
        { n: "1", name: "Low cut", f: "hpf_freq", q: "hpf_q", on: "hpf_on", kind: "hpf_type", slope: "hpf_slope" }, { n: "2", name: "Low shelf", f: "low_shelf_freq", g: "low_shelf_gain", q: "low_shelf_q", on: "low_shelf_on", kind: "low_shelf_type" },
        { n: "3", name: "Low mid", f: "low_mid_freq", g: "low_mid_gain", q: "low_mid_q", on: "low_mid_on" }, { n: "4", name: "Mid", f: "mid_freq", g: "mid_gain", q: "mid_q", on: "mid_on" }, { n: "5", name: "High mid", f: "high_mid_freq", g: "high_mid_gain", q: "high_mid_q", on: "high_mid_on" },
        { n: "6", name: "High shelf", f: "high_shelf_freq", g: "high_shelf_gain", q: "high_shelf_q", on: "high_shelf_on", kind: "high_shelf_type" }, { n: "7", name: "High cut", f: "lpf_freq", q: "lpf_q", on: "lpf_on", kind: "lpf_type", slope: "lpf_slope" }]
        : [{ n: "1", name: "Band", f: "freq", g: "gain", q: "q", on: "", kind: "type" }]
    readonly property var band: bands[Math.min(at, bands.length - 1)]
    function lit(b) { return !b.on || v(b.on) >= 0.5 }
    width: parent ? parent.width : 0
    spacing: Theme.px(3)

    // the size of a second-order section at w = 2 pi f / rate; k: peak, low, high (shelves), hp, lp, notch, bp
    function gainOf(k, f0, Q, db, rate) {
        const w0 = 2 * Math.PI * Math.min(f0, rate * 0.49) / rate, c = Math.cos(w0), al = Math.sin(w0) / (2 * Q), A = Math.pow(10, db / 40), r = 2 * Math.sqrt(A) * al;
        const s = k === "peak" ? [1 + al * A, -2 * c, 1 - al * A, 1 + al / A, -2 * c, 1 - al / A]
            : k === "low" ? [A * (A + 1 - (A - 1) * c + r), 2 * A * (A - 1 - (A + 1) * c), A * (A + 1 - (A - 1) * c - r), A + 1 + (A - 1) * c + r, -2 * (A - 1 + (A + 1) * c), A + 1 + (A - 1) * c - r]
            : k === "high" ? [A * (A + 1 + (A - 1) * c + r), -2 * A * (A - 1 + (A + 1) * c), A * (A + 1 + (A - 1) * c - r), A + 1 - (A - 1) * c + r, 2 * (A - 1 - (A + 1) * c), A + 1 - (A - 1) * c - r]
            : k === "hp" ? [(1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al] : k === "lp" ? [(1 - c) / 2, 1 - c, (1 - c) / 2, 1 + al, -2 * c, 1 - al]
            : k === "notch" ? [1, -2 * c, 1, 1 + al, -2 * c, 1 - al] : [al, 0, -al, 1 + al, -2 * c, 1 - al];
        return (f) => { const w = 2 * Math.PI * f / rate, c1 = Math.cos(w), c2 = Math.cos(2 * w), s1 = Math.sin(w), s2 = Math.sin(2 * w); const nr = s[0] + s[1] * c1 + s[2] * c2, ni = s[1] * s1 + s[2] * s2, dr = s[3] + s[4] * c1 + s[5] * c2, di = s[4] * s1 + s[5] * s2; return 10 * Math.log10(Math.max(1e-9, (nr * nr + ni * ni) / (dr * dr + di * di))) };
    }
    readonly property var filters: {
        const l = [], rate = app.rate, cut = (b, hp) => { if (!lit(b)) return; const f = v(b.f); if (v(b.kind) >= 0.5) { l.push(gainOf("notch", f, v(b.q), 0, rate)); return } const n = Math.round(v(b.slope)); if (n === 0 || n === 2) l.push((x) => { const k = hp ? f / x : x / f; return -10 * Math.log10(1 + k * k) }); const k = hp ? "hp" : "lp"; if (n === 1) l.push(gainOf(k, f, 0.7071, 0, rate)); if (n === 2) l.push(gainOf(k, f, 1, 0, rate)); if (n === 3) l.push(gainOf(k, f, 0.5412, 0, rate), gainOf(k, f, 1.3066, 0, rate)) };
        if (!seven) { const b = bands[0]; l.push(gainOf(["peak", "low", "high", "hp", "lp", "notch", "bp"][Math.round(v(b.kind))] || "peak", v(b.f), v(b.q), v(b.g), rate)); return l }
        cut(bands[0], true); cut(bands[6], false);
        for (const b of bands.slice(1, 6)) if (lit(b) && Math.abs(v(b.g)) > 0.01) { const shelf = b.kind && v(b.kind) < 0.5; l.push(gainOf(shelf ? (b.n === "2" ? "low" : "high") : "peak", v(b.f), shelf ? Math.min(2, v(b.q)) : v(b.q), v(b.g), rate)) }
        return l;
    }
    Rectangle {
        id: box
        width: parent.width; height: Theme.px(136)
        radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.28)
        border.width: 1; border.color: Theme.hair
        clip: true
        function xOf(f) { return width * Math.log(f / 20) / Math.log(1000) }
        function fAt(x) { return 20 * Math.pow(1000, Math.max(0, Math.min(1, x / width))) }
        function yOf(d) { return height / 2 - d / 26 * height / 2 }
        function dAt(y) { return Math.max(-24, Math.min(24, (height / 2 - y) / (height / 2) * 26)) }
        Repeater { model: [100, 1000, 10000]; delegate: Item { required property real modelData; x: Math.round(box.xOf(modelData)); height: box.height; Rectangle { width: 1; height: parent.height; color: Theme.hair } Txt { x: Theme.px(3); y: parent.height - height - 1; text: parent.modelData >= 1000 ? parent.modelData / 1000 + "k" : parent.modelData; color: Theme.textFaint; font.pixelSize: Theme.fsMicro } } }
        Repeater { model: [-12, 0, 12]; delegate: Item { required property real modelData; y: Math.round(box.yOf(modelData)); width: box.width; Rectangle { width: parent.width; height: 1; color: parent.modelData ? Theme.hair : Theme.line } Txt { x: Theme.px(3); y: 0; text: q.app.dB(parent.modelData, 0); color: Theme.textFaint; font.pixelSize: Theme.fsMicro } } }
        Shape {
            id: curve
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            readonly property string line: { const n = 90; let p = ""; for (let i = 0; i <= n; i++) { const x = box.width * i / n, f = box.fAt(x); let d = 0; for (const g of q.filters) d += g(f); p += (i ? "L" : "M") + x.toFixed(1) + " " + box.yOf(Math.max(-40, d)).toFixed(1) } return p }
            ShapePath { strokeColor: "transparent"; fillColor: Theme.soft(Theme.primary, 0.14); PathSvg { path: curve.line + "L" + box.width + " " + box.height / 2 + "L0 " + box.height / 2 + "Z" } }
            ShapePath { strokeColor: Theme.primary; strokeWidth: Math.max(1, Theme.px(1.8)); fillColor: "transparent"; PathSvg { path: curve.line } }
        }
        MouseArea {
            id: ba
            anchors.fill: parent
            hoverEnabled: true; preventStealing: true; cursorShape: near(mouseX, mouseY) >= 0 || pressed ? Qt.SizeAllCursor : Qt.ArrowCursor
            property bool went: false
            function where(b) { return [box.xOf(q.v(b.f)), b.g && (q.seven || q.v(b.kind) < 2.5) ? box.yOf(q.v(b.g)) : box.height / 2] }
            function near(x, y) { let best = Theme.px(16), n = -1; q.bands.forEach((b, i) => { const p = where(b), d = Math.hypot(p[0] - x, p[1] - y); if (d < best) { best = d; n = i } }); return n }
            property bool grabbed: false
            function vals(e) { const b = q.band, o = {}, p = q.def(b.f); o[b.f] = Math.round(Math.max(p.min, Math.min(p.max, box.fAt(e.x))) * 10) / 10; if (b.g) o[b.g] = Math.abs(box.dAt(e.y)) < 0.4 ? 0 : Math.round(box.dAt(e.y) * 10) / 10; if (b.on && !q.lit(b)) o[b.on] = 1; return o }
            onPressed: (e) => { const n = near(e.x, e.y); went = false; grabbed = n >= 0; if (n >= 0) q.at = n }
            onPositionChanged: (e) => { if (!pressed || !grabbed) return; went = true; const o = vals(e); q.held = o; q.put(o, false) }
            onReleased: (e) => { if (went && grabbed) { const o = vals(e); q.put(o, true); hold.restart() } }
            onDoubleClicked: (e) => { const n = near(e.x, e.y); if (n < 0) return; const b = q.bands[n], o = {}; if (b.on) o[b.on] = q.lit(b) ? 0 : 1; else o[b.g] = 0; q.put(o, true) }
            onWheel: (w) => { const n = near(w.x, w.y); if (n < 0) { w.accepted = false; return } const b = q.bands[n], p = q.def(b.q), o = {}; q.at = n; o[b.q] = Math.round(Math.max(p.min, Math.min(p.max, q.v(b.q) * Math.pow(1.002, w.pixelDelta.y || w.angleDelta.y))) * 100) / 100; q.held = o; q.put(o, false); wheelEnd.restart() }
        }
        Timer { id: hold; interval: 300; onTriggered: if (!ba.pressed) q.held = ({}) }
        Timer { id: wheelEnd; interval: 350; onTriggered: { q.put(q.held, true); hold.restart() } }
        Repeater {
            model: q.bands.length
            delegate: Rectangle {
                required property int index
                readonly property var b: q.bands[index]
                readonly property var p: { q.held; q.params; box.width; return ba.where(b) }
                x: p[0] - width / 2; y: p[1] - height / 2
                width: Theme.px(17); height: width; radius: width / 2
                color: index === q.at ? Theme.primary : Theme.solidRaised
                border.width: Theme.px(1.5); border.color: Theme.primary
                opacity: q.lit(b) ? 1 : 0.45
                Txt { anchors.centerIn: parent; text: parent.b.n; font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy; color: parent.index === q.at ? Theme.primaryInk : Theme.textPrimary }
            }
        }
    }
    Choices { visible: q.seven; width: parent.width; columns: 7; model: q.bands.map((b, i) => ({ text: b.n, tip: b.name, on: i === q.at })); onPicked: (i) => q.at = i }
    Repeater {
        model: q.shownParams.length
        delegate: ParamLine { required property int index; app: q.app; p: Object.assign({}, q.shownParams[index][1], { name: q.shownParams[index][0] }); value: q.v(p.id); onPut: (v, last) => { const o = {}; o[p.id] = v; q.put(o, last) } }
    }
    readonly property var shownParams: {
        const b = band, l = [], add = (n, id) => { const p = id ? def(id) : null; if (p) l.push([n, p]) };
        add(b.name, b.on); add("Type", b.kind); add("Frequency", b.f); add("Gain", b.g);
        if (!b.slope || v(b.kind) >= 0.5) add("Q", b.q); else add("Slope", b.slope);
        add("Input", "input_gain"); add("Output", "output_gain"); add("Phase invert", "invert");
        return l;
    }
}
