import QtQuick
import Shade

// Ask this document (local AI, Settings → Local AI → PDF; Ctrl+J): a question about the open
// file, answered from its own pages with each fact pointing at the page it came from ([n] chips:
// a click goes there). Short documents are read whole; longer ones are cut into pieces, embedded
// once (kept per file version in ~/.cache/shade-pdf/ai) and only the closest pieces are read:
// closest by meaning, by the words themselves (an embedding knows what "figure 12" is about, not
// which piece says "Figure 12."), and the page on screen ("what does this show?").
Item {
    id: da
    property var doc                         // the PdfDocument
    property Item under: null                // the pages it floats over (blurred behind it)
    property int seen: -1                    // the page on screen (from 0)
    signal jump(int page)
    signal closed()

    property string question: ""
    property var answer: null                // {busy, text, error, seconds, sources, busyText}
    property int job: 0
    property var pieces: null                // [{page, text, vec}] for the open file
    property string piecesKey: ""

    readonly property string cache: Os.cacheDir("shade-pdf") + "/ai/" + (doc ? doc.key : "") + ".json"

    function open() { visible = true; field.focusField() }
    function close() { stop(); visible = false; answer = null; question = ""; field.text = ""; closed() }
    function stop() { if (answer && answer.busy) { Ai.cancel(job); answer = null } }

    // the pages as text: pdftotext keeps page breaks as \f
    // (which only knows PDF files as they are on disk: the document's own text for everything else)
    function readPages(done) {
        const own = () => done(Array.from({ length: Math.min(400, doc.pageCount) }, (x, i) => ({ page: i, text: doc.pageText(i).trim() })).filter(p => p.text.length > 20));
        if (doc.encrypted || doc.dirty || !doc.editable) { own(); return; }
        Os.run(["pdftotext", "-layout", "-enc", "UTF-8", "-l", "400", doc.path, "-"], function (code, out) {
            done(code === 0 ? out.split("\f").map((t, i) => ({ page: i, text: t.replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n").trim() })).filter(p => p.text.length > 20) : []);
        }, "", 60000);
    }
    function cosine(a, b) { let s = 0; for (let i = 0; i < a.length; i++) s += a[i] * b[i]; return s }
    function norm(v) { let s = 0; for (const x of v) s += x * x; s = Math.sqrt(s) || 1; return v.map(x => x / s) }

    // what in the question names a place in the text: "figure 12", "Fig. 3b", "table 2", "eq. 10.62",
    // "section 4.1", "appendix B". Each becomes a pattern for the ways papers write it.
    readonly property var kinds: ["fig(?:ure|s?\\.)?s?", "tab(?:le|\\.)?s?", "eq(?:uation|n?\\.)?s?", "sec(?:tion|t?\\.)?s?|§",
                                  "appendix|app\\.", "chapter|ch\\.", "theorem|thm\\.", "lemma", "definition|def\\."]
    function refs(q) {
        const out = [];
        for (const words of kinds) {
            const re = new RegExp("(?:^|[^a-z])(?:" + words + ")\\s*\\(?([0-9]+(?:\\.[0-9]+)*[a-z]?|[A-Z](?:\\.[0-9]+)*)\\b", "gi");
            let m;
            while ((m = re.exec(q)) !== null)
                out.push(new RegExp("(?:^|[^a-z])(?:" + words + ")\\s*\\(?" + m[1].replace(/\./g, "\\.") + "(?![0-9]|\\.[0-9])", "i"));
        }
        return out;
    }
    readonly property var stopWords: ["what", "which", "where", "when", "does", "this", "that", "there", "their", "about", "with", "from",
                                 "have", "into", "they", "them", "show", "shows", "mean", "means", "represent", "represents", "explain", "document", "paper"]
    // how well a piece matches the question by its words: a named figure/table/… counts a lot,
    // each other word of the question in it a little
    function wordScore(text, rs, words) {
        let s = 0;
        for (const r of rs) if (r.test(text)) s += 0.6;
        const t = text.toLowerCase();
        let w = 0;
        for (const x of words) if (t.indexOf(x) >= 0) w += 0.04;
        return s + Math.min(w, 0.16);
    }

    // the closest pieces, or the whole thing if it fits: then the answer
    function ask(q) {
        q = q.trim();
        if (!q.length || !doc || !doc.pageCount) return;
        stop();
        question = q;
        const key = doc.key, t0 = Date.now();
        answer = { busy: true, busyText: "Reading " + doc.pageCount + (doc.pageCount === 1 ? " page" : " pages") };
        readPages(function (pages) {
            if (!da.doc || da.doc.key !== key || da.question !== q) return;
            if (!pages.length) { da.answer = { error: "This document has no text. Recognize text in the Document panel first." }; return; }
            const total = pages.reduce((n, p) => n + p.text.length, 0);
            if (total < 26000) { da.reply(q, pages, t0); return; }
            // long: pieces of ~1500 characters, each kept with its page
            const fresh = da.piecesKey === key && da.pieces ? da.pieces : (Os.readJson(da.cache) || null);
            const run = (pc) => {
                da.answer = { busy: true, busyText: "Searching " + pages.length + " pages" };
                Ai.embed(["search_query: " + q], function (ok, v) {
                    if (!ok || da.question !== q) { if (!ok) da.answer = { error: "Could not search the document: " + v }; return; }
                    const qv = da.norm(v[0]);
                    const rs = da.refs(q);
                    const words = [...new Set(q.toLowerCase().match(/[a-z0-9\u00c0-\u024f]{4,}/g) || [])].filter(w => da.stopWords.indexOf(w) < 0);
                    const ranked = pc.map(p => ({ p: p, s: da.cosine(qv, p.vec) + da.wordScore(p.text, rs, words) })).sort((a, b) => b.s - a.s);
                    // the closest seven, and what is on screen
                    const best = ranked.slice(0, 7).map(b => b.p);
                    for (const p of pc.filter(p => p.page === da.seen).slice(0, 2)) if (best.indexOf(p) < 0) best.push(p);
                    da.reply(q, best.map(p => ({ page: p.page, text: p.text })).sort((a, b) => a.page - b.page), t0);
                });
            };
            if (fresh && fresh.length) { da.pieces = fresh; da.piecesKey = key; run(fresh); return; }
            const pc = [];
            for (const p of pages)
                for (let at = 0; at < p.text.length; at += 1400) pc.push({ page: p.page, text: p.text.slice(at, at + 1500) });
            da.answer = { busy: true, busyText: "Indexing " + pages.length + " pages", progress: 0 };
            da.job = Ai.embed(pc.map(p => "search_document: " + p.text), function (ok, vecs) {
                if (da.question !== q) return;
                if (!ok) { da.answer = { error: "Could not index the document: " + vecs }; return; }
                pc.forEach((p, i) => p.vec = da.norm(vecs[i]));
                da.pieces = pc; da.piecesKey = key;
                Os.mkpath(Os.cacheDir("shade-pdf") + "/ai");
                Os.writeJson(da.cache, pc);
                run(pc);
            });
        });
    }
    function reply(q, parts, t0) {
        // numbered by the pages they came from: [n] in the answer is that page
        const pagesUsed = [...new Set(parts.map(p => p.page))];
        const ctx = parts.map(p => "[page " + (p.page + 1) + "]\n" + p.text).join("\n\n");
        const sys = "You answer questions about one document using only the excerpts given. Cite the page of each fact as [n] where n is the page number, "
                  + "right after the fact. If the excerpts don't hold the answer, say so plainly in one sentence. Be brief: two to five sentences. No preamble.";
        da.answer = { busy: true, busyText: "Reading " + pagesUsed.length + (pagesUsed.length === 1 ? " page" : " pages") + " · " + Ai.label(Ai.model("text")) };
        da.job = Ai.chat([{ role: "system", content: sys }, { role: "user", content: "Document: " + (doc.title || doc.fileName) + "\n\n" + ctx + "\n\nQuestion: " + q }],
                         { label: "reading " + doc.fileName, max: 400, ctx: 12288 },
            function (sofar) { if (da.question === q) da.answer = { busy: true, text: sofar, busyText: da.answer.busyText } },
            function (ok, out) {
                if (da.question !== q) return;
                if (!ok) { da.answer = { error: out }; return; }
                const cited = [...new Set((out.match(/\[(\d+)\]/g) || []).map(m => +m.slice(1, -1)))].filter(n => n >= 1 && n <= doc.pageCount).sort((a, b) => a - b);
                da.answer = { text: out.trim(), seconds: (Date.now() - t0) / 1000,
                              sources: cited.map(n => ({ n: n, label: "Page " + n, sub: (parts.find(p => p.page === n - 1) || { text: "" }).text.slice(0, 90).replace(/\s+/g, " ") })) };
            });
    }

    visible: false
    implicitHeight: box.implicitHeight
    Keys.onEscapePressed: { if (answer && answer.busy) stop(); else close() }

    Frost {
        id: box
        source: da.under
        width: parent.width
        implicitHeight: bcol.implicitHeight + Theme.s3 * 2
        border.color: Theme.aiCardEdge
        Column {
            id: bcol
            x: Theme.s3; y: Theme.s3
            width: parent.width - Theme.s3 * 2
            spacing: Theme.s3
            AiCard {
                visible: !!da.answer
                width: parent.width
                title: "from this document"
                icon: "chat-circle-text"
                busy: !!da.answer && !!da.answer.busy
                busyText: da.answer && da.answer.busyText || "Reading"
                text: da.answer && da.answer.text || ""
                error: da.answer && da.answer.error || ""
                seconds: da.answer && da.answer.seconds !== undefined ? da.answer.seconds : -1
                model: Ai.label(Ai.model("text"))
                sources: da.answer && da.answer.sources || []
                closable: !!da.answer && !da.answer.busy
                onSourceClicked: (n) => da.jump(n - 1)
                onStop: da.stop()
                onClosed: da.answer = null
            }
            AiAsk {
                id: field
                width: parent.width
                scope: "this document"
                placeholder: "Ask about this document"
                busy: !!da.answer && !!da.answer.busy
                onAsked: (q) => da.ask(q)
                onEscaped: { if (da.answer && da.answer.busy) da.stop(); else da.close() }
            }
        }
    }
}
