import QtQuick
import Shade
import ShadeOffice

// The film as it is at the playhead, and beside it, while one is looked at, a clip on its own.
Item {
    id: ms
    required property var app
    readonly property real gap: Theme.s2
    readonly property bool both: app.sourceShown && !app.full
    function take(c, at) {
        const a = app;
        if (c.kind === "item") {
            if (both && at.x < source.width) a.run("source.open", { item: c.ids[0] });
            else a.run("timeline.place", { items: c.ids, time: a.now, insert: false });
        } else if (c.kind === "files") a.bringIn(c.paths, null, (l) => a.run("timeline.place", { items: l, time: a.now, insert: false }));
        else if (c.kind === "template") a.run("graphics.template.apply", { template: c.id });
        else if (c.kind === "effect") a.run("timeline.selectClipAtPlayhead", {}, () => a.run("effects.apply", { effect: c.id }));
        else if (c.kind === "preset") a.run("timeline.selectClipAtPlayhead", {}, () => a.run("presets.apply", { preset: c.id }));
    }
    Monitor { id: source; app: ms.app; which: "source"; visible: ms.both; width: visible ? Math.round((ms.width - ms.gap) / 2) : 0; height: ms.height }
    Monitor { app: ms.app; which: "program"; x: ms.both ? source.width + ms.gap : 0; width: ms.width - x; height: ms.height }
}
