import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Everything about text: its letters, lines, lists, the box or the path it is in, and the styles made of it.
PanelPage {
    id: page
    required property var app
    readonly property var art: app.art
    readonly property bool some: !!art.text
    readonly property var look: art.text || ({})
    readonly property var p: art.para || ({})
    readonly property var t: art.type || ({ area: {} })
    readonly property var fit: p.justification || ({})
    readonly property var cut: p.hyphenation || ({ words_longer_than: 5, after_first: 3, before_last: 3, hyphen_limit: 0, zone: 0, capitalized: true })
    function list(l) { return l.map(o => ({ value: o[0], text: o[1] })) }
    function format(k, v, last) { app.live("vec:text.setFormat", { [k]: v }, last) }

    Trial { app: page.app }
    Part {
        visible: !page.some
        icon: "=paneltype"
        text: "text"
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Select a type object, or create one with the Type tool. Select characters to format them individually."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Choices { columns: 3; tall: true; model: [["text", "text-t", "Point Type"], ["areatext", "textbox", "Area Type"], ["pathtext", "wave-sine", "Type on a Path"]].map(a => ({ tool: a[0], icon: a[1], text: a[2] })); onPicked: (i, m) => page.app.setTool(m.tool) }
    }
    LetterParts { visible: page.some || ["text", "areatext", "pathtext"].indexOf(page.app.tool) >= 0; app: page.app; whole: true }
    Part {
        visible: page.some
        icon: "=resetspacing"
        text: "Spacing"
        Offer {
            app: page.app
            readonly property bool byHand: typeof page.look.kerning === "number"
            set: [{ key: "leading", name: "Leading", from: 1, to: Math.max(20, Math.round((page.look.size || 20) * 3)), step: 0.1, unit: " px" },
                  { key: "tracking", name: "Tracking", from: -200, to: 1000, rest: 0 },
                  { key: "pairs", name: "Kerning", kind: "list", options: page.list([["auto", "Metrics"], ["optical", "Optical"], ["hand", "Manual"]]) }]
                .concat(byHand ? [{ key: "kerning", name: "Kerning value", from: -200, to: 500, rest: 0 }] : [])
                .concat([{ key: "baselineShift", name: "Baseline shift", from: -100, to: 100, rest: 0, step: 0.5, unit: " px" }, { key: "hScale", name: "Width", from: 20, to: 300, rest: 100, unit: "%" }, { key: "vScale", name: "height", from: 20, to: 300, rest: 100, unit: "%" }, { key: "rotation", name: "Character rotation", from: -180, to: 180, rest: 0, unit: "°" }])
            values: ({ leading: Number(page.look.leading) || (page.look.size || 20) * (page.fit.auto_leading || 120) / 100, tracking: page.look.tracking, pairs: byHand ? "hand" : page.look.opticalKerning ? "optical" : "auto", kerning: page.look.kerning, baselineShift: page.look.baseline_shift, hScale: page.look.h_scale, vScale: page.look.v_scale, rotation: page.look.rotation })
            onChanged: (k, v, last) => {
                if (k === "pairs") page.app.vec("text.setFormat", { kerning: v === "hand" ? 0 : v });
                else page.app.live(k === "leading" || k === "tracking" ? "vec:text.setStyle" : "vec:text.setFormat", { [k]: v }, last);
            }
        }
        Acts {
            of: [{ text: "Auto Leading", tip: "Follows the font size", on: page.look.leading === undefined || page.look.leading === null, run: () => page.app.vec("text.setStyle", { leading: "auto" }) }, { text: "Reset Spacing", run: () => page.app.vec("type.resetTracking") }, { text: "Reset Scale", tip: "Restores the horizontal scale to 100%", run: () => page.app.vec("type.resetHorizontalScale") }, { text: "Scale Text Attributes", tip: "Applies the object\u2019s scale to its font sizes", run: () => page.app.vec("type.scaleTextAttributes") }]
            onPicked: (i, m) => m.run()
        }
    }
    Part {
        visible: page.some
        icon: "=renderingmargins"
        text: "Rendering & Margins"
        fold: true
        key: "studio-type-render"
        Offer {
            app: page.app
            set: [{ key: "antiAlias", name: "Anti-aliasing", kind: "list", options: page.list([["none", "None"], ["sharp", "Sharp"], ["crisp", "Crisp"], ["strong", "Strong"]]) }, { key: "hangs", name: "Optical Margin Alignment", kind: "switch" }, { key: "fractional", name: "Fractional Widths", kind: "switch" }]
            values: ({ antiAlias: page.t.edges || "sharp", hangs: page.t.hangs === true, fractional: page.t.fractional !== false })
            onChanged: (k, v, last) => { if (k === "antiAlias") page.format(k, v, last); else page.app.vec(k === "hangs" ? "type.opticalMarginAlignment" : "type.fractionalWidths", { on: v }) }
        }
    }
    Part {
        id: extra
        visible: page.some
        icon: "=opentype"
        text: "OpenType"
        fold: true
        key: "studio-opentype"
        // what this font has: its kinds of letters, and the names it gives its sets
        property var has: []
        readonly property string face: open && page.some ? page.look.font_family + "\n" + (page.look.font_style || "Regular") : ""
        onFaceChanged: look()
        Component.onCompleted: look()
        function look() { const f = face; if (f.length) page.app.engine.ask("peek", { id: "text.glyphCategories", params: { family: f.split("\n")[0], style: f.split("\n")[1] } }, (v, e) => { if (f === extra.face) extra.has = e.length ? [] : v.categories || [] }) }
        readonly property var now: page.look.features || []
        function on(tag, byItself) { return now.some(f => f === tag || f.indexOf(tag + "=") === 0) || (byItself && now.indexOf("-" + tag) < 0) }
        function can(id) { return has.some(c => c.id === id) }
        readonly property var tags: [["liga", "Standard Ligatures", "ligatures", true], ["calt", "Contextual Alternates", "", true], ["dlig", "Discretionary Ligatures", "ligatures"], ["swsh", "Swash", "swashes"], ["salt", "Stylistic Alternates", "stylisticAlternates"], ["titl", "Titling Alternates", ""], ["ordn", "Ordinals", ""], ["frac", "fractions", "fractions"], ["smcp", "Small Caps (OpenType)", "smallCaps"], ["c2sc", "Capitals to Small Caps", "c2sc"], ["sups", "Superscript Figures", "sups"], ["subs", "Subscript Figures", "subs"], ["numr", "Numerators", "numr"], ["dnom", "Denominators", "dnom"], ["hist", "Historical Forms", "hist"], ["hlig", "Historical Ligatures", "hlig"]].filter(a => !a[2].length || extra.can(a[2]))
        Choices {
            columns: 2
            model: extra.tags.map(a => ({ tag: a[0], text: a[1], on: extra.on(a[0], a[3] === true) }))
            onPicked: (i, m) => page.app.vec("text.setStyle", { featureChanges: [(m.on ? "-" : "") + m.tag] })
        }
        Offer {
            app: page.app
            set: [{ key: "form", name: "Figures", kind: "list", options: page.list([["", "Default"], ["lnum", "Lining"], ["onum", "Oldstyle"]]) }, { key: "wide", name: "Figure width", kind: "list", options: page.list([["", "Default"], ["tnum", "Tabular"], ["pnum", "Proportional"]]) }]
            values: ({ form: extra.on("onum") ? "onum" : extra.on("lnum") ? "lnum" : "", wide: extra.on("tnum") ? "tnum" : extra.on("pnum") ? "pnum" : "" })
            onChanged: (k, v) => page.app.vec("text.setStyle", { featureChanges: (k === "form" ? ["lnum", "onum"] : ["tnum", "pnum"]).map(f => (f === v ? "" : "-") + f) })
        }
        readonly property var sets: has.filter(c => /^ss\d\d$/.test(c.id))
        Label { visible: extra.sets.length > 0; name: "Stylistic Sets" }
        Choices {
            visible: extra.sets.length > 0
            raw: true
            columns: 2
            model: extra.sets.map(c => ({ tag: c.id, text: c.name || Theme.cap("set " + Number(c.id.slice(2))), on: extra.on(c.id) }))
            onPicked: (i, m) => page.app.vec("text.setStyle", { featureChanges: [(m.on ? "-" : "") + m.tag] })
        }
        // one letter that is marked can have another of its forms
        readonly property var one: { const m = page.t.marked; return m && m[1] > m[0] && m[1] - m[0] < 5 ? m[0] : -1 }
        property var forms: null
        readonly property string asks: open && one >= 0 ? one + " " + page.app.doc.step + face : ""
        onAsksChanged: { const a = asks; if (!a.length) forms = null; else page.app.engine.ask("peek", { id: "text.glyphAlternates", params: { id: page.t.id, start: one } }, (v, e) => { if (a === extra.asks) extra.forms = e.length ? null : v }) }
        Item {
            readonly property var gids: extra.forms ? [null].concat(extra.forms.alternates.map(a => a.gid).filter(g => g !== extra.forms.default)) : []
            readonly property int at: extra.forms ? Math.max(0, gids.indexOf(extra.forms.chosen)) : 0
            function go(by) { page.app.vec("text.setGlyphAlternate", { id: page.t.id, start: extra.one, gid: gids[(at + by + gids.length) % gids.length] }) }
            id: form
            visible: gids.length > 1
            width: parent.width; height: Theme.px(28)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Glyph alternate"; font.pixelSize: Theme.fsSmall }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                SmallButton { icon: "caret-left"; tip: "Previous Alternate"; onClicked: form.go(-1) }
                Txt { width: Theme.px(52); horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter; text: (form.at + 1) + " of " + form.gids.length; font.pixelSize: Theme.fsSmall }
                SmallButton { icon: "caret-right"; tip: "Next Alternate"; onClicked: form.go(1) }
            }
        }
        Txt { visible: !form.visible; width: parent.width; wrapMode: Text.Wrap; text: "Select one character to step through its alternates."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
    Part {
        visible: page.some
        icon: "=paragraph"
        text: "Paragraph"
        Offer {
            app: page.app
            set: [{ key: "leftIndent", name: "Left indent", from: -100, to: 300, rest: 0, unit: " px" }, { key: "rightIndent", name: "Right indent", from: -100, to: 300, rest: 0, unit: " px" }, { key: "firstLineIndent", name: "First-line indent", from: -100, to: 300, rest: 0, unit: " px" }, { key: "spaceBefore", name: "Space before", from: 0, to: 200, rest: 0, unit: " px" }, { key: "spaceAfter", name: "Space after", from: 0, to: 200, rest: 0, unit: " px" },
                  { key: "romanHangingPunctuation", name: "Roman Hanging Punctuation", kind: "switch" }]
            values: ({ leftIndent: page.p.left_indent, rightIndent: page.p.right_indent, firstLineIndent: page.p.first_line_indent, spaceBefore: page.p.space_before, spaceAfter: page.p.space_after, romanHangingPunctuation: page.p.roman_hanging === true })
            onChanged: (k, v, last) => page.format(k, v, last)
        }
    }
    Part {
        id: items
        visible: page.some
        icon: "list-bullets"
        text: "Bullets & Numbering"
        fold: true
        key: "studio-list"
        readonly property var l: page.p.list || null
        Choices {
            columns: 4
            raw: true
            model: [["none", null, "none"], ["bullet", "dot", "•"], ["bullet", "dash", "–"], ["bullet", "circle", "○"], ["bullet", "square", "■"], ["number", "arabic", "1. 2."], ["number", "twoDigits", "01. 02."], ["number", "upperLetters", "A. B."], ["number", "lowerLetters", "a. b."], ["number", "upperRoman", "I. II."], ["number", "lowerRoman", "i. ii."]]
                .map(a => ({ kind: a[0], look: a[1], text: a[0] === "none" ? Theme.cap("none") : a[2], tip: a[0] === "none" ? "No List" : a[0] === "bullet" ? "Bullet: " + a[1] + "s" : "Numbered List", on: !items.l ? a[0] === "none" : items.l.number ? items.l.number === a[1] : items.l.bullet === a[1] }))
            onPicked: (i, m) => page.app.vec("text.setFormat", m.kind === "none" ? { list: "none" } : { list: m.kind, [m.kind]: m.look })
        }
        Offer {
            visible: items.l !== null
            app: page.app
            set: [{ key: "listLevel", name: "level", from: 1, to: 9, rest: 1 }, { key: "listAlign", name: "Marker position", kind: "choice", options: [{ text: "left", value: "left" }, { text: "At indent", value: "right" }] }]
                .concat(items.l && items.l.number ? [{ key: "startNumber", name: "Start at", kind: "number" }] : [])
            values: ({ listLevel: items.l ? items.l.level || 1 : 1, listAlign: items.l ? items.l.align || "left" : "left", startNumber: items.l ? items.l.start : null })
            onChanged: (k, v, last) => page.format(k, k === "startNumber" ? Math.max(1, Math.round(v)) : v, last)
        }
        Acts { visible: items.l !== null; of: [{ text: "Continue numbering", tip: "Continues from the previous list", run: () => page.app.vec("text.setFormat", { restartNumbering: false }) }, { text: "Convert to Text", tip: "Converts the markers to editable text", run: () => page.app.vec("text.convertListToText") }]; onPicked: (i, m) => m.run() }
    }
    Part {
        visible: page.some
        icon: "=compositionhyphenation"
        text: "Composition & Hyphenation"
        fold: true
        key: "studio-breaks"
        Offer {
            app: page.app
            set: [{ key: "composer", name: "Composer", kind: "list", options: page.list([["singleLine", "Single-line Composer"], ["everyLine", "Every-line Composer"], ["balanced", "Balance Lines"]]) }, { key: "noBreak", name: "No Break", kind: "switch" }, { key: "hyphenate", name: "Hyphenate", kind: "switch" }]
                .concat(page.p.hyphenate === true ? [{ key: "wordsLongerThan", name: "Words longer than", from: 1, to: 25, rest: 5 }, { key: "afterFirst", name: "After first", from: 1, to: 15, rest: 3 }, { key: "beforeLast", name: "Before last", from: 1, to: 15, rest: 3 }, { key: "hyphenLimit", name: "Hyphen limit", from: 0, to: 25, rest: 0 }, { key: "hyphenateCapitalized", name: "Hyphenate capitalized words", kind: "switch" }] : [])
            values: ({ composer: page.p.composer || "everyLine", noBreak: page.look.noBreak === true, hyphenate: page.p.hyphenate === true, wordsLongerThan: page.cut.words_longer_than, afterFirst: page.cut.after_first, beforeLast: page.cut.before_last, hyphenLimit: page.cut.hyphen_limit, hyphenateCapitalized: page.cut.capitalized })
            onChanged: (k, v, last) => page.format(k, v, last)
        }
        Drop {
            id: tongue
            readonly property var all: page.list([["en-US", "English (US)"], ["en-GB", "English (UK)"], ["de", "German"], ["fr", "French"], ["es", "Spanish"], ["it", "Italian"], ["pt", "Portuguese"], ["nl", "Dutch"], ["hr", "Croatian"], ["pl", "Polish"], ["cs", "Czech"], ["sv", "Swedish"], ["da", "Danish"], ["fi", "Finnish"], ["ru", "Russian"], ["tr", "Turkish"]])
            width: parent.width; implicitHeight: Theme.px(28)
            anchors.verticalCenter: undefined
            placeholder: "Language"
            options: all
            current: { const o = all.find(o => o.value === page.look.language); return o ? o.text : String(page.look.language || "") }
            onPicked: (i, v) => page.app.vec("text.setFormat", { language: v })
        }
        Label { name: "Justification" }
        Repeater {
            model: [["wordSpacing", "word_spacing", "Word spacing", 0, 300], ["letterSpacing", "letter_spacing", "Letter spacing", -50, 100], ["glyphScaling", "glyph_scaling", "Glyph scaling", 50, 200]]
            delegate: Column {
                id: just
                required property var modelData
                readonly property var v: page.fit[modelData[1]] || (modelData[0] === "wordSpacing" ? [80, 100, 133] : modelData[0] === "letterSpacing" ? [0, 0, 0] : [100, 100, 100])
                width: parent.width
                spacing: Theme.px(4)
                Txt { text: Theme.cap(just.modelData[2]) + ", %"; font.pixelSize: Theme.fsSmall }
                Pairs {
                    columns: 3
                    model: [{ name: "Minimum", value: just.v[0] }, { name: "Desired", value: just.v[1] }, { name: "Maximum", value: just.v[2] }]
                    // (the other two make room: the engine takes them only in order)
                    onTyped: (i, n) => page.app.vec("text.setFormat", { [just.modelData[0]]: just.v.map((o, k) => k === i ? n : k < i ? Math.min(o, n) : Math.max(o, n)) })
                }
            }
        }
    }
    Part {
        id: stops
        visible: page.some
        icon: "arrow-line-right"
        text: "Tabs"
        fold: true
        key: "studio-tabs"
        readonly property var l: page.p.tabs || []
        function put(i, v) { const n = l.map(t => ({ position: t.position, align: t.align, leader: t.leader || "" })); if (v === null) n.splice(i, 1); else n[i] = Object.assign(n[i] || { align: "left", leader: "" }, v); page.app.vec("text.tabs.set", { stops: n }) }
        tools: [SmallButton { icon: "plus"; tip: "Add Tab Stop"; onClicked: { if (!stops.open) stops.toggle(); stops.put(stops.l.length, { position: (stops.l.length ? stops.l[stops.l.length - 1].position : 0) + 40 }) } }]
        Txt { visible: !stops.l.length; width: parent.width; wrapMode: Text.Wrap; text: "Default tab stops are evenly spaced. Add a tab stop to set a position."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: stops.l.length
            delegate: Row {
                id: stop
                required property int index
                readonly property var it: stops.l[index] || ({ position: 0, align: "left", leader: "" })
                width: parent.width
                spacing: Theme.px(4)
                NumBox { width: Theme.px(74); name: "at"; value: String(+Number(stop.it.position).toFixed(1)); onTyped: (v) => stops.put(stop.index, { position: Math.max(0, v) }) }
                Choices { width: Theme.px(112); flat: true; columns: 4; model: [["left", "text-align-left", "Left-Justified"], ["center", "text-align-center", "Center-Justified"], ["right", "text-align-right", "Right-Justified"], ["decimal", "number-circle-one", "Decimal-Justified"]].map(a => ({ value: a[0], icon: a[1], tip: a[2], on: stop.it.align === a[0] })); onPicked: (i, m) => stops.put(stop.index, { align: m.value }) }
                SmallButton { icon: "dots-three"; tip: "Dot Leader"; on: String(stop.it.leader || "").length > 0; onClicked: stops.put(stop.index, { leader: on ? "" : ". " }) }
                SmallButton { icon: "trash"; tip: "Delete"; onClicked: stops.put(stop.index, null) }
            }
        }
    }
    Part {
        visible: page.some && page.t.on === "area"
        icon: "=toolareatext"
        text: "Area Type Options"
        Offer {
            app: page.app
            set: [{ key: "columns", name: "Columns", from: 1, to: 12, rest: 1 }, { key: "rows", name: "Rows", from: 1, to: 12, rest: 1 }, { key: "gutter", name: "Gutter", from: 0, to: 100, rest: 18, unit: " px" }, { key: "inset", name: "Inset spacing", from: 0, to: 100, rest: 0, unit: " px" },
                  { key: "verticalAlign", name: "Align", kind: "list", options: page.list([["top", "Top"], ["center", "Centered"], ["bottom", "Bottom"], ["justify", "Justify"]]) },
                  { key: "fit", name: "Overflow", kind: "list", options: page.list([["none", "Overset"], ["autoHeight", "Auto Size"], ["shrinkText", "Shrink to Fit"], ["block", "Scale Lines to Width"]]) },
                  { key: "firstBaseline", name: "First Baseline", kind: "list", options: page.list([["ascent", "Ascent"], ["capHeight", "Cap Height"], ["xHeight", "x-Height"], ["leading", "Leading"], ["fixed", "Fixed"]]) },
                  { key: "flow", name: "Text flow", kind: "choice", options: [{ text: "Vertical", value: "columns" }, { text: "Horizontal", value: "rows" }] }]
            values: ({ columns: page.t.area.columns, rows: page.t.area.rows, gutter: page.t.area.gutter, inset: page.t.area.inset, verticalAlign: page.t.area.verticalAlign, fit: typeof page.t.area.fit === "object" ? Object.keys(page.t.area.fit)[0] : page.t.area.fit || "none", firstBaseline: page.t.area.firstBaseline, flow: page.t.area.flow || "columns" })
            onChanged: (k, v, last) => page.app.live("vec:text.areaOptions", { [k]: v }, last)
        }
        Acts {
            of: [{ text: "Fit Headline", tip: "Tracks the first line to fill the width", id: "text.fitHeadline" }, { text: "Convert to Point Type", tip: "Removes line wrapping", id: "type.convertToPointType" }]
            onPicked: (i, m) => page.app.vec(m.id)
        }
    }
    Part {
        visible: page.some && page.t.on === "path"
        icon: "=toolpathtext"
        text: "Type on a Path Options"
        Offer {
            app: page.app
            set: [{ key: "start", name: "Start at", from: 0, to: 1, step: 0.01, rest: 0 }, { key: "spacing", name: "Spacing", from: -50, to: 50, rest: 0, unit: " px" }, { key: "effect", name: "Character", kind: "list", options: page.list([["rainbow", "Characters follow the path"], ["skew", "Skew"], ["3dRibbon", "3D Ribbon"], ["stairStep", "Stair Step"], ["gravity", "Gravity"]]) }, { key: "alignToPath", name: "Align to path", kind: "list", options: page.list([["baseline", "Baseline"], ["center", "Center"], ["ascender", "Ascender"], ["descender", "Descender"]]) }]
            values: ({ start: page.t.start, spacing: page.t.spacing, effect: page.t.effect, alignToPath: page.t.align })
            onChanged: (k, v, last) => page.app.live("vec:type.pathOptions", { [k]: v }, last)
        }
        Acts { of: [{ text: "Center on Top", tip: "Closed paths only", run: () => page.app.vec("type.pathCenter.top") }, { text: "Center on Bottom", tip: "Closed paths only", run: () => page.app.vec("type.pathCenter.bottom") }, { text: "Flip", run: () => page.app.vec("type.pathOptions", { flip: true }) }, { text: "Fit to Path", tip: "Scales the type to the path length", on: page.t.dynamic === true, run: () => page.app.vec("type.dynamicText", { on: page.t.dynamic !== true }) }]; onPicked: (i, m) => m.run() }
    }
    Repeater {
        model: [["para", "Paragraph Styles", "paragraph"], ["char", "Character Styles", "text-aa"]]
        delegate: Part {
            id: styles
            required property var modelData
            readonly property string kind: modelData[0]
            readonly property string mine: String((kind === "para" ? page.p.style_name : page.look.style_name) || "")
            property var l: []
            readonly property string asks: open && page.some ? "s" + page.app.doc.step : ""
            onAsksChanged: look()
            Component.onCompleted: look()
            function look() { if (asks.length) page.app.engine.ask("peek", { id: kind + "Style.list" }, (v, e) => { if (!e.length) styles.l = v.styles.filter(s => s.name.charAt(0) !== "[") }) }
            function does(what, params) { page.app.vec(kind + "Style." + what, params || {}, () => look()) }
            visible: page.some
            icon: modelData[2]
            text: modelData[1]
            fold: true
            key: "studio-style-" + kind
            tools: [SmallButton { icon: "plus"; tip: "New Style from Selection"; onClicked: { if (!styles.open) styles.toggle(); let n = 1; while (styles.l.some(s => s.name === Theme.cap("style " + n))) n++; styles.does("new", { name: Theme.cap("style " + n) }) } }]
            Txt { visible: !styles.l.length; width: parent.width; wrapMode: Text.Wrap; text: "No styles. Styles store formatting; text using a style updates when the style changes."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
            Repeater {
                model: styles.l.length
                delegate: ListRow {
                    id: st
                    required property int index
                    readonly property var it: styles.l[index] || ({ name: "", uses: 0 })
                    text: it.name
                    on: it.name === styles.mine
                    sub: it.uses > 0 ? "Used " + it.uses + "×" : ""
                    onClicked: styles.does("apply", { name: it.name, clearOverrides: true })
                    tools: [
                        SmallButton { icon: "arrows-clockwise"; tip: "Redefine Style from Selection"; onClicked: styles.does("redefine", { name: st.it.name }) },
                        SmallButton { icon: "trash"; tip: "Delete"; onClicked: styles.does("delete", { name: st.it.name }) }
                    ]
                }
            }
        }
    }
    Part {
        id: spell
        visible: page.some
        icon: "=checkspelling"
        text: "Spelling & Special Characters"
        fold: true
        key: "studio-spell"
        property var word: null             // the first the dictionary doesn't know
        property var better: []
        property bool fine: false
        readonly property string now: page.t.id + " " + page.app.doc.step
        onNowChanged: { fine = false; if (word) check() }
        function check() {
            page.app.engine.ask("peek", { id: "text.spelling.check", params: { ids: [page.t.id], max: 1 } }, (v, e) => {
                if (e.length) { page.app.say(page.app.plain(e), "warn"); return }
                word = v.words[0] || null; better = []; fine = !word;
                if (word) page.app.engine.ask("peek", { id: "text.spelling.suggest", params: { word: word.word, lang: word.lang, max: 6 } }, (r, x) => { if (!x.length) better = r.suggestions });
            });
        }
        Acts { of: [{ text: "Check Spelling", run: () => spell.check() }, { text: "Smart Punctuation", tip: "Typographic quotes, dashes and ellipses", run: () => page.app.vec("type.smartPunctuation", { spaces: true, fractions: true }) }]; onPicked: (i, m) => m.run() }
        Txt { visible: spell.fine; text: "No spelling errors"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Txt { visible: spell.word !== null; width: parent.width; wrapMode: Text.Wrap; text: spell.word ? "“" + spell.word.word + "” is not in the dictionary" + (spell.better.length ? ". Suggestions:" : "") : ""; font.pixelSize: Theme.fsSmall }
        Choices { visible: spell.word !== null && spell.better.length > 0; raw: true; columns: 2; model: spell.better.map(b => ({ text: b })); onPicked: (i, m) => { const w = spell.word; page.app.vec("text.spelling.change", { to: m.text, words: [{ id: w.id, start: w.start, end: w.end }] }) } }
        Label { name: "Insert" }
        Choices {
            raw: true
            columns: 6
            model: [["enDash", "–", "dash"], ["emDash", "—", "Em Dash"], ["ellipsis", "…", "ellipsis"], ["bullet", "•", "bullet"], ["copyright", "©", "copyright"], ["registered", "®", "registered"], ["trademark", "™", "trademark"], ["section", "§", "Section"], ["doubleLeftQuote", "“", "Opening Quote"], ["doubleRightQuote", "”", "Closing Quote"], ["nonBreakingSpace", "␣", "Nonbreaking Space"], ["singleLeftQuote", "\u2018", "Opening Single Quote"], ["singleRightQuote", "\u2019", "Closing Single Quote"], ["paragraph", "\u00b6", "Paragraph Symbol"], ["=\u00b0", "\u00b0", "Degree"], ["=\u00d7", "\u00d7", "Multiplication Sign"], ["=\u20ac", "\u20ac", "Euro"], ["discretionaryHyphen", "-", "Discretionary Hyphen"], ["emSpace", "Em", "Em Space"], ["enSpace", "En", "En Space"], ["thinSpace", "Thin", "Thin Space"], ["hairSpace", "Hair", "Hair Space"], ["forcedLineBreak", "\u21b5", "Forced Line Break"]].map(a => ({ id: a[0], text: a[1], tip: a[2] }))
            onPicked: (i, m) => page.app.vec("type.insert", m.id.charAt(0) === "=" ? { text: m.id.slice(1) } : { char: m.id })
        }
    }
    TextParts { width: parent.width; app: page.app }
    Part {
        visible: page.some
        icon: "swap"
        text: "Convert"
        Acts {
            of: [{ text: page.t.vertical ? "Horizontal Type" : "Vertical Type", id: "type.orientation." + (page.t.vertical ? "horizontal" : "vertical") }, page.t.on === "point" ? { text: "Convert to Area Type", tip: "Wraps text at the box edge", id: "type.convertToAreaType" } : null, { text: "Create Outlines", tip: "Text is no longer editable", id: "type.createOutlines" }]
            onPicked: (i, m) => page.app.vec(m.id)
        }
        Drop {
            visible: page.t.on !== "area"
            width: parent.width; implicitHeight: Theme.px(28)
            anchors.verticalCenter: undefined
            searchable: false
            placeholder: "Dynamic Text Shape"
            options: page.list([["circle", "Circle"], ["arch", "Arch"], ["bow", "Bow"]])
            onPicked: (i, v) => page.app.vec("type.dynamicTextPreset", { preset: v })
        }
    }
    // the fonts of the whole document, and another in the place of one
    Part {
        id: fonts
        icon: "text-t"
        text: "Fonts in Document"
        fold: true
        key: "studio-fonts"
        property var l: []
        property string from: ""
        readonly property string asks: open ? "f" + page.app.doc.step : ""
        onAsksChanged: look()
        Component.onCompleted: look()
        function look() { if (asks.length) page.app.engine.ask("peek", { id: "text.fonts" }, (v, e) => { fonts.l = e.length ? [] : v }) }
        Txt { visible: !fonts.l.length; width: parent.width; wrapMode: Text.Wrap; text: "No type in this layer."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: fonts.l.length
            delegate: ListRow {
                required property int index
                readonly property var it: fonts.l[index] || ({ family: "", style: "" })
                text: it.family + " " + (it.style || "")
                sub: it.missing ? "Missing" : it.objects + (it.objects === 1 ? " object" : " objects")
                on: fonts.from === it.family
                onClicked: fonts.from = fonts.from === it.family ? "" : it.family
            }
        }
        Label { visible: fonts.from.length > 0; name: "Replace With" }
        FontField { visible: fonts.from.length > 0; app: page.app; rows: 5; current: fonts.from; onUse: (f) => { page.app.vec("text.replaceFont", { from: { family: fonts.from }, to: { family: f } }); fonts.from = "" } }
    }
    Commands { app: page.app; group: "type" }
}
