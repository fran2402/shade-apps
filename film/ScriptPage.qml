import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The screenplay with what was filmed of it: each take is a line down the side, over the words it
// covers. Click a line of a take to watch that moment; put marks where a line begins to be exact.
Item {
    id: p
    required property var app
    readonly property var scripts: Array.from(app.bins).filter(i => i.kind === "script")
    property real which: 0
    readonly property real item: scripts.some(s => s.id === which) ? which : scripts.length ? scripts[0].id : 0
    property var paper: ({ lines: [], slates: [] })
    readonly property var lines: Array.from(paper.lines)
    readonly property var takes: { const o = []; for (const s of paper.slates) for (const t of s.takes) o.push(Object.assign({ slate: s.id, setup: s.name, n: s.takes.indexOf(t) + 1 }, t)); return o }
    property bool writes: false             // the words can be changed
    property int from: -1                   // the chosen lines
    property int to: -1
    property real take: 0
    property string words
    readonly property int first: Math.min(from, to)
    readonly property int last: Math.max(from, to)
    readonly property var held: takes.find(t => t.id === take) || null
    readonly property var chosenItem: Array.from(app.bins).find(b => !b.bin && b.id === app.sel.items[0] && (b.video || b.audio)) || null
    readonly property var watched: [app.bins, app.doc.undo, app.doc.redo, app.doc.epoch]
    onWatchedChanged: read()
    onItemChanged: { from = to = -1; take = 0; read() }
    Component.onCompleted: read()
    function read() { if (item) app.look("script.inspect", { item: item }, (v) => { if (p) p.paper = v.document }); else paper = { lines: [], slates: [] } }
    function act(id, o, then) { app.run("script." + id, Object.assign({ item: item }, o), (v) => { read(); if (then) then(v) }) }
    function at(id) { return lines.findIndex(l => l.id === id) }
    // a take over the chosen lines (or over all of it), of the clip chosen among the media
    function film(id, slate) {
        const a = first >= 0 ? lines[first] : lines[0], b = first >= 0 ? lines[last] : lines[lines.length - 1];
        if (!a || !b) return;
        const o = { source: id, startLine: a.id, endLine: b.id };
        if (slate) act("addTake", Object.assign({ slate: slate }, o));
        else act("addSlate", { name: String(paper.slates.length + 1) }, (v) => act("addTake", Object.assign({ slate: v.slate }, o)));
    }
    function sweep(c, at_) { if (c.kind !== "item" || !item) return false; if (at_) film(c.ids[0], held ? held.slate : 0); return true }
    function ink(t, line) { const own = Array.from(t.line_colors || []).find(c => c.line === line), n = own ? own.color : t.color; const l = app.labelOf(n); return l ? l.color : n === "White" ? Theme.textPrimary : n === "Gray" ? Theme.textMuted : app.trackInk("audio", takes.findIndex(x => x.id === t.id) + 1) }
    function bringIn() { app.chooseOne("import script", "import", "Text", ["*.txt", "*.fountain", "*.md"], (f) => app.run("script.importText", { name: app.fileName(f).replace(/\.[^.]*$/, ""), text: Os.read(f) }, (v) => p.which = v.item)) }
    function blank() { app.rename("Script", (n) => app.run("script.importText", { name: n, text: "INT. SOMEWHERE - DAY\n\n" }, (v) => { p.which = v.item; p.writes = true })) }
    function find(d) { const q = words.toLowerCase(); if (!q.length) return; const n = lines.length; for (let k = 1; k <= n; k++) { const i = ((from < 0 ? (d > 0 ? -1 : 0) : from) + d * k + n * 2) % n; if (lines[i].text.toLowerCase().indexOf(q) >= 0) { from = to = i; list.positionViewAtIndex(i, ListView.Center); return } } app.say("no matching lines") }
    function takeMenu(t, from_, x, y, mark) {
        const a = app, l = first >= 0 ? lines[first].id : t.start_line, more = first >= 0;
        a.menuAt(from_, x, y, [
            { text: "set line start to this frame", icon: "map-pin", enabled: more && a.hasSource && a.source.item === t.source, run: () => p.act("addMark", { take: t.id, line: l, sourceTime: Math.round(a.sourceNow) }) },
            { text: "set current frame as thumbnail", icon: "image", enabled: a.hasSource && a.source.item === t.source, run: () => p.act("setThumbnailTime", { take: t.id, time: Math.round(a.sourceNow) }) },
            mark ? { text: "move mark to this frame", icon: "clock", enabled: a.hasSource && a.source.item === t.source, run: () => p.act("setMarkTime", { take: t.id, mark: mark.id, sourceTime: Math.round(a.sourceNow) }) } : undefined,
            mark && more ? { text: "move mark to selected line", icon: "arrows-vertical", run: () => p.act("moveMark", { take: t.id, mark: mark.id, line: l }) } : undefined,
            mark ? { text: "delete mark", icon: "x", run: () => p.act("deleteMark", { take: t.id, mark: mark.id }) } : undefined,
            { text: "extend to selected lines", icon: "arrows-vertical", enabled: more, run: () => p.act("setCoverage", { take: t.id, startLine: p.lines[p.first].id, endLine: p.lines[p.last].id }) },
            { text: "mark selected lines as off-screen", icon: "eye-slash", enabled: more, run: () => { const sel = p.lines.slice(p.first, p.last + 1).map(x => x.id), was = Array.from(t.offscreen_lines || []), all = sel.every(i => was.indexOf(i) >= 0); p.act("setTakeStyle", { take: t.id, offscreenLines: all ? was.filter(i => sel.indexOf(i) < 0) : was.concat(sel.filter(i => was.indexOf(i) < 0)) }) } },
            { text: "color…", icon: "tag", run: () => Qt.callLater(() => a.menuAt(from_, x, y, a.inkMenu("automatic", (n) => p.act("setTakeStyle", more ? { take: t.id, lineColors: p.lines.slice(p.first, p.last + 1).map(q => ({ line: q.id, color: n || "Default" })) } : { take: t.id, color: n || "Default" }), more ? "" : t.color))) }, null,
            { text: "move left in setup", icon: "arrow-left", run: () => p.act("moveTake", { take: t.id, direction: -1 }) }, { text: "move right in setup", icon: "arrow-right", run: () => p.act("moveTake", { take: t.id, direction: 1 }) },
            { text: "replace with selected media", icon: "swap", enabled: p.chosenItem !== null, run: () => p.act("rebindTake", { take: t.id, source: p.chosenItem.id }) }, null,
            { text: "delete this take", icon: "trash", run: () => p.act("deleteTake", { take: t.id }) }, { text: "delete setup", icon: "trash", run: () => p.act("deleteSlate", { slate: t.slate }) }]);
    }
    Column {
        visible: !p.item
        anchors.centerIn: parent; width: parent.width - Theme.px(48); spacing: Theme.s3
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "article"; size: Theme.px(30); color: Theme.textFaint }
        Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textMuted; text: "Match takes to script lines to see your coverage" }
        Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: Theme.s2; Button { kind: "primary"; icon: "download-simple"; text: "import script…"; onClicked: p.bringIn() } Button { icon: "pencil-simple"; text: "write script"; onClicked: p.blank() } }
    }
    Column {
        id: head
        visible: p.item > 0
        x: Theme.px(2); width: parent.width - Theme.s2; spacing: Theme.px(6)
        Row {
            width: parent.width; spacing: Theme.px(4)
            Drop { width: parent.width - 2 * Theme.controlSm - 2 * parent.spacing; implicitHeight: Theme.controlSm; options: p.scripts.map(s => ({ text: s.name, value: s.id })); current: { const s = p.scripts.find(s => s.id === p.item); return s ? s.name : "" } onPicked: (i, v) => p.which = v }
            IconButton { compact: true; icon: "pencil-simple"; checked: p.writes; tip: "edit line"; onClicked: p.writes = !p.writes }
            IconButton { id: more; compact: true; icon: "dots-three"; tip: "more"; onClicked: p.app.menuAt(more, 0, height + Theme.px(4), [
                { text: "import another script…", icon: "download-simple", run: p.bringIn }, { text: "write new script…", icon: "plus", run: p.blank }, null,
                { text: "add line below", icon: "plus", enabled: p.from >= 0, run: () => p.act("insertLine", { after: p.lines[p.last].id, text: "" }, () => p.writes = true) },
                { text: "paste text below", icon: "clipboard", enabled: p.from >= 0, run: () => { const s = String(p.app.engine.clipboard().text || ""); if (!s.trim().length) p.app.say("No text to paste", "warn"); else p.act("pasteText", { afterLine: p.lines[p.last].id, text: s }) } },
                { text: "delete line", icon: "trash", enabled: p.from >= 0 && p.first === p.last, run: () => p.act("deleteLine", { line: p.lines[p.first].id }) },
                { text: "start scene here…", icon: "film-slate", enabled: p.from >= 0, run: () => p.app.rename(p.lines[p.first].scene || "", (n) => p.act("setLabel", { line: p.lines[p.first].id, scene: n.length ? n : null })) },
                { text: "start page here…", icon: "file-text", enabled: p.from >= 0, run: () => p.app.rename(p.lines[p.first].page || "", (n) => p.act("setLabel", { line: p.lines[p.first].id, page: n.length ? n : null })) }].concat(p.lines.filter(l => l.scene).length ? [null].concat(p.lines.map((l, i) => ({ l: l, i: i })).filter(x => x.l.scene).slice(0, 20).map(x => ({ text: "go to scene " + x.l.scene, raw: true, icon: "arrow-right", run: () => { p.from = p.to = x.i; list.positionViewAtIndex(x.i, ListView.Beginning) } }))) : [])) }
        }
        Field { width: parent.width; implicitHeight: Theme.controlSm; icon: "magnifying-glass"; placeholder: "Search script"; onTextChanged: p.words = text; onAccepted: p.find(1); onEscaped: { text = ""; p.app.back(true) } }
    }
    ListView {
        id: list
        visible: p.item > 0
        anchors.fill: parent; anchors.topMargin: head.height + Theme.s2; anchors.bottomMargin: foot.height + Theme.s2
        clip: true
        readonly property real side: Math.min(width * 0.45, Theme.px(18) * p.takes.length + (p.takes.length ? Theme.px(6) : 0))
        model: p.lines
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: list }
        C.ScrollBar.vertical: Scroll {}
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool on: p.from >= 0 && index >= p.first && index <= p.last
            readonly property bool loud: /^(INT|EXT|EST|I\/E)[. ]/.test(modelData.text) || !!modelData.scene
            width: list.width - Theme.s3; height: Math.max(Theme.px(22), words.implicitHeight + Theme.px(6))
            Rectangle { width: parent.width - list.side; height: parent.height; color: row.on ? Theme.selBg : ma.containsMouse ? Theme.inner : "transparent" }
            Txt { visible: !!row.modelData.scene; x: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(26); elide: Text.ElideRight; text: row.modelData.scene || ""; color: Theme.primary; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy }
            MouseArea { id: ma; width: parent.width - list.side; height: parent.height; enabled: !p.writes; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: (e) => { if (e.modifiers & Qt.ShiftModifier && p.from >= 0) p.to = row.index; else p.from = p.to = row.index } }
            TextEdit {
                id: words
                x: Theme.px(32); y: Theme.px(3); width: parent.width - list.side - x - Theme.px(6)
                enabled: p.writes
                text: row.modelData.text; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
                color: p.words.length && text.toLowerCase().indexOf(p.words.toLowerCase()) >= 0 ? Theme.primary : row.loud ? Theme.textPrimary : Theme.textBody
                selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
                font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: row.loud ? Theme.wHeavy : Theme.wBody
                onActiveFocusChanged: if (activeFocus) p.from = p.to = row.index; else if (text !== row.modelData.text) p.act("editLine", { line: row.modelData.id, text: text })
                Keys.onEscapePressed: { text = row.modelData.text; p.app.back(true) }
                Keys.onReturnPressed: { const c = cursorPosition, t = text; p.act("splitLine", { line: row.modelData.id, text: t, at: c }) }
                Keys.onPressed: (e) => { if (e.key === Qt.Key_Backspace && cursorPosition === 0 && !selectedText.length && row.index > 0) { e.accepted = true; p.act("mergeWithPrevious", { line: row.modelData.id, text: text }) } }
            }
            Repeater {
                model: p.takes
                delegate: Item {
                    id: tk
                    required property var modelData
                    required property int index
                    readonly property int a: p.at(modelData.start_line)
                    readonly property int b: p.at(modelData.end_line)
                    readonly property bool here: row.index >= a && row.index <= b
                    readonly property bool away: Array.from(modelData.offscreen_lines || []).indexOf(row.modelData.id) >= 0
                    readonly property var mark: Array.from(modelData.marks || []).find(m => m.line === row.modelData.id) || null
                    readonly property color ink: p.ink(modelData, row.modelData.id)
                    visible: here
                    x: row.width - list.side + Theme.px(6) + Theme.px(18) * index; width: Theme.px(18); height: row.height
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(p.take === tk.modelData.id ? 5 : 3); height: parent.height; color: tk.ink; opacity: tk.away ? 0.3 : 1 }
                    Rectangle { visible: row.index === tk.a; anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(16); height: width; radius: Theme.px(3); color: Theme.solidRaised; border.width: p.take === tk.modelData.id ? Theme.selOutline : 1; border.color: tk.ink; Txt { anchors.centerIn: parent; text: tk.modelData.n; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy } }
                    Rectangle { visible: tk.mark !== null; anchors.centerIn: parent; width: Theme.px(10); height: width; radius: width / 2; color: Theme.solidRaised; border.width: Theme.px(2); border.color: tk.ink }
                    MouseArea {
                        id: tm
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (e) => { p.take = tk.modelData.id; if (e.button === Qt.RightButton) { p.takeMenu(tk.modelData, tk, e.x, e.y, tk.mark); return } if (tk.mark) p.app.look("script.cueMark", { item: p.item, take: tk.modelData.id, mark: tk.mark.id }); else p.app.look("script.cueLine", { item: p.item, take: tk.modelData.id, line: row.modelData.id }) }
                    }
                    Tip { target: tm; text: "Setup " + tk.modelData.setup + ", take " + tk.modelData.n + ": " + tk.modelData.source_name }
                }
            }
        }
    }
    Rectangle {
        id: foot
        visible: p.item > 0
        anchors.bottom: parent.bottom; x: Theme.px(2); width: parent.width - Theme.s2; height: fc.height + Theme.s3
        radius: Theme.rControl; color: Theme.inner
        Column {
            id: fc
            x: Theme.s2; y: Theme.px(6); width: parent.width - 2 * x; spacing: Theme.px(5)
            Txt { width: parent.width; wrapMode: Text.Wrap; font.pixelSize: Theme.fsSmall; color: p.held ? Theme.textPrimary : Theme.textMuted; textFormat: Text.PlainText
                text: p.held ? "Setup " + p.held.setup + ", take " + p.held.n + "   ·   " + p.held.source_name : p.takes.length ? "Click a take line to play from there" : "Select lines and a clip in Media to add a take" }
            Row {
                spacing: Theme.px(6)
                Button { compact: true; icon: "plus"; text: "new setup"; enabled: p.chosenItem !== null; tip: p.chosenItem ? "with " + p.chosenItem.name : "select a clip in Media first"; onClicked: p.film(p.chosenItem.id, 0) }
                Button { visible: p.held !== null; compact: true; icon: "plus"; text: "add take"; enabled: p.chosenItem !== null; tip: "to the same setup"; onClicked: p.film(p.chosenItem.id, p.held.slate) }
                SmallButton { id: tmore; visible: p.held !== null; anchors.verticalCenter: parent.verticalCenter; icon: "dots-three"; tip: "this take"; onClicked: p.takeMenu(p.held, tmore, 0, 0) }
            }
        }
    }
}
