import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadePrint

// The print dialog, of every app (service.cpp says how they get here). Left, the sheets as they will come
// out; right, where to and how. Enter prints, Esc doesn't. What it is asked, and how it answers: ask.h.
Window {
    id: win
    width: Theme.px(1040)
    height: Theme.px(720)
    minimumWidth: Theme.px(380)
    minimumHeight: Theme.px(420)
    visible: true
    color: Theme.windowTint
    title: "Print " + (named ? "“" + ask.title + "”" : "")
    onClosing: ask.leave(1)

    readonly property bool named: ask.title.length > 0 && ask.title !== "Print"
    // ── where to
    readonly property string pdfName: "pdf:"
    property string printer: ""
    readonly property bool pdf: printer === pdfName
    readonly property var info: Cups.printers.find(p => p["printer-name"] === printer) || null
    readonly property var state_: info ? Say.state(info) : null
    property var caps: ({})
    property bool known: false                 // the printer has said what it can do
    property string trouble: ""
    property bool sending: false

    function use(name) {
        if (name === printer) return;
        printer = name;
        trouble = "";
        if (pdf) { caps = {}; known = true; begin(); return }
        known = false;
        Cups.caps(name, (e, v) => {
            if (win.printer !== name) return;
            if (e.length) { win.trouble = e; return }
            win.caps = v;
            win.known = true;
            win.begin();
        });
    }

    // ── how: the printer's defaults, then what the app or its document wants, then what was chosen here
    property var opts: ({ copies: 1, collate: true, "number-up": 1, sides: "one-sided", "print-color-mode": "color", "print-scaling": "auto", "page-set": "all", media: Say.home.media, orientation: "auto", layout: "pages", margin: "auto" })
    property var chosen: ({})
    function set(key, value) {
        const c = Object.assign({}, chosen), o = Object.assign({}, opts);
        c[key] = value; o[key] = value;
        chosen = c; opts = o;
        trouble = "";
    }
    // the paper this printer has in that size, whatever it calls it
    function mediaOf(w, h) {
        const l = pdf ? Say.sizes : Say.paperChoices(caps).map(p => p.value);
        return l.find(m => { const p = Say.paper(m); return Math.abs(p.w - Math.min(w, h)) < 2.5 && Math.abs(p.h - Math.max(w, h)) < 2.5 }) || "";
    }
    function begin() {
        const o = Say.start(caps), s = ask.settings, job = ask.options.job || {}, g = ask.pageSetup;
        // an app that is yet to draw its pages is told which way; a document has made up its mind
        if (ask.prepare) o.orientation = /landscape/.test(s.orientation || g.Orientation || "") ? "landscape" : "portrait";
        const copies = Number(s["n-copies"] || job.copies || 1);
        if (copies > 1) o.copies = copies;
        const size = pages.count ? pages.sizes[0] : g.Width ? { w: g.Width, h: g.Height } : null;
        const m = size ? mediaOf(size.w, size.h) : "";
        if (pdf) o["print-color-mode"] = "color";
        if (pdf && !ask.prepare) o.media = "";            // as large as the document's own pages
        else if (m.length) o.media = m;
        const sides = s.duplex === "vertical" || job.sides === "two-sided-long-edge" || job.Duplex === "DuplexNoTumble" ? "two-sided-long-edge"
                    : s.duplex === "horizontal" || job.sides === "two-sided-short-edge" || job.Duplex === "DuplexTumble" ? "two-sided-short-edge" : "";
        if (sides.length && Say.hasDuplex(caps)) o.sides = sides;
        if (s["use-color"] === "false" || job["print-color-mode"] === "monochrome" || job.ColorModel === "Gray") o["print-color-mode"] = "monochrome";
        if (Number(job["number-up"]) > 1) o["number-up"] = Number(job["number-up"]);
        // what was chosen for another printer goes along, if this one can do it
        for (const k in chosen) {
            if (k === "media" && !chosen.media.length) continue;
            if (k === "media" && Say.isOwn(chosen.media)) { if (pdf || Say.ownRange(caps)) o.media = chosen.media }
            else if (k === "layout" && chosen.layout === "booklet") { if (pdf || Say.hasDuplex(caps)) o.layout = "booklet" }
            else if (k === "media") { const p = Say.paper(chosen.media), q = mediaOf(p.w, p.h); if (q.length) o.media = q }
            else if (k === "sides" ? Say.hasDuplex(caps) : k === "print-color-mode" ? Say.hasColor(caps) : ["media-source", "media-type", "output-bin", "finishings"].indexOf(k) < 0) o[k] = chosen[k];
        }
        opts = o;
    }
    readonly property var paper: Say.paper(opts.media) || Say.home
    readonly property bool ownPaper: pdf && !opts.media.length           // each page keeps its size
    readonly property int up: opts.layout === "booklet" ? 2 : opts.layout === "poster" ? 1 : opts["number-up"] || 1
    readonly property bool duplex: !pdf && (opts.sides !== "one-sided" || opts.layout === "booklet")
    readonly property bool gray: opts["print-color-mode"] === "monochrome"
    readonly property real margin: opts.margin !== "auto" ? Number(opts.margin) : up > 1 || opts.layout === "poster" ? 5 : 0
    // nothing to lay out: a page to a side, as large as fits
    readonly property bool plain: up === 1 && opts.layout === "pages" && !margin && !opts.reverse && !opts.border
                                  && (ask.prepare || opts.orientation === "auto") && (opts["print-scaling"] === "auto" || (ownPaper && opts["print-scaling"] === "none"))
    // where each page goes (layout.h): the preview draws it, Pages.arrange writes it
    readonly property var how: {
        const o = opts, h = { layout: o.layout, up: up, order: o.order, poster: o.poster, margin: margin, scaling: o["print-scaling"], percent: o.percent, border: o.border === true, duplex: duplex, reverse: o.reverse === true, gray: pdf && gray };
        if (!ownPaper) h.paper = { w: paper.w, h: paper.h };
        if (!ask.prepare && o.orientation !== "auto") h.orientation = o.orientation;
        if (pages.count) h.pages = list; else if (o["page-set"] !== "all" && ask.prepare) h.pageSet = o["page-set"];
        return h;
    }
    readonly property var plan: {
        if (pages.count) return pages.plan(how);
        // no pages yet: as many as show how it works
        const n = opts.layout === "booklet" ? 8 : opts.layout === "poster" ? 1 : up * (duplex ? 2 : 1), lying = opts.orientation === "landscape";
        const size = { w: lying ? paper.h : paper.w, h: lying ? paper.w : paper.h };
        return pages.plan(Object.assign({}, how, { pageSet: "", reverse: false }), Array.from({ length: n }, () => size));
    }

    // ── which pages
    property string which: "all"               // all · current · selection · some
    property string some: ""
    readonly property var typed: which === "some" ? Say.pages(some, pages.count) : null
    readonly property bool pagesOk: which !== "some" || typed !== null
    readonly property var list: {
        let l;
        if (typed) l = typed.slice().sort((a, b) => a - b);
        else if (pages.count) l = Array.from({ length: pages.count }, (x, i) => i);
        else l = [0];
        if (pages.count && opts["page-set"] !== "all") l = l.filter(i => i % 2 === (opts["page-set"] === "odd" ? 0 : 1));
        return l;
    }
    function leaveOut(page) {
        const l = list.filter(p => p !== page).sort((a, b) => a - b);
        which = "some";
        some = Say.ranges(l);
    }

    Pages { id: pages; source: ask.file }

    // ── go
    readonly property bool can: known && !sending && pagesOk && list.length > 0 && printer.length > 0
    function go() {
        if (!can) return;
        if (pdf) { choosePdf(); return }
        Store.setValue("lastPrinter", printer);
        const job = Say.job(opts, caps), lying = plan.length > 0 && plan[0].w > plan[0].h;
        // "like a book" turns over the short edge of a sheet that lies on its side
        if (duplex) job.sides = (opts.layout === "booklet" || opts.sides === "two-sided-long-edge") !== lying ? "two-sided-long-edge" : "two-sided-short-edge";
        // as large as fits means inside of what the printer reaches, and only CUPS knows that
        const fits = up === 1 && opts.layout === "pages" && !margin && opts["print-scaling"] === "auto";
        job["print-scaling"] = fits ? "auto" : "none";
        let h = Object.assign({ upright: true }, how);
        if (ask.prepare) {
            if (plain && !h.pageSet) h = {};
            ask.answer({ printer: printer, options: job, how: h, settings: forApp(), pageSetup: setup() });
            return;
        }
        if (!pages.count || (plain && pages.pdf)) {
            h = {};
            const l = pages.count ? (list.length < pages.count ? list : null) : typed;
            if (l) job["page-ranges"] = Say.ranges(l, ",");
        }
        sending = true;
        Cups.print(printer, ask.file, ask.title || "Document", job, h, (e) => {
            win.sending = false;
            if (e.length) win.trouble = e; else ask.leave(0);
        });
    }
    function choosePdf() {
        const base = (named ? ask.title : "Document").replace(/\.[A-Za-z0-9]{2,5}$/, "").replace(/[\/\0]/g, "-") + ".pdf";
        sending = true;
        Os.run(["shade-files", "--choose", "save", "--title", "Save as PDF", "--accept", "save", "--name", base, "--filters", JSON.stringify([{ name: "PDF", globs: ["*.pdf"] }]), Store.value("pdfFolder", Os.home)], (code, out) => {
            win.sending = false;
            if (code === 1) return;
            let p = "";
            try { p = JSON.parse(out).paths[0] || "" } catch (e) {}
            if (!p.length) { win.trouble = "The save dialog could not be opened."; return }
            if (!/\.pdf$/i.test(p)) p += ".pdf";
            Store.setValue("pdfFolder", p.replace(/\/[^\/]*$/, "") || "/");
            const h = Object.assign({}, win.how, win.plain && (win.ownPaper || ask.prepare) ? { asIs: true } : {});
            if (ask.prepare) { ask.answer({ saveTo: p, options: {}, how: h, settings: win.forApp(), pageSetup: win.setup() }); return }
            const e = pages.saveAs(p, h);
            if (e.length) win.trouble = e; else ask.leave(0);
        }, "", 0);
    }
    // the app draws its pages by these. What the printer sees to (copies …) it must not do as well
    function forApp() {
        const s = Object.assign({}, ask.settings, {
            "n-copies": "1", collate: "true", reverse: "false", "number-up": "1", "page-set": "all", scale: "100",
            orientation: opts.orientation, "use-color": gray ? "false" : "true",
            duplex: pdf || opts.sides === "one-sided" ? "simplex" : opts.sides === "two-sided-short-edge" ? "horizontal" : "vertical",
            "paper-format": paper.key, "paper-width": String(paper.w), "paper-height": String(paper.h),
            "print-pages": which === "some" ? "ranges" : which
        });
        delete s["page-ranges"]; delete s["output-uri"];
        // counted from 0 here
        if (typed) s["page-ranges"] = Say.ranges(typed, ",").split(",").map(r => r.split("-").map(n => n - 1).join("-")).join(",");
        return s;
    }
    function setup() {
        const g = ask.pageSetup, m = (k) => typeof g[k] === "number" ? g[k] : 6.35;
        return { Name: paper.key, DisplayName: paper.name, Width: paper.w, Height: paper.h, MarginTop: m("MarginTop"), MarginBottom: m("MarginBottom"), MarginLeft: m("MarginLeft"), MarginRight: m("MarginRight"), Orientation: opts.orientation };
    }

    property bool settled: false
    function settle() {
        if (settled || !Cups.ready) return;
        settled = true;
        use(Say.favorite(Cups.printers) || pdfName);
    }
    Component.onCompleted: { Cups.watching = true; settle(); keys.forceActiveFocus() }
    Connections { target: Cups; function onChanged() { win.settle() } }
    AppKeys { anchors.fill: parent }
    Shortcut { sequences: Keymap.zoomIn; onActivated: sheets.closer(1) }
    Shortcut { sequences: Keymap.zoomOut; onActivated: sheets.closer(-1) }
    Shortcut { sequences: Keymap.zoomFit; onActivated: sheets.fit() }

    // ── the window
    readonly property bool wide: width >= Theme.px(760)
    Item {
        id: keys
        anchors.fill: parent
        Keys.onReturnPressed: win.go()
        Keys.onEnterPressed: win.go()
        Keys.onEscapePressed: ask.leave(1)
        // (a control that has the keys takes the arrows first)
        Keys.onPressed: (e) => {
            if (e.modifiers & ~Qt.KeypadModifier) return;
            const by = { [Qt.Key_Right]: 1, [Qt.Key_PageDown]: 1, [Qt.Key_Left]: -1, [Qt.Key_PageUp]: -1, [Qt.Key_Home]: -1e6, [Qt.Key_End]: 1e6 }[e.key];
            if (by) { sheets.step(by); e.accepted = true }
        }

        Item {
            id: preview
            visible: win.wide
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: panel.left }
            Sheets {
                id: sheets
                anchors.fill: parent
                visible: !unread.visible && win.plan.length > 0
                doc: pages.count ? pages : null
                sides: win.plan
                duplex: win.duplex
                gray: win.gray
                pdf: win.pdf
                pickable: win.list.length > 1 && win.opts.layout !== "poster"
                onLeaveOut: (p) => win.leaveOut(p)
            }
            Column {
                id: unread
                visible: !ask.prepare && !pages.count
                anchors.centerIn: parent
                width: Math.min(parent.width - Theme.px(80), Theme.px(320))
                spacing: Theme.s2
                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: pages.locked ? "lock-simple" : "file"; weight: "duotone"; size: Theme.px(38); color: Theme.textMuted }
                Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: pages.locked ? "Password-protected document" : "Preview not available"; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
                Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textMuted; text: pages.locked ? "Open the document in its app to print it." : "The document can still be printed." }
            }
        }
        Rectangle { visible: win.wide; anchors { top: parent.top; bottom: parent.bottom; right: panel.left } width: 1; color: Theme.divider }

        Item {
            id: panel
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            width: win.wide ? Theme.px(392) : parent.width

            Column {
                id: top
                x: Theme.padX
                y: Theme.padY
                width: parent.width - 2 * Theme.padX
                spacing: Theme.s3
                Column {
                    width: parent.width
                    spacing: Theme.px(3)
                    Txt { width: parent.width; elide: Text.ElideMiddle; text: win.named ? ask.title : ask.app.length ? "Print from " + ask.app : "Print"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                    Txt {
                        width: parent.width; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Theme.fsSmall
                        visible: text.length > 0
                        text: [win.named && ask.app.length ? ask.app : "", pages.count ? Say.count(pages.count, "page") : ""].filter(x => x.length).join(" · ")
                    }
                }
                // where to
                Rectangle {
                    width: parent.width
                    height: dest.implicitHeight + 2 * Theme.s3
                    radius: Theme.rounding
                    color: Theme.inner
                    Column {
                        id: dest
                        x: Theme.s3; y: Theme.s3
                        width: parent.width - 2 * Theme.s3
                        spacing: Theme.s2
                        Item {
                            width: parent.width
                            height: Theme.control
                            Icon { id: destIcon; anchors.verticalCenter: parent.verticalCenter; name: win.pdf ? "file-pdf" : "printer"; weight: "duotone"; size: Theme.px(22); color: Theme.primary }
                            Drop {
                                id: drop
                                anchors.left: destIcon.right; anchors.leftMargin: Theme.s3; anchors.right: parent.right
                                placeholder: "Searching for printers…"
                                options: Cups.printers.map(p => ({ text: Say.name(p), value: p["printer-name"] })).concat([{ text: "Save as PDF", value: win.pdfName }])
                                readonly property int at: options.findIndex(o => o.value === win.printer)
                                current: at >= 0 ? options[at].text : ""
                                onPicked: (i, v) => win.use(v)
                                KeyStop { name: "Printer"; value: drop.current; onStep: (d) => { const i = drop.at + d; if (i >= 0 && i < drop.options.length) win.use(drop.options[i].value) } }
                            }
                        }
                        Row {
                            visible: win.info !== null
                            spacing: Theme.px(7)
                            Rectangle { width: Theme.px(8); height: width; radius: Theme.px(2); anchors.verticalCenter: parent.verticalCenter; color: win.state_ ? Say.tone(win.state_.tone) : "transparent" }
                            Txt {
                                width: Math.min(implicitWidth, dest.width - Theme.px(20)); elide: Text.ElideRight; font.pixelSize: Theme.fsSmall; color: Theme.textBody
                                text: !win.state_ ? "" : [win.state_.text].concat(win.state_.notes, Say.where(win.info).length ? [Say.where(win.info)] : [], win.info["queued-job-count"] > 0 ? [Say.count(win.info["queued-job-count"], "job") + " in queue"] : []).join(" · ")
                            }
                        }
                        Item {
                            visible: Cups.ready && !Cups.printers.length
                            width: parent.width
                            height: Theme.controlSm
                            Txt { anchors.verticalCenter: parent.verticalCenter; text: "No printers added"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                            Button { anchors.right: parent.right; compact: true; icon: "plus"; text: "add a printer"; onClicked: Os.detach(["shade-print"]) }
                        }
                    }
                }
            }

            Flickable {
                id: flick
                anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: foot.top; topMargin: Theme.s3; bottomMargin: Theme.s2 }
                contentHeight: asked.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                SmoothScroll { flickable: flick }
                Column {
                    id: asked
                    x: Theme.padX
                    width: parent.width - 2 * Theme.padX
                    spacing: Theme.px(6)
                    enabled: win.known
                    Line {
                        text: "Pages"
                        Pick {
                            name: "Pages"
                            options: [{ value: "all", text: "all" }].concat(ask.options.has_current_page ? [{ value: "current", text: "current" }] : [], ask.options.has_selected_pages ? [{ value: "selection", text: "selection" }] : [], [{ value: "some", text: "range" }])
                            value: win.which
                            onPicked: (v) => { win.which = v; if (v === "some") { if (!win.some.length && pages.count) win.some = "1-" + pages.count; field.input.forceActiveFocus(); field.input.selectAll() } }
                        }
                        under: Column {
                            visible: win.which === "some"
                            width: parent.width
                            spacing: Theme.px(4)
                            Field {
                                id: field
                                width: parent.width
                                placeholder: "1-3, 8"
                                Accessible.name: "Page range"
                                border.color: win.pagesOk || !text.length ? (input.activeFocus ? Theme.primary : Theme.line) : Theme.red
                                onTextChanged: if (text !== win.some) win.some = text
                                onAccepted: win.go()
                                onEscaped: { win.which = "all"; keys.forceActiveFocus() }
                                Binding { target: field; property: "text"; value: win.some }
                            }
                            Txt { visible: win.some.length > 0 && !win.pagesOk; leftPadding: Theme.px(4); text: pages.count ? "Enter pages from 1 to " + pages.count : "Enter a range such as 1-3, 8"; color: Theme.red; font.pixelSize: Theme.fsSmall }
                        }
                    }
                    Choices { id: choices; width: parent.width; caps: win.caps; opts: win.opts; pdf: win.pdf; paper: win.paper; onChoose: (k, v) => win.set(k, v) }
                }
            }

            Column {
                id: foot
                x: Theme.padX
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.padY
                width: parent.width - 2 * Theme.padX
                spacing: Theme.s3
                Note { visible: win.trouble.length > 0; icon: "warning-circle"; tint: Theme.red; text: win.trouble }
                Note { visible: !win.trouble.length && win.state_ !== null && win.info["printer-state"] === 5; icon: "pause-circle"; tint: Theme.orange; text: "This printer is paused. The document prints once you resume it in Printers." }
                Item {
                    width: parent.width
                    height: Theme.control
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - buttons.width - Theme.s2
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        font.pixelSize: Theme.fsSmall
                        visible: pages.count > 0
                        readonly property int n: sheets.count * (win.opts.copies || 1)
                        text: win.list.length ? Say.count(win.pdf ? win.plan.length : n, win.pdf ? "page" : "sheet") : "No pages selected"
                    }
                    Row {
                        id: buttons
                        anchors.right: parent.right
                        spacing: Theme.s2
                        Button { text: "cancel"; onClicked: ask.leave(1) }
                        Button { kind: "primary"; icon: win.pdf ? "floppy-disk" : "printer"; text: win.sending ? (win.pdf ? "saving…" : "sending…") : win.pdf ? "save PDF" : "print"; enabled: win.can; onClicked: win.go() }
                    }
                }
            }
        }
    }
}
