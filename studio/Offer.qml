import QtQuick
import Shade
import ShadeOffice

// The controls of a tool, an adjustment, a filter or an effect, from what the engine says it can be
// set to: [{ key, at, name, from, to, step, unit, rest, kind, options, group }]. `values` has them as they are.
// changed(key, value, last): while a slider is dragged, and at its end.
Column {
    id: o
    required property var app
    property var set: []
    property var values: ({})
    signal changed(string key, var value, bool last)
    width: parent ? parent.width : 0
    spacing: Theme.px(5)
    // `tab`: only the controls of one are shown, and which one is chosen on top
    readonly property var tabs: { const l = []; for (const c of set) if (c.tab && l.indexOf(c.tab) < 0) l.push(c.tab); return l }
    property string tab: ""
    readonly property string open: tabs.indexOf(tab) >= 0 ? tab : tabs[0] || ""
    readonly property var shown: tabs.length ? set.filter(c => !c.tab || c.tab === open) : set
    function put(c, v, last) {
        if (c.at === undefined) { changed(c.key, v, last); return }
        const own = values ? values[c.key] : null;
        const all = typeof c.at === "string" ? Object.assign({}, own || {}) : Array.from(own || [0, 0, 0]);
        all[c.at] = v;
        changed(c.key, all, last);
    }
    function of(c) {
        const v = values ? values[c.key] : undefined, w = v !== undefined && v !== null && c.at !== undefined ? v[c.at] : v;
        return w === undefined || w === null ? c.rest : w;
    }
    // the sliders of one thing start under each other, however long their names
    FontMetrics { id: fm; font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wBody }
    readonly property real nameW: {
        let w = Theme.px(68);
        for (const c of shown) if (!c.kind || c.kind === "size" || c.kind === "list") w = Math.max(w, fm.advanceWidth(Theme.cap(c.name)) + Theme.px(10));
        return Math.min(w, width * 0.45);
    }
    Loader { width: parent.width; active: o.tabs.length > 0; visible: active; sourceComponent: Drop { implicitHeight: Theme.px(28); searchable: false; options: o.tabs.map(t => Theme.cap(t)); current: Theme.cap(o.open); onPicked: (i) => o.tab = o.tabs[i] } }
    Repeater {
        model: o.shown.length
        delegate: Column {
            id: row
            required property int index
            readonly property var c: o.shown[index] || ({})
            readonly property var v: o.of(c)
            width: o.width
            spacing: Theme.px(5)
            Label { visible: !!row.c.group; name: row.c.group || "" }
            Loader {
                width: parent.width
                sourceComponent: ({ size: size, "switch": onOff, choice: choice, color: color, list: list, number: number, pattern: pattern })[row.c.kind] || line
            }
            Component {
                id: line
                SlideLine {
                    app: o.app
                    name: row.c.name
                    nameW: o.nameW
                    from: row.c.from; to: row.c.to; step: row.c.step || 1
                    resetTo: row.c.rest === undefined ? NaN : row.c.rest
                    readonly property int places: step >= 1 ? 0 : step >= 0.1 ? 1 : step >= 0.01 ? 2 : 3
                    format: (v) => (Number(v.toFixed(places)) || 0) + (row.c.unit || "")
                    bipolar: from < 0 && to > 0
                    value: Number(row.v) || 0
                    onMoved: (v) => o.put(row.c, v, false)
                    onDone: (v) => o.put(row.c, v, true)
                }
            }
            Component {
                id: size
                SizeLine {
                    app: o.app
                    name: row.c.name
                    nameW: o.nameW
                    looks: ""
                    unit: " px"
                    most: 5000
                    sizes: [1, 2, 3, 4, 5, 6, 8, 10, 13, 16, 20, 25, 30, 40, 50, 65, 80, 100, 130, 160, 200, 250, 300, 400, 500, 700, 1000]
                    size: Number(row.v) || 1
                    set: (v) => [":opt", { key: row.c.key, value: v }]
                }
            }
            Component {
                id: list
                Item {
                    height: Theme.px(28)
                    Txt { anchors.verticalCenter: parent.verticalCenter; width: o.nameW; elide: Text.ElideRight; text: Theme.cap(row.c.name); font.pixelSize: Theme.fsSmall }
                    Drop {
                        x: o.nameW; width: parent.width - x; implicitWidth: 0; implicitHeight: Theme.px(28)
                        options: row.c.options.map(p => Theme.cap(p.text))
                        current: { const p = row.c.options.find(p => p.value === row.v); return p ? Theme.cap(p.text) : "" }
                        onPicked: (i) => o.put(row.c, row.c.options[i].value, true)
                    }
                }
            }
            Component { id: number; NumBox { name: row.c.name + (row.c.unit ? "," + row.c.unit : ""); value: row.v === undefined || row.v === null ? "–" : String(+Number(row.v).toFixed(3)); onTyped: (v) => o.put(row.c, v, true) } }
            Component {
                id: pattern
                Item {
                    height: Theme.px(28)
                    Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(row.c.name); font.pixelSize: Theme.fsSmall }
                    Drop {
                        x: o.nameW; width: parent.width - x; implicitWidth: 0; implicitHeight: Theme.px(28)
                        options: o.app.patterns.map(p => p.name)
                        current: { const p = o.app.patterns.find(p => p.id === row.v || p.name === row.v); return p ? p.name : o.app.patterns.length ? o.app.patterns[0].name : "" }
                        onPicked: (i) => o.put(row.c, o.app.patterns[i].id, true)
                    }
                }
            }
            Component { id: onOff; SwitchLine { name: row.c.name; on: row.v === true; onToggled: (v) => o.put(row.c, v, true) } }
            Component {
                id: choice
                Item {
                    height: Theme.px(28)
                    Txt { id: cn; anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(row.c.name); font.pixelSize: Theme.fsSmall }
                    Seg {
                        id: seg
                        visible: row.c.options.length < 4
                        x: Math.max(o.nameW, cn.width + Theme.s2)
                        width: parent.width - x
                        implicitHeight: Theme.px(28)
                        fill: true
                        model: row.c.options
                        onActivated: (i) => o.put(row.c, row.c.options[i].value, true)
                        Binding { target: seg; property: "currentIndex"; value: row.c.options.findIndex(x => x.value === row.v) }
                    }
                }
            }
            Component { id: color; ColorLine { app: o.app; name: row.c.name; current: typeof row.v === "string" ? row.v : ""; onPicked: (v, last) => o.put(row.c, v, last) } }
        }
    }
}
