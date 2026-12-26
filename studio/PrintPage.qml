import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Getting it onto paper: a check first, how the colors will come out, and a page with its marks.
PanelPage {
    id: page
    required property var app
    readonly property var d: app.doc
    readonly property var profiles: [["srgb", "sRGB"], ["display-p3", "Display P3"], ["adobe-rgb-compat", "Adobe RGB"], ["prophoto-compat", "ProPhoto RGB"], ["coated-cmyk", "Coated FOGRA39 (CMYK)"], ["working-cmyk", "Working CMYK"], ["gray-gamma-2.2", "Gray"]]
    property var found: []                  // [{ path, description }]
    readonly property var all: profiles.map(p => ({ value: p[0], text: p[1] })).concat(found.map(f => ({ value: f.path, text: f.description })))
    property var checked: null
    property string has: ""
    property bool proof: false
    property bool warns: false
    property string on: "coated-cmyk"
    property bool paper: false
    readonly property string now: d.step + ":" + d.mode
    onNowChanged: { checked = null; about() }
    Component.onCompleted: {
        about();
        app.engine.ask("run", { id: "edit.installedProfiles" }, (v, e) => { if (!e.length) found = (v.profiles || []).filter(p => p.description).slice(0, 200) });
    }
    function about() { app.engine.ask("run", { id: "edit.profileInfo" }, (v, e) => has = e.length ? "" : v.description || v.name || "") }
    function look(p) {
        app.engine.ask("run", { id: "view.proofSetup", params: { profile: on, simulatePaper: paper } }, app.answer(() => {
            app.engine.ask("run", { id: "view.proofColors", params: { on: proof } }, app.answer());
            app.engine.ask("run", { id: "view.gamutWarning", params: { on: warns } }, app.answer());
        }));
    }
    Trial { app: page.app }
    Part {
        icon: "=preflight"
        text: "Preflight"
        tools: SmallButton { icon: "arrows-clockwise"; tip: "Run Again"; enabled: page.checked !== null; onClicked: page.check() }
        Button { visible: page.checked === null; compact: true; icon: "magnifying-glass"; text: "Run Preflight"; onClicked: page.check() }
        Repeater {
            model: (page.checked || []).length
            delegate: Item {
                required property int index
                readonly property var m: page.checked[index]
                width: parent.width; height: said.height + Theme.px(6)
                Icon { id: ic; y: Theme.px(3); name: ({ good: "check-circle", info: "info", warn: "warning" })[parent.m.level] || "info"; size: Theme.px(15); color: parent.m.level === "warn" ? Theme.orange : parent.m.level === "good" ? Theme.primary : Theme.textMuted }
                Txt { id: said; anchors.left: ic.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; y: Theme.px(2); wrapMode: Text.Wrap; text: parent.m.text; font.pixelSize: Theme.fsSmall }
            }
        }
    }
    function check() { app.ask("check", {}, (v) => checked = v) }
    Part {
        icon: "=softproof"
        text: "Soft Proof"
        Drop { width: parent.width; anchors.verticalCenter: undefined; implicitHeight: Theme.px(28); options: page.all; current: { const p = page.all.find(o => o.value === page.on); return p ? p.text : "" } onPicked: (i, v) => { page.on = v; page.look() } }
        SwitchLine { name: "Proof Colors"; on: page.proof; onToggled: (v) => { page.proof = v; page.look() } }
        SwitchLine { name: "Simulate Paper Color"; enabled: page.proof; on: page.paper; onToggled: (v) => { page.paper = v; page.look() } }
        SwitchLine { name: "Gamut Warning"; on: page.warns; onToggled: (v) => { page.warns = v; page.look() } }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Affects the display only. The document is not changed."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        icon: "=panelchannels"
        text: "Color Profile"
        context: page.has
        fold: true
        key: "studio-profile"
        Drop { id: to; width: parent.width; anchors.verticalCenter: undefined; implicitHeight: Theme.px(28); property var value: "srgb"; options: page.all; current: { const p = page.all.find(o => o.value === value); return p ? p.text : "" } onPicked: (i, v) => value = v }
        Choices {
            columns: 2
            model: [{ text: "Convert to Profile", tip: "Preserves appearance, changes color values", run: () => page.app.run("edit.convertToProfile", { profile: to.value }) }, { text: "Assign Profile", tip: "Preserves color values, may change appearance", run: () => page.app.run("edit.assignProfile", { profile: to.value }) }]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        id: sheet
        icon: "=panelprint"
        text: "Print"
        property var o: { try { return Object.assign({ paper: "a4", way: "portrait", fit: true, crop: false, reg: false, bleed: 0 }, JSON.parse(Store.value("studio/print", "{}"))) } catch (e) { return { paper: "a4", way: "portrait", fit: true, crop: false, reg: false, bleed: 0 } } }
        function put(k, v) { const n = Object.assign({}, o); n[k] = v; o = n; Store.setValue("studio/print", JSON.stringify(n)) }
        function params(more) { return Object.assign({ paper: o.paper, orientation: o.way, scaleToFit: o.fit, cornerCropMarks: o.crop, centerCropMarks: o.crop, registrationMarks: o.reg, bleed: o.bleed / 25.4 }, more) }
        Choices { columns: 5; model: ["a3", "a4", "a5", "letter", "legal"].map(p => ({ text: p.length < 3 ? p.toUpperCase() : "US " + Theme.cap(p), p: p, on: sheet.o.paper === p })); onPicked: (i, m) => sheet.put("paper", m.p) }
        Choices { columns: 2; model: [["portrait", "Portrait"], ["landscape", "Landscape"]].map(w => ({ text: w[1], w: w[0], on: sheet.o.way === w[0] })); onPicked: (i, m) => sheet.put("way", m.w) }
        SwitchLine { name: "Scale to Fit Media"; on: sheet.o.fit; onToggled: (v) => sheet.put("fit", v) }
        SwitchLine { name: "Crop Marks"; on: sheet.o.crop; onToggled: (v) => sheet.put("crop", v) }
        SwitchLine { name: "Registration Marks"; on: sheet.o.reg; onToggled: (v) => sheet.put("reg", v) }
        NumBox { name: "Bleed, mm"; value: String(sheet.o.bleed); onTyped: (v) => sheet.put("bleed", Math.max(0, Math.min(25, v))) }
        Row {
            anchors.right: parent.right
            spacing: Theme.s2
            Button { compact: true; icon: "file-text"; text: "Save PDF…"; onClicked: page.app.printTo(sheet.params({})) }
            Button { compact: true; kind: "primary"; icon: "printer"; text: "Print…"; onClicked: page.app.printOut(sheet.params({})) }
        }
    }
}
