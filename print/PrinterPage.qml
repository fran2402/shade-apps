import QtQuick
import Shade
import ShadePrint

// One printer: what it is doing and what it lacks, what waits for it, how it prints unless told
// otherwise, and what it is called.
Column {
    id: p
    property var app
    property string name
    readonly property var it: Cups.printers.find(x => x["printer-name"] === name) || ({})
    readonly property var st: Say.state(it)
    readonly property bool paused: it["printer-state"] === 5
    readonly property bool mine: app.favorite === name
    readonly property var jobs: Cups.jobs.filter(j => j.printer === name)
    readonly property var past: Cups.finished.filter(j => j.printer === name).slice(0, 4)
    readonly property var loaded: (it["media-ready"] || []).map(m => (Say.paper(m) || {}).name).filter((n, i, l) => n && l.indexOf(n) === i)
    property var caps: null
    property var opts: ({})
    property bool sure: false
    spacing: Theme.px(24)

    function read() {
        const n = name;
        caps = null; sure = false;
        Cups.caps(n, (e, v) => { if (n !== p.name) return; if (e.length) { p.app.say(e, "warn"); return } p.caps = v; p.opts = Say.start(v) });
    }
    onNameChanged: read()
    Component.onCompleted: read()
    // a default: what the printer does anyway isn't kept
    function set(key, value) {
        const o = Object.assign({}, opts), d = {}; o[key] = value; opts = o;
        d[key] = value === "auto" || (key === "finishings" && value === "3") ? "" : String(value);
        Cups.setDefaults(name, d, p.app.told());
    }
    function test() {
        const f = "/usr/share/cups/data/default-testpage.pdf";
        Cups.print(name, f, "Test page", {}, {}, p.app.told("Test page sent"));
    }

    // ── now
    Column {
        width: parent.width
        spacing: Theme.s3
        Item {
            width: parent.width
            height: Math.max(names.implicitHeight, tools.height)
            Column {
                id: names
                anchors { left: parent.left; right: tools.left; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                spacing: Theme.px(4)
                Txt { width: parent.width; elide: Text.ElideRight; text: Say.name(p.it); font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                Txt { width: parent.width; elide: Text.ElideRight; visible: text.length > 0; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: [Say.where(p.it), (p.it["printer-make-and-model"] || "").replace(/ - IPP Everywhere$/, "")].filter(x => x.length && x !== Say.name(p.it)).join(" · ") }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(6)
                IconButton { compact: true; icon: "star"; checked: p.mine; tip: p.mine ? "default printer" : "set as default"; onClicked: p.app.favor(p.mine ? "" : p.name) }
                Button { compact: true; icon: "file-text"; text: "test page"; onClicked: p.test() }
                Button { compact: true; icon: p.paused ? "play" : "pause"; text: p.paused ? "resume" : "pause"; onClicked: Cups.pause(p.name, !p.paused, p.app.told()) }
            }
        }
        Well {
            Flow {
                id: now
                width: parent.width
                spacing: Theme.px(28)
                readonly property bool two: ink.list.length > 0 && width > Theme.px(560)
                Column {
                    width: now.two ? (now.width - now.spacing) * 0.42 : now.width
                    spacing: Theme.s2
                    Row {
                        spacing: Theme.px(10)
                        Rectangle { width: Theme.px(11); height: width; radius: Theme.px(3); anchors.verticalCenter: parent.verticalCenter; color: Say.tone(p.st.tone) }
                        Txt { text: p.st.text; font.pixelSize: Theme.fsDisplay; font.weight: Theme.wHeavy }
                    }
                    Repeater { model: p.st.notes; delegate: Txt { required property string modelData; width: parent.width; wrapMode: Text.Wrap; text: modelData; color: p.st.tone === "stop" ? Theme.red : Theme.orange; font.weight: Theme.wStrong } }
                    Txt { width: parent.width; wrapMode: Text.Wrap; color: Theme.textBody; text: p.jobs.length ? Say.count(p.jobs.length, "document") + " in queue" : "No documents in queue" }
                    Txt { visible: p.loaded.length > 0; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "Loaded paper: " + p.loaded.join(", ") }
                }
                Ink { id: ink; printer: p.it; visible: list.length > 0; width: now.two ? (now.width - now.spacing) * 0.58 : now.width }
            }
        }
    }

    Group {
        visible: p.jobs.length + p.past.length > 0
        width: parent.width
        icon: "queue"
        text: "Documents"
        Repeater { model: p.jobs; delegate: JobRow { required property var modelData; app: p.app; job: modelData } }
        Repeater { model: p.past; delegate: JobRow { required property var modelData; app: p.app; job: modelData; past: true } }
    }

    Group {
        width: parent.width
        icon: "sliders-horizontal"
        text: "Default settings"
        context: "used for new print jobs"
        Txt { visible: p.caps === null; text: "Loading printer settings…"; color: Theme.textMuted }
        Choices { visible: p.caps !== null; width: parent.width; caps: p.caps || ({}); opts: p.opts; defaults: true; onChoose: (k, v) => p.set(k, v) }
    }

    Group {
        width: parent.width
        icon: "tag"
        text: "Printer details"
        Line { text: "Name"; Field { id: info; width: Math.min(Theme.px(300), p.width * 0.6); height: Theme.px(30); anchors.verticalCenter: parent.verticalCenter; text: Say.name(p.it); placeholder: "name"; onAccepted: p.rename(); input.onActiveFocusChanged: if (!input.activeFocus) p.rename() } }
        Line { text: "Location"; Field { id: place; width: Math.min(Theme.px(300), p.width * 0.6); height: Theme.px(30); anchors.verticalCenter: parent.verticalCenter; text: Say.where(p.it); placeholder: "optional"; onAccepted: p.rename(); input.onActiveFocusChanged: if (!input.activeFocus) p.rename() } }
        Line { text: "Address"; Txt { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, p.width * 0.65); elide: Text.ElideMiddle; rightPadding: Theme.px(6); text: decodeURIComponent((p.it["device-uri"] || "").replace(/%(?![0-9a-f]{2})/gi, "%25")); color: Theme.textMuted; font.pixelSize: Theme.fsSmall } }
        Item {
            width: parent.width
            height: Theme.control
            Button { visible: !p.sure; kind: "danger"; icon: "trash"; text: "remove printer"; onClicked: p.sure = true }
            Row {
                visible: p.sure
                spacing: Theme.s2
                Txt { anchors.verticalCenter: parent.verticalCenter; text: p.jobs.length ? "Remove this printer and cancel " + Say.count(p.jobs.length, "document") + " in queue?" : "Remove this printer?"; font.weight: Theme.wStrong; rightPadding: Theme.s2 }
                Button { text: "cancel"; onClicked: p.sure = false }
                Button { kind: "danger"; text: "remove"; onClicked: { const n = Say.name(p.it), a = p.app; Cups.remove(p.name, (e) => a.say(e.length ? e : n + " removed", e.length ? "warn" : "done")) } }
            }
        }
    }
    function rename() {
        const n = info.text.trim() || Say.name(it), w = place.text.trim();
        if (n !== Say.name(it) || w !== Say.where(it)) Cups.describe(name, n, w, app.told());
    }
}
