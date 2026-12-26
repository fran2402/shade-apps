//! What the panels do, held against what the document then says; and every kind of file.
use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_word::Word;

fn written(lines: &[&str]) -> Client {
    let mut c = Client::new::<Word>();
    c.ask("new", json!({})).unwrap();
    for (i, l) in lines.iter().enumerate() {
        if i > 0 {
            c.ask("key", json!({ "key": "Return" })).unwrap();
        }
        c.ask("type", json!({ "text": l })).unwrap();
    }
    c
}
fn at(p: Value, off: u64) -> Value {
    json!({ "story": "body", "path": p, "off": off })
}
fn choose(c: &mut Client, p: u64, a: u64, b: u64) {
    c.run("select.range", json!({ "anchor": at(json!([p]), a), "focus": at(json!([p]), b) })).unwrap();
}
/// The text as a plain text file has it.
fn plain(c: &mut Client) -> String {
    static N: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
    let p = std::env::temp_dir().join(format!("shade-right-{}-{}.txt", std::process::id(), N.fetch_add(1, std::sync::atomic::Ordering::Relaxed)));
    c.run("file.save", json!({ "path": p, "copy": true })).unwrap();
    let t = std::fs::read_to_string(&p).unwrap();
    std::fs::remove_file(p).unwrap();
    t.replace("\r\n", "\n").trim_start_matches('\u{feff}').to_string()
}

#[test]
fn case_find_sort_and_undo() {
    let mut c = written(&["the quick fox", "pear", "apple", "fig"]);
    for (mode, want) in [("upper", "THE QUICK fox"), ("title", "The Quick fox"), ("lower", "the quick fox"), ("sentence", "The quick fox"), ("toggle", "tHE QUICK fox")] {
        choose(&mut c, 0, 0, 9);
        c.run("format.changeCase", json!({ "mode": mode })).unwrap();
        assert_eq!(plain(&mut c).lines().next().unwrap(), want, "{mode}");
    }
    c.run("select.range", json!({ "anchor": at(json!([1]), 0), "focus": at(json!([3]), 3) })).unwrap();
    c.run("para.sort", json!({})).unwrap();
    assert!(plain(&mut c).to_lowercase().contains("apple\nfig\npear"), "{}", plain(&mut c));
    c.run("edit.replaceAll", json!({ "text": "fig", "with": "grape" })).unwrap();
    assert!(plain(&mut c).to_lowercase().contains("apple\ngrape\npear"));
    c.run("edit.undo", json!({})).unwrap();
    c.run("edit.undo", json!({})).unwrap();
    assert!(plain(&mut c).to_lowercase().contains("pear\napple\nfig"));
}

#[test]
fn tables_sort_add_up_and_turn_to_text() {
    let mut c = written(&["b\t2", "a\t10", "c\t3"]);
    c.run("select.all", json!({})).unwrap();
    c.run("table.fromText", json!({ "separator": "tab" })).unwrap();
    let cell = |r: u64, k: u64| at(json!([0, r, k, 0]), 0);
    c.run("caret.set", json!({ "pos": cell(0, 1) })).unwrap();
    assert!(c.state["table"].is_object());
    c.run("table.sort", json!({ "column": 1, "descending": true, "header": false })).unwrap();
    c.run("caret.set", json!({ "pos": cell(2, 1) })).unwrap();
    c.run("table.insertRowBelow", json!({})).unwrap();
    c.run("caret.set", json!({ "pos": cell(3, 1) })).unwrap();
    c.run("table.formula", json!({ "formula": "=SUM(ABOVE)" })).unwrap();
    c.run("table.toText", json!({ "separator": "tab" })).unwrap();
    let t = plain(&mut c);
    assert!(t.starts_with("a\t10\nc\t3\nb\t2\n\t15"), "{t:?}");
}

#[test]
fn contents_notes_sources_and_changes() {
    let mut c = written(&["", "First things", "Some words here.", "Second things", "More words."]);
    for p in [1, 3] {
        choose(&mut c, p, 0, 0);
        c.run("styles.apply", json!({ "style": "Heading1" })).unwrap();
    }
    choose(&mut c, 0, 0, 0);
    c.run("references.toc", json!({})).unwrap();
    let t = plain(&mut c);
    assert_eq!((t.matches("First things").count(), t.matches("Second things").count()), (2, 2), "{t}");
    let mut c = written(&["Claim one", "Claim two"]);
    choose(&mut c, 0, 9, 9);
    c.run("references.footnote", json!({ "text": "Because." })).unwrap();
    choose(&mut c, 1, 9, 9);
    c.run("references.citation", json!({ "source": { "tag": "Ada43", "kind": "book", "author": "Lovelace, Ada", "title": "Notes", "year": "1843" } })).unwrap();
    assert_eq!(c.state["cites"].as_array().unwrap().len(), 1);
    c.run("references.bibliography", json!({})).unwrap();
    let t = plain(&mut c);
    assert!(t.contains("Lovelace") && t.contains("1843") && t.contains("Notes"), "{t}");
    let mut c = written(&["one two three"]);
    c.run("review.trackChanges", json!({ "value": true })).unwrap();
    choose(&mut c, 0, 4, 7);
    c.ask("type", json!({ "text": "2" })).unwrap();
    assert_eq!(c.state["changes"].as_array().unwrap().len(), 2);
    c.run("review.rejectAll", json!({})).unwrap();
    assert_eq!(plain(&mut c).trim_end(), "one two three");
    c.run("edit.undo", json!({})).unwrap();
    c.run("review.acceptAll", json!({})).unwrap();
    assert_eq!(plain(&mut c).trim_end(), "one 2 three");
}

#[test]
fn every_kind_of_file_and_a_password() {
    let dir = std::env::temp_dir().join(format!("shade-word-right-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let at_ = |n: &str| dir.join(n).to_string_lossy().into_owned();
    let mut c = written(&["Big heading", "Plain and strong words", "in a cell"]);
    choose(&mut c, 0, 0, 0);
    c.run("styles.apply", json!({ "style": "Heading1" })).unwrap();
    choose(&mut c, 1, 10, 16);
    c.run("format.bold", json!({})).unwrap();
    let mut wrong = vec![];
    for ext in ["docx", "odt", "rtf", "html", "md", "txt"] {
        let p = at_(&format!("a.{ext}"));
        c.run("file.save", json!({ "path": p, "copy": true })).unwrap_or_else(|e| panic!("{ext}: {e}"));
        let mut d = Client::new::<Word>();
        d.ask("open", json!({ "path": p })).unwrap_or_else(|e| panic!("{ext}: {e}"));
        let t = plain(&mut d);
        if !(t.contains("Big heading") && t.contains("Plain and strong words") && t.contains("in a cell")) { wrong.push(format!("{ext} text: {t:?}")) }
        if ext != "txt" {
            if d.state["outline"][0]["text"] != "Big heading" { wrong.push(format!("{ext} outline: {}", d.state["outline"])) }
            choose(&mut d, 1, 10, 16);
            if d.state["format"]["bold"] != true { wrong.push(format!("{ext} bold: {}", d.state["format"]["bold"])) }
        }
        // opened, changed and saved under its own name
        choose(&mut d, 2, 0, 0);
        d.ask("type", json!({ "text": "now " })).unwrap();
        if let Err(e) = d.ask("save", json!({})) { wrong.push(format!("{ext} save: {e}")); continue }
        let mut f = Client::new::<Word>();
        f.ask("open", json!({ "path": p })).unwrap();
        if !plain(&mut f).contains("now in a cell") { wrong.push(format!("{ext} saved again: {:?}", plain(&mut f))) }
    }
    for ext in ["docx", "odt"] {
        let p = at_(&format!("p.{ext}"));
        c.run("file.encrypt", json!({ "password": "s3cret" })).unwrap();
        c.ask("save", json!({ "path": p })).unwrap();
        let mut d = Client::new::<Word>();
        if !d.ask("open", json!({ "path": p })).unwrap_err().to_lowercase().contains("password") { wrong.push(format!("{ext}: opens without")) }
        if d.ask("open", json!({ "path": p, "password": "no" })).is_ok() { wrong.push(format!("{ext}: opens with a wrong one")) }
        d.ask("open", json!({ "path": p, "password": "s3cret" })).unwrap();
        assert!(plain(&mut d).contains("strong"));
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
    c.run("file.exportPdf", json!({ "path": at_("a.pdf") })).unwrap();
    assert!(std::fs::read(at_("a.pdf")).unwrap().starts_with(b"%PDF"));
    std::fs::remove_dir_all(dir).unwrap();
}
