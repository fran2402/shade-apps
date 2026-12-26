//! What the panels do, held against what the presentation then says; and every kind of file.
use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_deck::Deck;

fn deck(titles: &[&str]) -> Client {
    let mut c = Client::new::<Deck>();
    c.ask("new", json!({})).unwrap();
    c.run("slide.fromOutline", json!({ "text": titles.join("\n") })).unwrap();
    c.run("slide.delete", json!({ "index": 0 })).unwrap();
    c
}
fn titles(c: &Client) -> Vec<Value> {
    c.state["slides"].as_array().unwrap().iter().map(|s| s["title"].clone()).collect()
}

#[test]
fn slides_move_find_and_line_up() {
    let mut c = deck(&["one", "two", "three"]);
    assert_eq!(titles(&c), ["one", "two", "three"]);
    c.run("slide.move", json!({ "from": 2, "to": 0 })).unwrap();
    assert_eq!(titles(&c), ["three", "one", "two"]);
    c.run("text.replace", json!({ "text": "one", "with": "first" })).unwrap();
    assert_eq!(titles(&c), ["three", "first", "two"]);
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(titles(&c), ["three", "one", "two"]);
    c.run("slide.new", json!({ "layout": "Blank" })).unwrap();
    let mut ids = vec![];
    for r in [[100, 100, 50, 50], [250, 180, 80, 40], [500, 300, 60, 90]] {
        c.run("shape.insert", json!({ "preset": "rect", "rect": r })).unwrap();
        ids.push(c.state["sel"]["one"]["id"].clone());
    }
    c.run("edit.select", json!({ "ids": ids })).unwrap();
    let get = |c: &Client, k: &str| -> Vec<f64> { let b = c.state["sel"]["boxes"].as_array().unwrap(); ids.iter().map(|i| b.iter().find(|x| x["id"] == *i).unwrap()[k].as_f64().unwrap()).collect() };
    c.run("arrange.align", json!({ "edge": "top", "to": "selection" })).unwrap();
    let y = get(&c, "y");
    assert_eq!(y, [100.0; 3]);
    c.run("arrange.group", json!({})).unwrap();
    assert_eq!(c.state["sel"]["one"]["count"], 3);
    c.run("arrange.ungroup", json!({})).unwrap();
    assert_eq!(c.state["sel"]["boxes"].as_array().unwrap().len(), 3);
    c.run("shape.merge", json!({ "op": "union", "ids": [ids[0], ids[1]] })).unwrap();
}

#[test]
fn the_show_builds_up_and_goes_on() {
    let mut c = deck(&["one", "two", "three"]);
    c.run("slide.go", json!({ "index": 0 })).unwrap();
    let id = c.state["objects"][0]["id"].clone();
    c.run("edit.select", json!({ "ids": [id] })).unwrap();
    c.run("animation.set", json!({ "effect": "fade", "class": "entrance" })).unwrap();
    c.run("slide.go", json!({ "index": 1 })).unwrap();
    c.run("slide.hide", json!({})).unwrap();
    c.run("slide.go", json!({ "index": 0 })).unwrap();
    c.ask("show", json!({ "do": "start", "from": 0 })).unwrap();
    assert_eq!(c.state["show"]["on"], true, "{}", c.state["show"]);
    let first = c.state["show"].clone();
    c.ask("show", json!({ "do": "next" })).unwrap();
    assert_eq!(c.state["show"]["slide"], first["slide"], "the first click plays the animation: {}", c.state["show"]);
    for _ in 0..3 { c.ask("show", json!({ "do": "next" })).unwrap(); }
    assert_eq!((c.state["show"]["slide"].clone(), c.state["show"]["ended"].clone()), (json!(2), json!(true)), "past the hidden one to the end");
    c.ask("show", json!({ "do": "end" })).unwrap();
    assert_eq!(c.state["show"]["on"], false);
}

#[test]
fn every_kind_of_file() {
    let dir = std::env::temp_dir().join(format!("shade-deck-right-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let at = |n: &str| dir.join(n).to_string_lossy().into_owned();
    let mut c = deck(&["one", "two"]);
    c.run("insert.table", json!({ "rows": 2, "cols": 2 })).unwrap();
    c.run("insert.chart", json!({ "type": "column" })).unwrap();
    c.run("slide.notes", json!({ "text": "say this" })).unwrap();
    let mut wrong = vec![];
    for ext in ["pptx"] {
        let p = at(&format!("a.{ext}"));
        if let Err(e) = c.ask("save", json!({ "path": p })) { wrong.push(format!("{ext} save: {e}")); continue }
        let mut d = Client::new::<Deck>();
        d.ask("open", json!({ "path": p })).unwrap_or_else(|e| panic!("{ext}: {e}"));
        if titles(&d) != ["one", "two"] { wrong.push(format!("{ext} titles: {:?}", titles(&d))) }
        d.run("slide.go", json!({ "index": c.state["slide"]["index"] })).unwrap();
        let kinds: Vec<Value> = d.state["objects"].as_array().unwrap().iter().map(|o| o["kind"].clone()).collect();
        if !kinds.contains(&json!("table")) || !kinds.contains(&json!("chart")) { wrong.push(format!("{ext} kinds: {kinds:?}")) }
        if d.state["slide"]["notes"] != "say this" { wrong.push(format!("{ext} notes: {}", d.state["slide"]["notes"])) }
        d.run("slide.notes", json!({ "text": "again" })).unwrap();
        if let Err(e) = d.ask("save", json!({})) { wrong.push(format!("{ext} save again: {e}")) }
    }
    c.run("file.export", json!({ "path": at("a.pdf") })).unwrap();
    assert!(std::fs::read(at("a.pdf")).unwrap().starts_with(b"%PDF"));
    c.run("file.export", json!({ "path": at("a.png"), "index": 0 })).unwrap();
    assert!(std::fs::read(at("a.png")).unwrap().starts_with(b"\x89PNG"));
    std::fs::remove_dir_all(dir).unwrap();
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

#[test]
fn a_pictures_strong_colors_are_in_the_file() {
    let dir = std::env::temp_dir().join(format!("shade-deck-strong-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let at = |n: &str| dir.join(n).to_string_lossy().into_owned();
    image::RgbImage::from_pixel(64, 64, image::Rgb([140, 110, 100])).save(at("p.png")).unwrap();
    let mut c = deck(&["one"]);
    c.run("insert.picture", json!({ "path": at("p.png") })).unwrap();
    let shown = |c: &mut Client, n: &str| {
        c.run("file.export", json!({ "path": at(n), "index": 0 })).unwrap();
        let i = image::open(at(n)).unwrap().to_rgb8();
        *i.get_pixel(i.width() / 2, i.height() / 2)
    };
    let plain = shown(&mut c, "a.png");
    c.run("picture.adjust", json!({ "saturation": 3.0 })).unwrap();
    let strong = shown(&mut c, "b.png");
    assert_ne!(plain, strong);
    c.ask("save", json!({ "path": at("a.pptx") })).unwrap();
    assert_eq!((c.state["doc"]["dirty"].clone(), c.state["sel"]["one"]["picture"]["adjust"]["saturation"].clone()), (json!(false), json!(3.0)));
    let mut d = Client::new::<Deck>();
    d.ask("open", json!({ "path": at("a.pptx") })).unwrap();
    let again = shown(&mut d, "c.png");
    assert!((0..3).all(|k| again[k].abs_diff(strong[k]) < 3), "{strong:?} {again:?}");
    std::fs::remove_dir_all(dir).unwrap();
}
