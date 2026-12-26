import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice
import ShadeStudio

// Everything the program can do, by its name: tools, pages, filters, and each command of both engines.
// What can't be done now stands last and says why.
Popup {
    id: f
    required property var app
    property var every: []
    property int at: 0
    readonly property var recent: Store.list("studio/found")
    // (made while it is open: closed, every change of the document would make it again)
    readonly property var ours: visible ? own() : []
    function own() {
        const a = app, out = [];
        const add = (text, sub, icon, run, key) => out.push({ id: "own:" + text, text: text, sub: sub, icon: icon, run: run, key: key || "", can: true });
        for (const n of Object.keys(Tools.all)) if (Tools.main(n) === n) add(Tools.all[n].text + " Tool", "Tool", Tools.all[n].icon, () => a.setTool(n), Tools.keyOf(n));
        for (const p of a.dock.concat(a.lowers)) if (p !== null && p[0] !== "layers") add(p[2], "Panel", p[1], () => a.openPage(p[0]));
        for (const t of [["Rulers", "ruler", "rulers", "Ctrl+R"], ["Grid", "grid-four", "mesh", "Ctrl+'"], ["Guides", "=guidessnapping", "guidesShown", "Ctrl+;"], ["Smart Guides", "magnet", "smart", ""], ["Snap to Pixel", "=aligntopixelgrid", "toPixel", ""], ["Outline View", "=outlineview", "outline", "F7"]])
            out.push({ id: "own:" + t[0], text: t[0], sub: "View", icon: t[1], run: () => a[t[2]] = !a[t[2]], key: t[3], can: true, on: a[t[2]] === true });
        add("Paste in Place", "Edit", "clipboard", () => a.vec("edit.pasteInPlace"), "Ctrl+Shift+V"); add("Copy Merged", "Edit", "=layerviacopy", () => a.copyMerged(), "Ctrl+Shift+C");
        add("Copy CSS", "Edit", "code", () => a.copyCode("css")); add("Copy SVG Code", "Edit", "code", () => a.copyCode("svg"));
        add("Last Filter", "Filter", "=panelfilters", () => a.run("filter.lastFilter"), "Ctrl+Alt+F"); add("Quick Mask", "Select", "=quickmask", () => a.quickMask(), "Shift+Q");
        add("Isolate Vector Layers", "View", "eye", () => a.solo = !a.solo); add("New Vector Layer", "Layer", "shapes", () => a.ask("fresh"));
        add("Save", "File", "floppy-disk", () => a.save(), "Ctrl+S"); add("Save As", "File", "floppy-disk", () => a.saveCopy()); add("Export As", "File", "export", () => a.showExport(), "Ctrl+E");
        add("New or Open", "File", "house", () => a.home = true, "Ctrl+N"); add("Place Embedded", "File", "image", () => a.choosePicture());
        add("Import Brushes (.abr)", "File", "paint-brush", () => a.loadBrushes()); add("Load 3D LUT (.cube)", "File", "palette", () => a.loadLook());
        for (const x of a.offers.adjustments || []) out.push({ id: x.id, text: x.text, sub: "Adjustment Layer", icon: "=paneladjustments", run: () => { a.openPage("adjust"); a.run(x.id, x.start) }, key: "", can: true });
        for (const x of a.offers.filters || []) out.push({ id: x.id, text: x.text, sub: "Filter", icon: "=panelfilters", run: () => a.useFilter(x), key: "", can: a.canFilter, why: "Select a layer with content" });
        for (const x of a.offers.effects || []) out.push({ id: x.id, text: x.text, sub: "Layer Style", icon: "=addlayerstyle", run: () => { a.openPage("effect"); a.run(x.id, a.rests(x.set)) }, key: "", can: a.layer !== null, why: "Select a layer" });
        return out;
    }
    readonly property var all: {
        if (!visible) return [];
        const mine = ours, known = {};
        for (const x of mine) known[x.id] = true;
        return mine.concat(every.filter(c => !known[c.id]).map(c => ({ id: c.id, text: c.text, sub: c.sub, icon: c.id.indexOf(":") > 0 ? "shapes" : "stack-simple", run: () => f.app.useFound(c), c: c, key: "", can: c.can !== false, why: c.why || "" })));
    }
    readonly property var hits: {
        const words = q.text.toLowerCase().split(/\s+/).filter(w => w.length);
        if (!words.length) { const l = recent.map(id => all.find(x => x.id === id)).filter(x => !!x); return l.length ? l : ours.slice(0, 8) }
        const out = [];
        for (const x of all) {
            const t = x.text.toLowerCase(), s = x.sub.toLowerCase();
            let score = x.can ? 0 : -50, ok = true;
            for (const w of words) {
                const i = t.indexOf(w);
                if (i === 0) score += 12; else if (i > 0 && !/[a-z]/.test(t[i - 1])) score += 8; else if (i > 0) score += 3; else if (s.indexOf(w) >= 0) score += 1; else { ok = false; break }
            }
            if (!ok) continue;
            if (t === words.join(" ")) score += 20;
            if (x.id.indexOf("own:") === 0) score += 2;
            out.push([score - t.length / 40, x]);
        }
        return out.sort((a, b) => b[0] - a[0]).slice(0, 60).map(o => o[1]);
    }
    onHitsChanged: { at = 0; list.positionViewAtBeginning() }
    function show(words) { q.text = words || ""; app.engine.ask("every", {}, (v, e) => { if (!e.length) every = v }); open(); q.input.forceActiveFocus() }
    function pick(x) {
        if (!x) return;
        if (!x.can) { app.say(x.why.length ? app.plain(x.why) : "Not available for the current selection"); return }
        Store.pushRecent("studio/found", x.id, 8);
        close();
        Qt.callLater(x.run);
    }
    x: Math.round((parent.width - width) / 2)
    y: Math.round(parent.height * 0.14)
    width: Math.min(Theme.px(520), parent.width - 2 * Theme.s4)
    padding: Theme.s2
    contentItem: Column {
        spacing: Theme.s2
        Field {
            id: q
            width: parent.width
            icon: "magnifying-glass"
            placeholder: "Search tools and commands"
            Accessible.name: "Search tools and commands"
            onAccepted: f.pick(f.hits[f.at])
            onEscaped: f.close()
            Keys.onDownPressed: { f.at = Math.min(f.hits.length - 1, f.at + 1); list.positionViewAtIndex(f.at, ListView.Contain) }
            Keys.onUpPressed: { f.at = Math.max(0, f.at - 1); list.positionViewAtIndex(f.at, ListView.Contain) }
        }
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, Theme.px(380), f.parent.height * 0.6)
            clip: true
            interactive: false
            boundsBehavior: Flickable.StopAtBounds
            model: f.hits.length
            SmoothScroll { flickable: list }
            C.ScrollBar.vertical: Scroll {}
            delegate: ListRow {
                id: row
                required property int index
                readonly property var m: f.hits[index] || ({ text: "", sub: "", icon: "", can: true, key: "" })
                width: list.width
                height: Theme.px(30)
                icon: m.icon
                text: Theme.cap(m.text)
                sub: m.key.length ? m.key : m.sub
                on: index === f.at
                strong: false
                opacity: m.can ? 1 : 0.45
                onClicked: f.pick(m)
                readonly property bool kept: f.app.pinned.some(p => p.id === m.id)
                tools: SmallButton { visible: !!row.m.id; icon: "push-pin"; tip: row.kept ? "Remove from Quick Access" : "Add to Quick Access"; on: row.kept; onClicked: f.app.pin(row.m) }
            }
        }
        Txt { visible: !f.hits.length; leftPadding: Theme.s2; bottomPadding: Theme.s2; text: "No results"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
}
