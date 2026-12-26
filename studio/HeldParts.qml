import QtQuick
import Shade
import ShadeOffice

// What a layer holds that is kept whole: open it, put something else in its place, tie it to its file.
Part {
    id: h
    required property var app
    readonly property var l: app.layer || ({ source: null })
    readonly property var from: l.source || ({ linked: false, name: "" })
    nested: true
    visible: app.kind === "smart" || app.kind === "vector"
    icon: from.linked ? "link" : "cube"
    text: from.linked ? "Linked Smart Object" : "Smart Object"
    Txt { visible: text.length > 0; width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: h.from.linked ? h.app.short(h.from.name) : ""; color: h.from.missing ? Theme.orange : Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Txt { visible: h.from.missing === true; width: parent.width; wrapMode: Text.Wrap; text: "The linked file is missing. Relink it, or embed a copy."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    Acts {
        of: [
            { text: "Edit Contents", tip: "Opens the contents for editing", run: () => h.app.ask("dive", {}) },
            h.app.kind === "smart" ? { text: "Replace Contents…", tip: "Keeps position and scale", run: () => h.app.choose("open", ["--title", "Replace Contents", "--accept", "Place", "--filters", h.app.pictures, h.app.here], (p) => h.app.run("layer.smartObjects.replaceContents", { path: p, fit: "cover" })) } : null,
            h.app.kind === "smart" && !h.from.linked ? { text: "Convert to Linked…", tip: "Saves the contents to a file and links to it", run: () => h.app.choose("Save", ["--title", "Convert to Linked", "--accept", "save", "--name", h.from.name || "picture.png", h.app.here], (p) => h.app.run("layer.smartObjects.convertToLinked", { path: p })) } : null,
            h.from.linked ? { text: "Embed Linked", tip: "Stores a copy in the document", run: () => h.app.run("layer.smartObjects.convertToEmbedded") } : null,
            h.from.linked ? { text: "Relink to File…", run: () => h.app.choose("open", ["--title", "Relink to File", "--accept", "link", h.app.here], (p) => h.app.run("layer.smartObjects.relinkToFile", { path: p })) } : null,
            h.app.kind === "smart" ? { text: "Export Contents…", run: () => h.app.choose("Save", ["--title", "Export Contents", "--accept", "save", "--name", h.app.fileName(h.from.name || "picture.png"), h.app.here], (p) => h.app.run("layer.smartObjects.exportContents", { path: p }, () => h.app.say("saved as " + h.app.fileName(p), "done"))) } : null
        ].filter(m => m !== null)
        onPicked: (i, m) => m.run()
    }
}
