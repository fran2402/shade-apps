pragma Singleton
import QtQuick
import Shade

// What printers and CUPS say, in plain words, and what a printer's attributes leave to choose from.
// Options keep their IPP names (media, sides, print-color-mode …) from the control to the job.
QtObject {
    // ── paper
    readonly property var papers: ({
        "iso_a4": "A4", "iso_a3": "A3", "iso_a5": "A5", "iso_a6": "A6", "iso_a2": "A2", "iso_a1": "A1", "iso_a0": "A0", "iso_a7": "A7", "iso_a8": "A8", "iso_b4": "B4", "iso_b3": "B3", "iso_b5": "B5", "jis_b5": "JIS B5", "jis_b4": "JIS B4",
        "na_letter": "Letter", "na_legal": "Legal", "na_ledger": "Tabloid", "na_super-b": "13 × 19 in", "custom_widescreen": "Screen 16:9", "custom_screen": "Screen 4:3", "custom_square": "Square 21 × 21 cm", "na_executive": "Executive", "na_invoice": "Statement", "na_foolscap": "Foolscap", "na_oficio": "Oficio",
        "na_index-4x6": "10 × 15 cm", "na_5x7": "13 × 18 cm", "na_index-3x5": "Index 3 × 5 in", "na_index-5x8": "Index 5 × 8 in", "oe_photo-l": "9 × 13 cm", "oe_square-photo": "Square photo", "na_govt-letter": "8 × 10 in", "na_govt-legal": "8 × 13 in",
        "iso_dl": "Envelope DL", "iso_c5": "Envelope C5", "iso_c6": "Envelope C6", "iso_b6": "B6", "iso_c4": "Envelope C4", "na_number-10": "Envelope No. 10", "na_monarch": "Envelope Monarch",
        "jpn_hagaki": "Postcard", "jpn_oufuku": "Reply postcard", "jpn_chou3": "Envelope Chou 3", "jpn_chou4": "Envelope Chou 4"
    })
    readonly property var usual: ["iso_a4", "na_letter", "iso_a3", "iso_a5", "iso_a6", "na_legal", "na_index-4x6", "na_5x7"]
    // what a PDF can be: any size there is
    readonly property var sizes: ["iso_a4_210x297mm", "na_letter_8.5x11in", "iso_a3_297x420mm", "iso_a5_148x210mm", "iso_a6_105x148mm", "na_legal_8.5x14in", "na_ledger_11x17in",
        "iso_a0_841x1189mm", "iso_a1_594x841mm", "iso_a2_420x594mm", "iso_a7_74x105mm", "iso_a8_52x74mm", "iso_b3_353x500mm", "iso_b4_250x353mm", "iso_b5_176x250mm", "iso_b6_125x176mm", "jis_b4_257x364mm", "jis_b5_182x257mm",
        "na_executive_7.25x10.5in", "na_invoice_5.5x8.5in", "na_foolscap_8.5x13in", "na_super-b_13x19in",
        "oe_photo-l_3.5x5in", "na_index-4x6_4x6in", "na_5x7_5x7in", "na_govt-letter_8x10in", "na_index-3x5_3x5in", "na_index-5x8_5x8in", "jpn_hagaki_100x148mm",
        "iso_dl_110x220mm", "iso_c4_229x324mm", "iso_c5_162x229mm", "iso_c6_114x162mm", "na_number-10_4.125x9.5in", "na_monarch_3.875x7.5in",
        "custom_square_210x210mm", "custom_widescreen_190.5x338.7mm", "custom_screen_190.5x254mm"]
    // a size of one's own: "custom_size_100x150mm". Where a printer takes any, it says from what to what
    function ownSize(w, h) { return "custom_size_" + Math.min(w, h) + "x" + Math.max(w, h) + "mm" }
    function isOwn(media) { return /^custom_size_/.test(media || "") }
    function ownRange(caps) {
        const at = k => { const m = (caps["media-supported"] || []).map(x => /^custom_(min|max)_([\d.]+)x([\d.]+)(mm|in)$/.exec(x)).find(x => x && x[1] === k); const u = m && m[4] === "in" ? 25.4 : 1; return m ? { w: m[2] * u, h: m[3] * u } : null };
        const a = at("min"), z = at("max");
        return a && z ? { from: Math.ceil(Math.min(a.w, a.h)), to: Math.floor(Math.max(z.w, z.h)), wide: Math.floor(Math.min(z.w, z.h)) } : null;
    }
    // "iso_a4_210x297mm" → { key: "iso_a4", w: 210, h: 297, name: "A4" }; null for what isn't a size
    function paper(media) {
        const m = /^(.+)_([\d.]+)x([\d.]+)(mm|in)$/.exec(media || "");
        if (!m || m[1].indexOf("custom_m") === 0) return null;
        const u = m[4] === "in" ? 25.4 : 1, w = +m[2] * u, h = +m[3] * u;
        const key = m[1].replace(/\.(fb|borderless|full-bleed|tray.*)$/, "").replace(/-(fullbleed|borderless)$/, "");
        const plain = key === m[1];
        const name = papers[key] || (Math.round(w) + " × " + Math.round(h) + " mm");
        return { media: media, key: key, w: w, h: h, name: name + (plain ? "" : ", borderless") };
    }
    function paperChoices(caps) {
        const out = [], seen = {};
        for (const m of caps["media-supported"] || []) {
            const p = paper(m);
            if (!p || seen[p.name]) continue;
            seen[p.name] = true;
            out.push(p);
        }
        const rank = p => { const i = usual.indexOf(p.key); return i < 0 ? 99 : i };
        const loaded = (caps["media-ready"] || []).map(m => (paper(m) || {}).key);
        return out.sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name))
                  .map(p => ({ value: p.media, text: p.name, sub: loaded.indexOf(p.key) >= 0 ? "loaded" : "" }));
    }
    readonly property var a4: ({ media: "iso_a4_210x297mm", key: "iso_a4", w: 210, h: 297, name: "A4" })
    readonly property var letter: ({ media: "na_letter_8.5x11in", key: "na_letter", w: 215.9, h: 279.4, name: "Letter" })
    readonly property var home: Qt.locale().measurementSystem === Locale.MetricSystem ? a4 : letter

    // ── the rest of what can be chosen
    readonly property var trays: ({ "auto": "Automatic", "main": "Main tray", "manual": "Manual feed", "alternate": "Other tray", "by-pass-tray": "Bypass tray", "large-capacity": "Large tray", "envelope": "Envelopes", "photo": "Photo tray", "rear": "Rear tray", "top": "Top tray", "middle": "Middle tray", "bottom": "Bottom tray", "side": "Side tray", "left": "Left tray", "right": "Right tray", "center": "Center tray", "disc": "Disc", "main-roll": "Roll" })
    readonly property var types: ({ "auto": "Automatic", "stationery": "Plain paper", "stationery-inkjet": "Inkjet paper", "stationery-letterhead": "Letterhead", "stationery-lightweight": "Thin paper", "stationery-heavyweight": "Thick paper", "stationery-preprinted": "Preprinted paper", "stationery-prepunched": "Punched paper", "stationery-colored": "Colored paper", "stationery-bond": "Bond paper", "stationery-recycled": "Recycled paper", "photographic": "Photo paper", "photographic-glossy": "Glossy photo paper", "photographic-high-gloss": "High-gloss photo paper", "photographic-semi-gloss": "Semi-gloss photo paper", "photographic-satin": "Satin photo paper", "photographic-matte": "Matte photo paper", "cardstock": "Card", "labels": "Labels", "envelope": "Envelopes", "transparency": "Transparencies", "disc": "Disc" })
    readonly property var bins: ({ "auto": "Automatic", "face-down": "Face down", "face-up": "Face up", "top": "Top", "bottom": "Bottom", "middle": "Middle", "side": "Side", "rear": "Rear", "center": "Center", "stacker": "Stacker", "mailbox-1": "Mailbox 1" })
    readonly property var finishes: ({ 4: "Staple", 5: "Punch", 6: "Cover", 7: "Bind", 8: "Saddle stitch", 9: "Edge stitch", 10: "Fold", 11: "Trim", 13: "Booklet", 20: "Staple, top left", 21: "Staple, bottom left", 22: "Staple, top right", 23: "Staple, bottom right", 28: "Two staples, left", 29: "Two staples, top", 30: "Two staples, right", 70: "Punch 2, left", 71: "Punch 2, top", 74: "Punch 2, left", 86: "Punch 4, left", 93: "Fold in half", 96: "Letter fold" })
    readonly property var scalings: [{ value: "auto", text: "Fit to page" }, { value: "fill", text: "Fill page" }, { value: "none", text: "Actual size" }]
    readonly property var margins: [{ value: "auto", text: "Automatic" }, { value: "0", text: "None" }, { value: "5", text: "Narrow, 5 mm" }, { value: "10", text: "Normal, 10 mm" }, { value: "20", text: "Wide, 20 mm" }, { value: "30", text: "Very wide, 30 mm" }]
    readonly property var orders: [{ value: "across", text: "Across, then down" }, { value: "down", text: "Down, then across" }, { value: "rtl", text: "Right to left" }]
    function words(k) { const s = String(k).replace(/^custom[-_]?/, "").replace(/[-_]+/g, " ").trim(); return s.charAt(0).toUpperCase() + s.slice(1) }
    function choices(caps, attr, names) {
        const out = [], seen = {};
        for (const v of caps[attr] || []) {
            const text = names[v] || words(v);
            if (seen[text]) continue;
            seen[text] = true;
            out.push({ value: String(v), text: text });
        }
        return out;
    }
    function finishChoices(caps) {
        const l = (caps["finishings-supported"] || []).filter(v => finishes[v]).map(v => ({ value: String(v), text: finishes[v] }));
        return l.length ? [{ value: "3", text: "None" }].concat(l) : [];
    }
    function hasColor(caps) { return caps["color-supported"] === true && (caps["print-color-mode-supported"] || ["color"]).some(m => m === "color") }
    function hasDuplex(caps) { return (caps["sides-supported"] || []).indexOf("two-sided-long-edge") >= 0 }
    function qualities(caps) {
        const l = caps["print-quality-supported"] || [];
        return [[3, "Draft"], [4, "Normal"], [5, "High"]].filter(q => l.indexOf(q[0]) >= 0).map(q => ({ value: String(q[0]), text: q[1] }));
    }

    // what a printer starts with: this person's own defaults, then the printer's
    function start(caps) {
        const u = caps.user || {}, d = (k, f) => u[k] !== undefined ? u[k] : caps[k + "-default"] !== undefined ? String(caps[k + "-default"]) : f;
        const all = paperChoices(caps), has = m => all.some(p => p.value === m);
        let media = d("media", "");
        if (!has(media)) { const k = (paper(media) || home).key; media = (all.find(p => (paper(p.value) || {}).key === k) || all[0] || { value: home.media }).value }
        return {
            copies: 1, collate: true, reverse: false, "page-set": "all", media: media,
            "media-source": u["media-source"] || "", "media-type": u["media-type"] || "",
            sides: hasDuplex(caps) ? d("sides", "one-sided") : "one-sided",
            "print-color-mode": hasColor(caps) ? (d("print-color-mode", "color") === "monochrome" ? "monochrome" : "color") : "monochrome",
            "print-quality": d("print-quality", "4"), "number-up": Number(d("number-up", 1)) || 1, "print-scaling": u["print-scaling"] || "auto", percent: 100,
            layout: "pages", poster: 2, order: "across", margin: "auto", border: false, orientation: "auto",
            finishings: u.finishings || "3", "output-bin": u["output-bin"] || ""
        };
    }
    // … and as the job says it: what the printer sees to. Where the pages go is worked out here (layout.h)
    function job(o, caps) {
        const j = { copies: String(o.copies), "number-up": "1", media: [isOwn(o.media) ? o.media.replace("custom_size_", "Custom.") : o.media, o["media-source"], o["media-type"]].filter(x => x && x !== "auto").join(",") };
        // (the backend that talks to a driverless printer knows tray and kind of paper only by their PPD names)
        const camel = k => k.split("-").map(w => w.charAt(0).toUpperCase() + w.slice(1)).join("");
        if (o["media-source"] && o["media-source"] !== "auto") j.InputSlot = camel(o["media-source"]);
        if (o["media-type"] && o["media-type"] !== "auto") j.MediaType = camel(o["media-type"]);
        if (hasDuplex(caps)) j.sides = o.sides;
        if (hasColor(caps)) j["print-color-mode"] = o["print-color-mode"];
        if (qualities(caps).length > 1) j["print-quality"] = o["print-quality"];
        if (o.copies > 1) { j["multiple-document-handling"] = o.collate ? "separate-documents-collated-copies" : "separate-documents-uncollated-copies"; j.Collate = o.collate ? "True" : "False" }
        if (o.finishings !== "3") j.finishings = o.finishings;
        if (o["output-bin"] && o["output-bin"] !== "auto") j["output-bin"] = o["output-bin"];
        return j;
    }

    // ── pages: "1-3, 8" → [0, 1, 2, 7]; null when it isn't that. count 0: any number goes
    function pages(text, count) {
        const out = [];
        for (const part of String(text).split(/[,;\s]+/).filter(p => p.length)) {
            const m = /^(\d*)(?:[-–](\d*))?$/.exec(part);
            if (!m || (!m[1] && !m[2])) return null;
            const a = m[1] ? +m[1] : 1, b = part.search(/[-–]/) >= 0 ? (m[2] ? +m[2] : count || a) : a;
            if (a < 1 || b < a || (count && a > count) || b - a > 20000) return null;
            for (let i = a; i <= (count ? Math.min(b, count) : b); i++) if (out.indexOf(i - 1) < 0) out.push(i - 1);
        }
        return out.length ? out : null;
    }
    function ranges(list, dash) {                      // [0, 1, 2, 7] → "1-3, 8"
        const l = list.slice().sort((a, b) => a - b), out = [];
        for (let i = 0; i < l.length; i++) {
            let j = i;
            while (j + 1 < l.length && l[j + 1] === l[j] + 1) j++;
            out.push(i === j ? String(l[i] + 1) : (l[i] + 1) + "-" + (l[j] + 1));
            i = j;
        }
        return out.join(dash || ", ");
    }
    function count(n, one, many) { return n + " " + (n === 1 ? one : many || one + "s") }

    // ── printers
    readonly property var reasons: ({
        "media-empty": "Out of paper", "media-needed": "Paper required", "media-low": "Paper low", "media-jam": "Paper jam", "input-tray-missing": "Tray missing",
        "toner-low": "Toner low", "toner-empty": "Out of toner", "marker-supply-low": "Ink low", "marker-supply-empty": "Out of ink", "marker-waste-full": "Waste tank full", "marker-waste-almost-full": "Waste tank almost full",
        "cover-open": "Cover open", "door-open": "Door open", "interlock-open": "Cover open", "offline": "Offline", "connecting-to-device": "Connecting", "timed-out": "Not responding", "shutdown": "Turned off",
        "output-area-full": "Output tray full", "output-area-almost-full": "Output tray almost full", "fuser-over-temp": "Overheated", "opc-near-eol": "Drum near end of life", "opc-life-over": "Drum at end of life", "cups-missing-filter": "Driver incomplete", "cups-insecure-filter": "Driver not usable", "spool-area-full": "Storage full"
    })
    function reason(r) { const k = r.replace(/-(error|warning|report)$/, ""); return reasons[k] || words(k) }
    // { text, tone: ok · busy · warn · stop, notes: [what it complains about] }
    function state(p) {
        const all = (p["printer-state-reasons"] || []).filter(r => r !== "none" && r !== "paused" && !/^(cups-ipp|cups-ps|com\.|org\.|marker-supply-info)/.test(r));
        const notes = all.map(reason).filter((r, i, l) => l.indexOf(r) === i);
        const bad = all.some(r => /-error$/.test(r)), msg = p["printer-state-message"] || "";
        if (p["printer-state"] === 5) return { text: "Paused", tone: "stop", notes: notes.length ? notes : msg.length && msg !== "Paused" ? [msg] : [] };
        if (all.some(r => /^(offline|timed-out|shutdown)/.test(r))) return { text: "Offline", tone: "stop", notes: notes.filter(n => n !== "Offline") };
        if (bad) return { text: notes[0], tone: "stop", notes: notes.slice(1) };
        if (p["printer-state"] === 4) return { text: "Printing", tone: "busy", notes: notes };
        if (notes.length) return { text: "Ready", tone: "warn", notes: notes };
        return { text: "Ready", tone: "ok", notes: [] };
    }
    function tone(t) { return t === "stop" ? Theme.red : t === "warn" ? Theme.orange : t === "busy" ? Theme.primary : Theme.green }
    function name(p) { return p ? p["printer-info"] || p["printer-name"] : "" }
    function where(p) { return p ? p["printer-location"] || "" : "" }
    function jobState(j) {
        const s = j["job-state"];
        return s === 3 ? "Waiting" : s === 4 ? "On hold" : s === 5 ? "Printing" : s === 6 ? "Stopped" : s === 7 ? "Canceled" : s === 8 ? "Failed" : "Printed";
    }
    function when(secs) {
        const d = new Date(secs * 1000), days = Math.round((new Date().setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 864e5);
        const t = Qt.formatTime(d, "HH:mm");
        return days === 0 ? t : days === 1 ? "yesterday " + t : Qt.formatDate(d, "MMM d") + ", " + t;
    }

    // the printer this person uses: the one chosen in Printers, else the last one, else the first
    function favorite(printers) {
        const names = printers.map(p => p["printer-name"]);
        return [Store.value("printer", ""), Store.value("lastPrinter", ""), names[0] || ""].find(n => names.indexOf(n) >= 0) || "";
    }
}
