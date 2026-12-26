import QtQuick
import Shade

// A table that turns colors into others, by name, or from a file.
Drop {
    id: d
    required property var app
    property var luts: ({ builtin: [], library: [] })
    property bool input: false
    function nameOf(r) { const l = all.find(l => r.length && (l.ref === r || "lib:" + l.id === r)); return l ? l.name : r.length ? app.fileName(r) : "" }
    signal use(string ref)
    signal file(string path)
    readonly property var all: Array.from(luts.builtin).filter(l => !input || l.input).concat(Array.from(luts.library || []))
    implicitHeight: Theme.px(26)
    placeholder: input ? "none" : "none"
    options: [{ text: input ? "None" : "None", value: "" }].concat(all.map(l => ({ text: l.name, value: l.ref || "lib:" + l.id }))).concat([{ text: "Load LUT file…", value: "…" }, { text: "Manage LUTs…", value: "=" }])
    // tables one brought in stay in the list for every film
    function list() {
        const a = app, own = Array.from(luts.library || []), here = all.find(l => nameOf(current) === l.name || l.name === current);
        a.menuAt(d, 0, height, [{ text: "add LUT…", icon: "plus", run: () => a.chooseOne("choose a LUT", "add", "LUT files", ["*.cube", "*.3dl"], (f) => a.run("lut.import", { path: f }, () => { d.changed(); a.say(a.fileName(f) + " added", "done") })) },
            { text: "export current LUT…", icon: "export", enabled: !!here, run: () => a.chooseSave("export LUT", here.name.replace(/\//g, "-") + ".cube", ["*.cube"], (f) => a.run("lut.export", { lut: here.ref || "lib:" + here.id, path: f }, () => a.say("saved", "done"))) }]
            .concat(own.length ? [null] : []).concat(own.map(l => ({ text: "remove " + l.name, icon: "trash", run: () => a.run("lut.remove", { id: l.id }, () => d.changed()) }))));
    }
    signal changed()
    onPicked: (i, v) => { if (v === "=") Qt.callLater(d.list); else if (v === "…") app.chooseOne("choose a LUT", "use", "LUT files", ["*.cube", "*.3dl", "*.look", "*.lut"], (f) => d.file(f)); else d.use(v) }
}
