use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_word::Word;

#[test]
fn pointer_pictures_comments_and_find() {
    let mut c = Client::new::<Word>();
    c.ask("type", json!({ "text": "one two three two" })).unwrap();
    c.ask("watch", json!({ "key": "page:0", "page": 0, "scale": 1.0 })).unwrap();
    let (w, h, px) = c.pictures["page:0"].clone();
    assert_eq!((w as f64, h as f64), (c.state["pages"][0][0].as_f64().unwrap(), c.state["pages"][0][1].as_f64().unwrap()));
    assert!(px.chunks(4).any(|p| p[0] < 80) && px[0] == 0xf5);
    let k = c.state["caret"].clone();
    let (x, y) = (k["x"].as_f64().unwrap() - 4.0, k["y"].as_f64().unwrap() + 5.0);
    c.ask("press", json!({ "page": 0, "x": x, "y": y, "count": 2 })).unwrap();
    assert_eq!(c.state["sel"]["rects"].as_array().unwrap().len(), 1);
    c.run("review.newComment", json!({ "text": "which two?" })).unwrap();
    assert_eq!(c.state["comments"][0]["text"], "which two?");
    assert!(c.state["comments"][0]["y"].is_number());
    let r = c.ask("find", json!({ "text": "two" })).unwrap();
    assert_eq!(r["count"], 2);
    assert_eq!(c.state["find"]["marks"].as_array().unwrap().len(), 2);
    c.run("review.trackChanges", json!({ "value": true })).unwrap();
    c.ask("type", json!({ "text": "second" })).unwrap();
    let kinds: Vec<&Value> = c.state["changes"].as_array().unwrap().iter().map(|c| &c["kind"]).collect();
    assert_eq!(kinds.len(), 2, "{kinds:?}");
}

#[test]
fn equations_are_typed_in_place() {
    let mut c = Client::new::<Word>();
    c.run("insert.equation", json!({ "linear": "" })).unwrap();
    for ch in "x^2+1 ".chars() {
        c.ask("type", json!({ "text": ch.to_string() })).unwrap();
    }
    assert!(c.state["caret"]["equation"].is_array(), "{}", c.state["caret"]);
    assert!(c.state["caret"]["latex"].as_str().unwrap().contains("^{2}+1"), "{}", c.state["caret"]);
    c.ask("key", json!({ "key": "Escape" })).unwrap();
    assert!(c.state["caret"].get("equation").is_none());
}

#[test]
fn a_new_document_is_set_as_a_book_and_designs_are_tried_beside_it() {
    let mut c = Client::new::<Word>();
    c.ask("type", json!({ "text": "" })).unwrap();
    let styles = c.state["styles"].as_array().unwrap().clone();
    let of = |n: &str| styles.iter().find(|s| s["id"] == n).unwrap().clone();
    assert_eq!((of("Normal")["font"].as_str(), of("Heading1")["bold"].as_bool()), (Some("Libertinus Serif"), Some(true)));
    assert_eq!(c.state["doc"]["canUndo"], false);
    c.ask("type", json!({ "text": "words" })).unwrap();
    for (k, id, p) in [("lines", "design.styleSet", json!({ "name": "lines" })), ("shaded", "design.styleSet", json!({ "name": "shaded" }))] {
        c.ask("watch", json!({ "key": k, "what": "try", "width": 220, "run": [[id, p]] })).unwrap();
    }
    c.ask("watch", json!({ "key": "eq", "what": "try", "width": 220, "equation": "a^2+b^2=c^2", "aspect": 4.5 })).unwrap();
    c.ask("run", json!({ "id": "layout.pageSetup" })).unwrap();
    let ink = |k: &str| c.pictures[k].2.chunks(4).filter(|p| p[0] < 170).count();
    assert!(ink("eq") > 60, "the equation is drawn: {}", ink("eq"));
    assert_eq!(c.pictures["lines"].0, 220);
    assert_ne!(c.pictures["lines"].2, c.pictures["shaded"].2);
    if let Ok(to) = std::env::var("STRIPS") {
        for k in ["lines", "shaded"] {
            let p = &c.pictures[k];
            std::fs::write(format!("{to}/w-{k}.{}x{}", p.0, p.1), &p.2).unwrap();
        }
    }
    assert_eq!(c.state["words"], 1);
}

#[test]
fn a_drag_on_a_slider_is_undone_at_once() {
    let mut c = Client::new::<Word>();
    c.ask("type", json!({ "text": "words" })).unwrap();
    c.ask("key", json!({ "key": "Home", "shift": true })).unwrap();
    for (i, n) in [14, 20, 31].into_iter().enumerate() {
        c.ask("run", json!({ "id": "format.size", "params": { "size": n }, "again": i > 0 })).unwrap();
    }
    assert_eq!(c.state["format"]["size"], 31.0);
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(c.state["format"]["size"], 12.0);
    assert_eq!(c.state["words"], 1);
}

#[test]
fn the_panels_are_told_what_is_set() {
    let mut c = Client::new::<Word>();
    c.ask("type", json!({ "text": "words" })).unwrap();
    let look = |c: &Client, k: &str| c.state["para"]["look"][k].clone();
    assert_eq!((look(&c, "levels"), look(&c, "borders")), (json!(null), json!(null)));
    c.ask("run", json!({ "id": "para.numbering", "params": { "kind": "numberedParen" } })).unwrap();
    assert_eq!(look(&c, "levels")[0], json!(["decimal", "%1)"]));
    c.ask("run", json!({ "id": "para.borders", "params": { "kind": "bottom" } })).unwrap();
    assert_eq!((look(&c, "borders")["bottom"].clone(), look(&c, "borders")["top"].clone()), (json!(true), json!(false)));
    c.ask("run", json!({ "id": "list.multilevelPreset", "params": { "preset": "article" } })).unwrap();
    assert!(c.state["doc"]["headings"][0][1].as_str().unwrap().starts_with("Article"));
    c.ask("run", json!({ "id": "design.pageColor", "params": { "color": "eef2e2" } })).unwrap();
    assert!(c.state["doc"]["pageColor"].as_str().unwrap().eq_ignore_ascii_case("eef2e2"));
}

#[test]
fn a_chart_takes_another_size_and_stays_itself() {
    let mut c = Client::new::<Word>();
    c.ask("new", json!({})).unwrap();
    c.run("insert.chart", json!({ "type": "line", "title": "Kept", "legend": "none" })).unwrap();
    let was = c.state["sel"]["object"].clone();
    for (k, w) in [200, 180, 150].into_iter().enumerate() {
        c.ask("run", json!({ "id": "arrange.bounds", "params": { "width": w }, "again": k > 0 })).unwrap();
    }
    let now = &c.state["sel"]["object"];
    assert_eq!((now["w"].as_f64(), now["h"].as_f64()), (Some(150.0), was["h"].as_f64()));
    assert_eq!(now["it"]["chart"], was["it"]["chart"]);
    // the whole drag is one step back
    c.run("edit.undo", json!({})).unwrap();
    c.run("select.objects", json!({ "index": 0 })).ok();
    assert_eq!(c.state["sel"]["object"]["w"], was["w"]);
    assert_eq!(c.state["sel"]["object"]["it"]["chart"], was["it"]["chart"]);
    c.run("insert.smartArt", json!({ "layout": "cycle", "items": ["One", "Two"] })).unwrap();
    let art = c.state["sel"]["object"]["it"].clone();
    c.run("arrange.bounds", json!({ "height": 90 })).unwrap();
    assert_eq!(c.state["sel"]["object"]["h"], 90.0);
    assert_eq!(c.state["sel"]["object"]["it"], art);
}

#[test]
fn a_picture_remembers_what_was_done_to_it() {
    let mut c = Client::new::<Word>();
    c.ask("new", json!({})).unwrap();
    let png = std::env::temp_dir().join(format!("shade-word-done-{}.png", std::process::id()));
    std::fs::write(&png, PNG).unwrap();
    c.run("insert.picture", json!({ "path": png })).unwrap();
    c.run("select.objects", json!({ "index": 0 })).ok();
    let done = |c: &Client| c.state["sel"]["object"]["it"]["done"].clone();
    assert_eq!(done(&c), json!({}));
    c.run("picture.corrections", json!({ "brightness": 30, "contrast": 0, "sharpen": 0 })).unwrap();
    c.run("picture.style", json!({ "style": "rounded" })).unwrap();
    assert_eq!((done(&c)["light"]["brightness"].clone(), done(&c)["style"].clone()), (json!(30), json!("rounded")));
    c.run("edit.undo", json!({})).unwrap();
    c.run("select.objects", json!({ "index": 0 })).ok();
    assert_eq!((done(&c)["light"]["brightness"].clone(), done(&c)["style"].clone()), (json!(30), Value::Null));
    c.run("picture.color", json!({ "mode": "grayscale" })).unwrap();
    assert_eq!((done(&c)["light"].clone(), done(&c)["color"]["mode"].clone()), (Value::Null, json!("grayscale")));
    c.run("picture.reset", json!({})).unwrap();
    assert_eq!(done(&c), json!({}));
    std::fs::remove_file(png).ok();
}

/// Eight by eight, in many colors.
const PNG: &[u8] = &[137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 8, 0, 0, 0, 8, 8, 2, 0, 0, 0, 75, 109, 41, 220, 0, 0, 0, 110, 73, 68, 65, 84, 120, 156, 13, 201, 49, 1, 0, 65, 8, 3, 193, 87, 130, 8, 68, 68, 4, 34, 82, 111, 141, 8, 68, 68, 229, 223, 180, 243, 85, 209, 133, 138, 41, 92, 108, 113, 69, 138, 175, 154, 110, 212, 76, 227, 102, 155, 107, 210, 47, 68, 11, 137, 17, 22, 43, 78, 68, 47, 134, 30, 52, 204, 224, 97, 135, 27, 50, 47, 76, 27, 153, 49, 54, 107, 206, 196, 47, 150, 94, 180, 204, 226, 101, 151, 91, 178, 47, 142, 62, 116, 204, 225, 99, 143, 59, 114, 47, 66, 7, 133, 9, 14, 27, 46, 36, 252, 94, 108, 80, 1, 181, 68, 207, 17, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];

/// What a panel sets, it has to be told of again: a pick that isn't would look as if it had done nothing.
#[test]
fn what_is_picked_is_told() {
    let mut c = Client::new::<Word>();
    c.ask("type", json!({ "text": "halo" })).unwrap();
    for s in ["basic", "lines", "casual", "centered", "minimalist", "default"] {
        c.run("design.styleSet", json!({ "name": s })).unwrap();
        assert_eq!(c.state["doc"]["styleSet"], s);
    }
    c.run("insert.shape", json!({ "shape": "rect" })).unwrap();
    let end = c.state["sel"]["focus"].clone();
    let mut start = end.clone();
    start["off"] = json!(end["off"].as_u64().unwrap() - 3);
    c.run("select.range", json!({ "anchor": start, "focus": end })).unwrap();
    for k in [[35, 117, 143], [200, 80, 20]] {
        c.run("shape.fill", json!({ "color": format!("{:02x}{:02x}{:02x}", k[0], k[1], k[2]) })).unwrap();
        assert_eq!(c.state["sel"]["object"]["it"]["fill"], json!(k), "an opaque fill is its color alone");
    }
}
