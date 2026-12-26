import QtQuick
import Shade
import ShadePrint

// Adding a printer: those that answer on the network and over USB, or one by its address. A printer from
// about 2010 on prints without a driver ("everywhere"); for an older one, one is looked up by its model.
Column {
    id: a
    property var app
    property var picked: null                   // { uri, info, make, model, location, driverless }
    property var drivers: []
    property string driver: ""
    property bool looking: false
    property bool adding: false
    property string trouble: ""
    spacing: Theme.px(24)
    Component.onCompleted: Cups.search()

    // one printer answers several ways: one row each, by the best way
    readonly property var found: {
        const by = {};
        for (const d of Cups.devices) {
            const uuid = /uuid=([0-9a-f-]+)/i.exec(d.uri);
            const label = clean(/^dnssd:\/\/([^\/]+?)\._/.test(d.uri) ? decodeURIComponent(/^dnssd:\/\/([^\/]+?)\._/.exec(d.uri)[1]) : d.info || d.model);
            if (/fax/i.test(d.uri.split("?")[0]) || !label.length) continue;
            const free = /^(ipps?:|dnssd:.*\._ipps?\._tcp)/i.test(d.uri), key = uuid ? uuid[1].toLowerCase() : label.toLowerCase();
            const rank = /^dnssd:.*_ipps\./.test(d.uri) ? 0 : free ? 1 : /^usb:/.test(d.uri) ? 2 : 3;
            const row = { uri: d.uri, info: label, model: clean(d.model), id: d.id, location: d.location, driverless: free, usb: /^usb:/.test(d.uri), rank: rank };
            if (!by[key] || rank < by[key].rank) by[key] = row;
        }
        const have = Cups.printers.map(p => p["device-uri"]);
        return Object.keys(by).map(k => Object.assign(by[k], { there: have.indexOf(by[k].uri) >= 0 })).sort((x, y) => x.info.localeCompare(y.info));
    }
    function clean(s) { return (s || "").replace(/\s*\((IPP|driverless).*$/i, "").replace(/,?\s*driverless.*$/i, "").replace(/^Unknown$/, "").trim() }

    function pick(d) {
        picked = d; trouble = ""; driver = d.driverless ? "everywhere" : ""; drivers = [];
        naming.text = d.info; placing.text = d.location || "";
        if (!d.driverless) lookUp(d.model || d.info, d.id);
    }
    // the drivers there are for a maker, those that name the model first
    function lookUp(model, id) {
        const mk = (/(?:MFG|MANUFACTURER):([^;]+)/i.exec(id || "") || [])[1] || model.split(/\s+/)[0];
        const make = /^hewlett/i.test(mk) ? "HP" : mk.trim();
        looking = true;
        Cups.drivers(make, (e, l) => {
            a.looking = false;
            const words = model.toLowerCase().split(/[\s_-]+/).filter(w => /\d/.test(w));
            const score = d => words.filter(w => (d["ppd-make-and-model"] || "").toLowerCase().indexOf(w) >= 0).length * 2 + (/recommended/.test(d["ppd-make-and-model"]) ? 1 : 0);
            a.drivers = (l || []).filter(d => !/^driverless/.test(d["ppd-name"])).sort((x, y) => score(y) - score(x) || x["ppd-make-and-model"].localeCompare(y["ppd-make-and-model"]))
                                 .map(d => ({ value: d["ppd-name"], text: d["ppd-make-and-model"], sure: score(d) > 1 }));
            if (a.drivers.length && a.drivers[0].sure) a.driver = a.drivers[0].value;
        });
    }
    function byAddress() {
        let t = address.text.trim();
        if (!t.length) return;
        const full = /^[a-z][a-z0-9+.-]*:\/\//i.test(t);
        const host = full ? t.replace(/^[a-z0-9+.-]+:\/\//i, "").split(/[\/:?]/)[0] : t.split("/")[0];
        const uri = full ? t : way.value === "ipp" ? "ipp://" + t + (t.indexOf("/") > 0 ? "" : "/ipp/print") : way.value === "socket" ? "socket://" + t + (t.indexOf(":") > 0 ? "" : ":9100") : "lpd://" + t + (t.indexOf("/") > 0 ? "" : "/queue");
        pick({ uri: uri, info: "Printer at " + host, model: "", id: "", location: "", driverless: /^ipps?:/i.test(uri) });
    }
    function add() {
        const d = picked, names = Cups.printers.map(p => p["printer-name"]);
        const base = (naming.text.trim() || d.info).normalize("NFKD").replace(/[^A-Za-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60) || "Printer";
        let name = base === "Shade" ? "Shade-printer" : base;
        for (let i = 2; names.indexOf(name) >= 0; i++) name = base + "-" + i;
        adding = true; trouble = "";
        Cups.add({ name: name, uri: d.uri, driver: driver, info: naming.text.trim() || d.info, location: placing.text.trim() }, (e) => {
            if (e.length) { a.adding = false; a.trouble = e; return }
            if (a.driver === "everywhere") { check.name = name; check.left = 20; check.start() } else a.finish(name);
        });
    }
    // CUPS asks a driverless printer what it can do after it has been added: only when it has answered is it one
    Timer {
        id: check
        property string name
        property int left: 0
        interval: 700
        repeat: true
        onTriggered: Cups.caps(name, (e, v) => {
            if (!check.running) return;
            if (!e.length && /Everywhere|driverless/i.test(v["printer-make-and-model"] || "")) { check.stop(); a.finish(check.name); return }
            if (--check.left > 0) return;
            check.stop();
            a.adding = false;
            a.trouble = "The printer is not responding" + (v && v["printer-state-message"] ? ": " + v["printer-state-message"] : ". Check that it is turned on and that the address is correct.");
            Cups.remove(check.name);
        })
    }
    function finish(name) {
        adding = false;
        const app = a.app;
        Cups.refresh();
        app.say(naming.text.trim() + " added", "done");
        app.go(name);
    }

    // ── what is there
    Column {
        width: parent.width
        spacing: Theme.s3
        Item {
            width: parent.width
            height: Theme.controlSm
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Add a printer"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Txt { visible: Cups.searching; anchors.verticalCenter: parent.verticalCenter; text: "Searching…"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                IconButton { compact: true; icon: "arrow-clockwise"; tip: "search again (F5)"; enabled: !Cups.searching; onClicked: Cups.search() }
            }
        }
        Column {
            width: parent.width
            spacing: Theme.px(6)
            Repeater {
                model: a.found
                delegate: SRow {
                    id: row
                    required property var modelData
                    icon: modelData.usb ? "usb" : "wifi-high"
                    text: modelData.info
                    sub: [modelData.location || "", modelData.usb ? "USB" : "Network", modelData.there ? "Already added" : modelData.driverless ? "" : "Driver required"].filter(x => x.length).join(" · ")
                    selected: a.picked !== null && a.picked.uri === modelData.uri
                    clickable: !a.adding
                    onClicked: a.pick(modelData)
                    KeyStop { role: Accessible.Button; name: row.text; onGo: a.pick(row.modelData) }
                }
            }
        }
        Note { visible: !a.found.length; icon: Cups.searching ? "magnifying-glass" : "info"; tint: Theme.textMuted; text: Cups.searching ? "Searching USB and the network. This takes about ten seconds." : "No printers found. Check that the printer is turned on and connected to the same network, or add it by address." }
    }

    Group {
        width: parent.width
        icon: "network"
        text: "Add by address"
        Item {
            width: parent.width
            height: Theme.control
            Field { id: address; anchors { left: parent.left; right: way.left; rightMargin: Theme.s2 } placeholder: "192.168.1.40 or printer.example.com"; Accessible.name: "Address"; onAccepted: a.byAddress() }
            Choose { id: way; anchors.right: go.left; anchors.rightMargin: Theme.s2; width: Theme.px(190); implicitHeight: Theme.control; name: "Protocol"; value: "ipp"; options: [{ value: "ipp", text: "IPP" }, { value: "socket", text: "Raw (port 9100)" }, { value: "lpd", text: "LPD" }]; onChosen: (v) => way.value = v }
            Button { id: go; anchors.right: parent.right; text: "continue"; enabled: address.text.trim().length > 0 && !a.adding; onClicked: a.byAddress() }
        }
    }

    // ── the chosen one
    Group {
        visible: a.picked !== null
        width: parent.width
        icon: "printer"
        text: "Printer details"
        Line { text: "Name"; Field { id: naming; width: Math.min(Theme.px(320), a.width * 0.6); height: Theme.px(30); anchors.verticalCenter: parent.verticalCenter; placeholder: "name"; onAccepted: if (addBtn.enabled) a.add() } }
        Line { text: "Location"; Field { id: placing; width: Math.min(Theme.px(320), a.width * 0.6); height: Theme.px(30); anchors.verticalCenter: parent.verticalCenter; placeholder: "optional"; onAccepted: if (addBtn.enabled) a.add() } }
        Line {
            visible: a.picked !== null && !a.picked.driverless
            text: "Driver"
            Txt { visible: a.looking; anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.px(6); text: "Searching for a driver…"; color: Theme.textMuted }
            Drop {
                visible: !a.looking && a.drivers.length > 0
                width: Math.min(Theme.px(320), a.width * 0.6); implicitHeight: Theme.px(30)
                placeholder: "Select a model"
                options: a.drivers
                current: (a.drivers.find(d => d.value === a.driver) || { text: "" }).text
                onPicked: (i, v) => a.driver = v
            }
            under: Column {
                visible: a.picked !== null && !a.looking && !a.drivers.length
                width: parent.width
                bottomPadding: Theme.px(4)
                Note { x: Theme.px(6); width: parent.width - Theme.px(12); tint: Theme.orange; text: "No driver is installed for this printer. Install a driver package such as gutenprint, hplip or foomatic-db, then search again." }
            }
        }
        Note { visible: a.trouble.length > 0; icon: "warning-circle"; tint: Theme.red; text: a.trouble }
        Row {
            spacing: Theme.s2
            topPadding: Theme.px(4)
            Button { id: addBtn; kind: "primary"; icon: "plus"; text: a.adding ? "adding printer…" : "add printer"; enabled: !a.adding && a.driver.length > 0; onClicked: a.add() }
            Button { text: "cancel"; enabled: !a.adding; onClicked: a.picked = null }
        }
    }
}
