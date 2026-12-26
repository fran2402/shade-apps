import QtQuick
import Shade
import ShadePrint

// How it is printed: everything `caps` (what a printer says of itself) leaves to choose. The print dialog
// has all of it; as a printer's own defaults (`defaults`), what belongs to one document is left out.
// What is chosen stays with the caller: choose(option, value).
Column {
    id: c
    property var caps: ({})
    property var opts: ({})
    property bool defaults: false
    property bool pdf: false                    // into a file: only what the document itself has
    signal choose(string key, var value)
    property alias more: extra.open
    property var paper: null                    // { w, h } of the chosen one, where a size can be typed
    readonly property var range: pdf ? { from: 20, to: 2000, wide: 2000 } : Say.ownRange(caps)
    readonly property bool own: Say.isOwn(opts.media)
    readonly property bool sheet: (opts.layout || "pages") === "pages"
    readonly property bool several: sheet && opts["number-up"] > 1 || opts.layout === "booklet"
    function size(w, h) { choose("media", Say.ownSize(w, h)) }

    readonly property var papers: (pdf ? (ask.prepare ? [] : [{ value: "", text: "Same as the document" }]).concat(Say.sizes.map(m => ({ value: m, text: Say.paper(m).name }))) : Say.paperChoices(caps))
                                    .concat(range && !defaults ? [{ value: "own", text: "Custom size…" }] : [])
    readonly property var trays: Say.choices(caps, "media-source-supported", Say.trays)
    readonly property var types: Say.choices(caps, "media-type-supported", Say.types)
    readonly property var qualities: Say.qualities(caps)
    readonly property var finishes: Say.finishChoices(caps)
    readonly property var bins: Say.choices(caps, "output-bin-supported", Say.bins)
    readonly property bool duplex: opts.sides !== undefined && opts.sides !== "one-sided"
    spacing: Theme.px(6)

    Line {
        visible: !c.defaults && !c.pdf
        text: "Copies"
        Stepper { name: "Copies"; value: c.opts.copies || 1; onMoved: (v) => c.choose("copies", v) }
        under: Item {
            visible: (c.opts.copies || 1) > 1
            width: parent.width; height: Theme.px(30)
            Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: "Collate"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Flip { anchors.right: parent.right; name: "Collate"; value: c.opts.collate === true; onFlipped: (v) => c.choose("collate", v) }
        }
    }
    Line {
        visible: c.papers.length > 0
        text: "Paper size"
        Choose { name: "Paper size"; options: c.papers; value: c.own ? "own" : c.opts.media || ""; onChosen: (v) => { if (v === "own") c.size(Math.round(c.paper.w), Math.round(c.paper.h)); else c.choose("media", v) } }
        under: Row {
            visible: c.own
            x: Theme.px(6)
            height: Theme.px(34)
            spacing: Theme.px(6)
            Stepper { name: "Width in mm"; value: c.paper ? Math.round(c.paper.w) : 0; from: c.range ? c.range.from : 1; to: c.range ? c.range.wide : 1; onMoved: (v) => c.size(v, c.paper.h) }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "×"; color: Theme.textMuted }
            Stepper { name: "Height in mm"; value: c.paper ? Math.round(c.paper.h) : 0; from: c.range ? c.range.from : 1; to: c.range ? c.range.to : 1; onMoved: (v) => c.size(c.paper.w, v) }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "mm"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        }
    }
    Line {
        visible: !c.defaults
        text: "Orientation"
        Pick { name: "Orientation"; options: (ask.prepare ? [] : [{ value: "auto", text: "automatic" }]).concat([{ value: "portrait", text: "portrait" }, { value: "landscape", text: "landscape" }]); value: c.opts.orientation || "auto"; onPicked: (v) => c.choose("orientation", v) }
    }
    Line {
        visible: !c.pdf && Say.hasDuplex(c.caps) && c.opts.layout !== "booklet"
        text: "Sides"
        Pick { name: "Sides"; options: [{ value: "one", text: "one-sided" }, { value: "both", text: "two-sided" }]; value: c.duplex ? "both" : "one"; onPicked: (v) => c.choose("sides", v === "both" ? "two-sided-long-edge" : "one-sided") }
        under: Item {
            visible: c.duplex
            width: parent.width; height: Theme.px(34)
            Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: "Binding"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Pick { anchors.right: parent.right; name: "Binding"; options: [{ value: "two-sided-long-edge", text: "left edge" }, { value: "two-sided-short-edge", text: "top edge" }]; value: c.opts.sides || ""; onPicked: (v) => c.choose("sides", v) }
        }
    }
    Line {
        visible: c.pdf || Say.hasColor(c.caps)
        text: "Color"
        Pick { name: "Color"; options: [{ value: "color", text: "color" }, { value: "monochrome", text: "black & white" }]; value: c.opts["print-color-mode"] || "color"; onPicked: (v) => c.choose("print-color-mode", v) }
    }
    Line {
        visible: !c.defaults
        text: "Layout"
        Pick {
            name: "Layout"
            options: [{ value: "pages", text: "standard" }].concat(c.pdf || Say.hasDuplex(c.caps) ? [{ value: "booklet", text: "booklet" }] : [], [{ value: "poster", text: "poster" }])
            value: c.opts.layout || "pages"; onPicked: (v) => c.choose("layout", v)
        }
        under: Txt { visible: !c.sheet; x: Theme.px(6); width: parent.width - Theme.px(12); wrapMode: Text.Wrap; bottomPadding: Theme.px(3); color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: c.opts.layout === "booklet" ? "Pages are ordered for folding in the middle" : "Each page is tiled across several sheets" }
    }
    Line {
        visible: c.opts.layout === "poster"
        text: "Poster size"
        Pick { name: "Poster size"; options: [2, 3, 4, 5].map(n => ({ value: String(n), text: n + " × " + n })); value: String(c.opts.poster || 2); onPicked: (v) => c.choose("poster", Number(v)) }
    }
    Line {
        visible: c.sheet
        text: "Pages per side"
        Pick { name: "Pages per side"; options: [1, 2, 4, 6, 9, 16].map(n => ({ value: String(n), text: String(n) })); value: String(c.opts["number-up"] || 1); onPicked: (v) => c.choose("number-up", Number(v)) }
    }

    Rectangle {
        id: extra
        property bool open: c.defaults
        visible: !c.defaults
        width: parent.width
        height: Theme.px(34)
        radius: Theme.rControl
        color: extraArea.containsMouse ? Theme.hoverBg : "transparent"
        Icon { id: caret; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "caret-right"; size: Theme.px(12); color: Theme.textMuted; rotation: extra.open ? 90 : 0; Behavior on rotation { NumberAnimation { duration: Theme.motionMs; easing.type: Easing.OutCubic } } }
        Txt { anchors.left: caret.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: extra.open ? "Fewer options" : "More options"; color: Theme.textBody; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
        // what is hidden but not as usual is said, so nothing is printed by surprise
        Txt {
            anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - Theme.px(150)); elide: Text.ElideRight
            visible: !extra.open
            text: c.unusual.join(", ")
            color: Theme.textMuted; font.pixelSize: Theme.fsCaption
        }
        MouseArea { id: extraArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: extra.open = !extra.open }
        KeyStop { role: Accessible.Button; name: extra.open ? "Fewer options" : "More options"; onGo: extra.open = !extra.open }
    }
    readonly property var unusual: {
        const o = opts, l = [], t = (list, v) => (list.find(x => x.value === v) || {}).text;
        if (o["print-quality"] && o["print-quality"] !== "4" && qualities.length > 1) l.push(t(qualities, o["print-quality"]) || "");
        if (o["media-source"] && o["media-source"] !== "auto") l.push(t(trays, o["media-source"]) || "");
        if (o["media-type"] && o["media-type"] !== "auto") l.push(t(types, o["media-type"]) || "");
        if (o["print-scaling"] === "percent") l.push(o.percent + "%"); else if (o["print-scaling"] && o["print-scaling"] !== "auto") l.push(t(Say.scalings, o["print-scaling"]) || "");
        if (o.margin && o.margin !== "auto") l.push(o.margin === "0" ? "No margins" : o.margin + " mm margins");
        if (o.border) l.push("Page borders");
        if (several && o.order && o.order !== "across") l.push(t(Say.orders, o.order));
        if (o["page-set"] && o["page-set"] !== "all") l.push(o["page-set"] === "odd" ? "Odd pages" : "Even pages");
        if (o.reverse) l.push("Reverse order");
        if (o.finishings && o.finishings !== "3") l.push(t(finishes, o.finishings) || "");
        return l.filter(x => x.length);
    }

    Column {
        visible: extra.open
        width: parent.width
        spacing: Theme.px(6)
        Line { visible: c.qualities.length > 1; text: "Quality"; Pick { name: "Quality"; options: c.qualities; value: c.opts["print-quality"] || "4"; onPicked: (v) => c.choose("print-quality", v) } }
        Line { visible: c.trays.length > 1; text: "Paper source"; Choose { name: "Paper source"; options: c.trays; value: c.opts["media-source"] || "auto"; placeholder: "automatic"; onChosen: (v) => c.choose("media-source", v) } }
        Line { visible: c.types.length > 1; text: "Paper type"; Choose { name: "Paper type"; options: c.types; value: c.opts["media-type"] || "auto"; placeholder: "automatic"; onChosen: (v) => c.choose("media-type", v) } }
        // (an app that draws its pages for this paper leaves nothing to fit)
        Line {
            visible: !ask.prepare && c.sheet && (c.defaults || !c.several)
            text: "Scaling"
            Choose { name: "Scaling"; options: c.defaults ? Say.scalings : Say.scalings.concat([{ value: "percent", text: "Custom…" }]); value: c.opts["print-scaling"] || "auto"; onChosen: (v) => c.choose("print-scaling", v) }
            under: Item {
                visible: c.opts["print-scaling"] === "percent"
                width: parent.width; height: Theme.px(34)
                Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: "Scale (%)"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                Stepper { anchors.right: parent.right; name: "Scale in percent"; by: 5; from: 5; to: 800; value: c.opts.percent || 100; onMoved: (v) => c.choose("percent", v) }
            }
        }
        Line { visible: !c.defaults; text: "Margins"; Choose { name: "Margins"; options: Say.margins; value: c.opts.margin || "auto"; onChosen: (v) => c.choose("margin", v) } }
        Line { visible: !c.defaults && c.sheet && c.several; text: "Page order"; Choose { name: "Page order"; options: Say.orders; value: c.opts.order || "across"; onChosen: (v) => c.choose("order", v) } }
        Line { visible: !c.defaults && c.opts.layout !== "poster"; text: "Page borders"; Flip { name: "Page borders"; value: c.opts.border === true; onFlipped: (v) => c.choose("border", v) } }
        Line { visible: c.finishes.length > 0; text: "Finishing"; Choose { name: "Finishing"; options: c.finishes; value: c.opts.finishings || "3"; onChosen: (v) => c.choose("finishings", v) } }
        Line { visible: c.bins.length > 1; text: "Output tray"; Choose { name: "Output tray"; options: c.bins; value: c.opts["output-bin"] || "auto"; placeholder: "automatic"; onChosen: (v) => c.choose("output-bin", v) } }
        Line { visible: !c.defaults; text: "Page set"; Pick { name: "Page set"; options: [{ value: "all", text: "all pages" }, { value: "odd", text: "odd" }, { value: "even", text: "even" }]; value: c.opts["page-set"] || "all"; onPicked: (v) => c.choose("page-set", v) } }
        Line { visible: !c.defaults; text: "Reverse order"; Flip { name: "Reverse order"; value: c.opts.reverse === true; onFlipped: (v) => c.choose("reverse", v) } }
    }
}
