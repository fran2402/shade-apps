import QtQuick
import Shade

// The picture's tags, kept beside it in an XMP sidecar (photo.jpg.xmp, dc:subject: what darktable
// and digiKam read too). With local AI on (Settings → Local AI → Photos) the vision model looks at
// it and suggests some: an orchid chip each, Enter or a click takes one, × lets it go; the less
// sure ones wait under "might also be". Nothing is written until a tag is taken.
Column {
    id: tg
    required property string path
    property var tags: []                   // in the sidecar
    property var suggested: []              // from the model, not yet taken
    property var maybe: []
    property bool busy: false
    property string error: ""
    property int job: 0
    property real seconds: 0
    readonly property string sidecar: path.length ? path + ".xmp" : ""
    // md5(path|mtime in seconds): shade-ai's indexer finds the same file (and writes it when it tags
    // pictures itself), so suggested tags make the picture findable by meaning
    readonly property string cacheFile: {
        if (!path.length) return "";
        const m = Os.info(path).modified;
        return Os.cacheDir("shade-photos") + "/ai/" + Qt.md5(path + "|" + (m ? Math.floor(new Date(m).getTime() / 1000) : 0)) + ".json";
    }
    readonly property bool canSuggest: Ai.can["photos.tags"]

    spacing: Theme.s2

    function load() {
        if (busy) { Ai.cancel(job); busy = false }
        tags = []; suggested = []; maybe = []; error = "";
        if (!path.length) return;
        const want = path;
        if (Os.exists(sidecar))
            Os.run(["exiftool", "-j", "-XMP-dc:Subject", sidecar], function (code, out) {
                if (want !== tg.path) return;
                let s = [];
                try { s = (JSON.parse(out)[0] || {}).Subject || []; } catch (e) {}
                tg.tags = Array.isArray(s) ? s.map(String) : [String(s)];
                tg.prune();
            });
        const c = Os.readJson(cacheFile);
        if (c) { suggested = c.tags || []; maybe = c.maybe || []; seconds = c.seconds || 0; prune(); }
    }
    onPathChanged: load()
    Component.onCompleted: load()

    // what is already a tag isn't suggested again
    function prune() {
        const have = tags.map(t => t.toLowerCase());
        suggested = suggested.filter(t => have.indexOf(t.toLowerCase()) < 0);
        maybe = maybe.filter(t => have.indexOf(t.toLowerCase()) < 0);
    }

    function suggest() {
        if (!path.length || busy) return;
        const want = path, t0 = Date.now(), file = cacheFile;
        busy = true; error = "";
        // bounded lists: a small model otherwise lists on until it runs out of room (and the JSON is cut)
        const schema = { type: "object", properties: { tags: { type: "array", items: { type: "string", maxLength: 30 }, minItems: 1, maxItems: 6 },
                                                       maybe: { type: "array", items: { type: "string", maxLength: 30 }, maxItems: 3 } },
                         required: ["tags", "maybe"] };
        job = Ai.chat([{ role: "system", content: "You tag photos for a personal library. Give 3 to 6 short lowercase tags (one or two words each) for what is plainly in the picture: "
                                                 + "the subject, the place or setting, the occasion, the light or season. Then up to 3 'maybe' tags you are less sure of. Use the user's existing tags' style." },
                       { role: "user", content: "Existing tags on this photo: " + (tags.join(", ") || "none") + ". Tag this photo." }],
                      { role: "vision", images: [path], format: schema, label: "looking at " + path.split("/").pop(), temperature: 0.2, max: 300 },
                      null,
                      function (ok, out) {
                          if (want !== tg.path) return;
                          tg.busy = false;
                          if (!ok) { tg.error = out; return; }
                          const o = Ai.parse(out) || {};
                          const clean = (a) => (a && typeof a === "object" ? Array.prototype.slice.call(a) : []).map(t => String(t).trim().toLowerCase()).filter(t => t.length && t.length < 32);
                          tg.suggested = clean(o.tags); tg.maybe = clean(o.maybe).filter(t => tg.suggested.indexOf(t) < 0);
                          tg.seconds = (Date.now() - t0) / 1000;
                          tg.prune();
                          Os.mkpath(Os.cacheDir("shade-photos") + "/ai");
                          Os.writeJson(file, { tags: tg.suggested, maybe: tg.maybe, seconds: tg.seconds, path: want });
                      });
    }

    // into the sidecar (made from the picture's own metadata the first time)
    function write(tag, add) {
        const op = "-XMP-dc:Subject" + (add ? "+=" : "-=") + tag;
        const cmd = Os.exists(sidecar) ? ["exiftool", "-q", "-overwrite_original", op, sidecar]
                                       : ["exiftool", "-q", op, "-o", sidecar, path];
        const want = path;
        Os.run(cmd, function (code, out, err) {
            if (want !== tg.path) return;
            if (code !== 0) { tg.error = (err || "").trim() || "Could not write the sidecar"; return; }
            tg.load();
        });
    }
    function take(t) { suggested = suggested.filter(x => x !== t); maybe = maybe.filter(x => x !== t); tags = tags.concat([t]); write(t, true) }
    function drop(t) { suggested = suggested.filter(x => x !== t); maybe = maybe.filter(x => x !== t); Os.writeJson(cacheFile, { tags: suggested, maybe: maybe, seconds: seconds, path: path }) }

    Section { width: parent.width; icon: "tag"; text: "tags"; context: tg.tags.length ? "in " + tg.sidecar.split("/").pop() : "" }

    Flow {
        width: parent.width
        spacing: Theme.px(6)
        visible: tg.tags.length > 0
        Repeater {
            model: tg.tags
            delegate: Rectangle {
                required property string modelData
                width: tr.implicitWidth + Theme.px(14); height: Theme.px(26); radius: Theme.rControl
                color: Theme.inner
                Row {
                    id: tr
                    anchors.centerIn: parent
                    spacing: Theme.px(6)
                    Txt { text: modelData; color: Theme.textPrimary; font.pixelSize: Theme.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    Icon { name: "x"; size: Theme.px(10); color: rmx.containsMouse ? Theme.textPrimary : Theme.textFaint; anchors.verticalCenter: parent.verticalCenter
                        MouseArea { id: rmx; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tg.write(modelData, false) } }
                }
            }
        }
    }

    // suggested: the sparkle, orchid edges
    Flow {
        width: parent.width
        spacing: Theme.px(6)
        visible: tg.canSuggest && tg.suggested.length > 0 && !tg.busy
        Repeater {
            model: tg.suggested
            AiChip { required property string modelData; text: modelData; raw: true; icon: "plus"; compact: true; dismissable: true
                     onAccepted: tg.take(modelData); onDismissed: tg.drop(modelData) }
        }
    }
    Column {
        width: parent.width
        spacing: Theme.px(4)
        visible: tg.canSuggest && tg.maybe.length > 0 && !tg.busy
        Txt { text: "MIGHT ALSO BE"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: Theme.fsCaption * 0.14 }
        Flow {
            width: parent.width
            spacing: Theme.px(6)
            Repeater {
                model: tg.maybe
                AiChip { required property string modelData; text: modelData; raw: true; icon: "dots-three"; compact: true; dismissable: true; opacity: 0.8
                         onAccepted: tg.take(modelData); onDismissed: tg.drop(modelData) }
            }
        }
    }
    // looking at it: the tags to come, as chips still empty
    AiPending { visible: tg.busy; width: parent.width; icon: "tag"; chips: [Theme.px(64), Theme.px(88), Theme.px(56), Theme.px(76)]
                note: "looking at it · " + Ai.label(Ai.model("vision")); onStop: { Ai.cancel(tg.job); tg.busy = false } }
    Txt { visible: !!tg.error; width: parent.width; wrapMode: Text.Wrap; text: tg.error; color: Theme.orange; font.pixelSize: Theme.fsSmall }
    Row {
        spacing: Theme.s2
        visible: !tg.busy
        Button { compact: true; icon: "tag"; text: "add"; onClicked: adder.visible = true; visible: !adder.visible }
        AiChip { visible: tg.canSuggest && !tg.suggested.length && !tg.maybe.length; icon: "tag"; text: "suggest tags"; compact: true; onAccepted: tg.suggest() }
        // look again: a new set in place of these
        AiChip { visible: tg.canSuggest && tg.suggested.length + tg.maybe.length > 0; icon: "arrows-clockwise"; text: "new tags"; compact: true; onAccepted: tg.suggest() }
        Txt { visible: tg.canSuggest && tg.suggested.length + tg.maybe.length > 0; text: "suggested on this machine · " + tg.seconds.toFixed(0) + " s"
              color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
    }
    Field {
        id: adder
        visible: false
        width: parent.width
        icon: "tag"
        placeholder: "New tag"
        onAccepted: { const t = text.trim().toLowerCase(); if (t.length) tg.take(t); text = ""; visible = false }
        onEscaped: { text = ""; visible = false }
        onVisibleChanged: if (visible) input.forceActiveFocus()
    }
}
