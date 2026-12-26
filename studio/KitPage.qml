import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The library: ready brushes and fills. What is used from it is kept with the drawing.
PanelPage {
    id: page
    required property var app
    readonly property var kinds: ({
        brush: { text: "Brushes", icon: "=panelbrushes", base: "brush", list: "brushes", apply: "brush.apply", make: "brush.new", hint: "Click a brush to apply it to the stroke of the selection." },
        fill: { text: "Swatches", icon: "=panelswatches", base: "swatch", list: "swatches", apply: "paint.setFill", make: "swatch.addUsedColors", hint: "Colors, gradients and patterns for the selection." }
    })
    required property string kind          // brush, fill: a panel each
    readonly property var k: kinds[kind]
    property var libs: []
    property string lib: ""                 // "" is the drawing's own
    property var things: []
    property string held: ""                // the one of the drawing's own used last: what the actions below it are about
    property bool line: false               // fills go to the outline
    function look() {
        const want = kind, k = kinds[kind];     // (`k` of the page may still be the one before)
        app.engine.ask("peek", { id: kind === "fill" ? "swatch.library.list" : k.base + ".libraries" }, (v, e) => {
            if (want !== kind) return;
            libs = e.length ? [] : v.libraries;
            lib = Store.value("studio/kit/" + kind, libs.length ? libs[0].id : "");
            if (lib.length && !libs.some(l => l.id === lib)) lib = libs.length ? libs[0].id : "";
            fetch();
        });
    }
    function fetch() {
        const want = kind + lib, own = !lib.length, k = kinds[kind];
        const id = own ? k.base + ".list" : kind === "fill" ? "swatch.library.get" : k.base + ".library";
        app.engine.ask("peek", { id: id, params: own ? {} : { library: lib } }, (v, e) => {
            if (want !== kind + lib) return;
            things = e.length ? [] : (v[k.list] || []).filter(t => t.kind !== "none" && t.name !== "[Registration]");
        });
    }
    function show(id) { held = ""; lib = id; Store.setValue("studio/kit/" + kind, id); fetch() }
    function use(t) {
        const own = !lib.length, from = { library: lib, name: t.name };
        held = own ? t.name : "";
        if (!own && kind !== "fill") { app.settleFilter(); app.ask("kit", { kind: kind, lib: lib, name: t.name, tint: app.kitTint }, () => {}); return }
        if (kind === "fill") { if (own) app.vec(line ? "paint.setStroke" : "paint.setFill", { swatch: t.name }); else app.vec("swatch.library.add", { library: lib, names: [t.name], apply: line ? "stroke" : "fill" }) }
        else if (own) app.vec(k.apply, { name: t.name });
        else app.vec(k.base + ".addFromLibrary", Object.assign(from, { apply: true }));
    }
    function made() { if (lib.length) show(""); else fetch() }
    Component.onCompleted: look()
    Part {
        icon: page.k.icon
        text: page.k.text
        Drop {
            anchors.verticalCenter: undefined
            width: parent.width; implicitWidth: 0; implicitHeight: Theme.px(28)
            options: ["Document"].concat(page.libs.map(l => l.name))
            current: { const l = page.libs.find(l => l.id === page.lib); return l ? l.name : "Document" }
            onPicked: (i) => page.show(i ? page.libs[i - 1].id : "")
        }
        Seg { visible: page.kind === "fill"; width: parent.width; implicitHeight: Theme.px(28); fill: true; model: [{ text: "fill" }, { text: "stroke" }]; currentIndex: page.line ? 1 : 0; onActivated: (i) => page.line = i === 1 }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: page.k.hint; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        SwitchLine { visible: page.kind !== "fill" && page.lib.length > 0; name: "Theme Colors"; on: page.app.themed; onToggled: (v) => page.app.themed = v }
        Choices {
            // (what is one color needs no name under it)
            readonly property bool plain: page.kind === "fill" && page.things.every(t => !!t.hex)
            columns: plain ? 8 : page.kind === "brush" ? 2 : 3
            faceH: plain ? Theme.px(26) : page.kind === "brush" ? Theme.px(40) : Theme.px(60)
            face: Component { Sample { app: page.app } }
            raw: true
            model: page.things.map(t => ({ text: plain ? "" : t.name, tip: t.name, kind: page.kind === "fill" ? "pattern" : page.kind, lib: page.lib, name: t.name, hex: t.hex || "", thing: t }))
            onPicked: (i, m) => page.use(m.thing)
        }
        Acts {
            visible: !page.lib.length && page.held.length > 0 && page.things.some(t => t.name === page.held)
            readonly property var name: ({ name: page.held })
            of: [{ text: "Duplicate", tip: page.held, id: page.k.base + ".duplicate", p: name }, { text: "Delete", icon: "trash", tip: page.held, id: page.k.base + ".delete", p: name }]
            onPicked: (i, m) => page.app.vec(m.id, m.p || {}, () => page.fetch())
        }
        Txt { visible: !page.things.length && !page.lib.length; width: parent.width; wrapMode: Text.Wrap; text: "Empty. Choose a library above, or create an item from the selection below."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        icon: "plus"
        text: "New From Selection"
        enabled: page.app.art.count > 0 || page.kind === "fill"
        opacity: enabled ? 1 : 0.4
        Acts {
            of: ({
                brush: [{ text: "New Art Brush", tip: "Stretches the artwork along the path", id: "brush.new", p: { type: "art" } }, { text: "New Scatter Brush", id: "brush.new", p: { type: "scatter" } }, { text: "New Pattern Brush", tip: "Repeats the artwork along the path", id: "brush.new", p: { type: "pattern" } }, { text: "Remove Brush Stroke", tip: "Restores the basic stroke", id: "brush.remove" }],
                fill: [{ text: "New Pattern Swatch", tip: "Tiles the selected artwork", id: "object.pattern.make", p: { edit: false }, enabled: page.app.art.count > 0 }, { text: "Add Used Colors", id: "swatch.addUsedColors" }]
            })[page.kind] || []
            onPicked: (i, m) => page.app.vec(m.id, m.p || {}, () => page.made())
        }
    }
}
