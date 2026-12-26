use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::json;
use shade_office_deck::Deck;

#[test]
fn pointer_text_and_pictures() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("shape.insert", json!({ "preset": "ellipse", "rect": [100, 100, 200, 120] })).unwrap();
    c.ask("watch", json!({ "key": "slide", "what": "slide", "scale": 1.0 })).unwrap();
    let w = c.state["slides"][1]["id"].clone();
    c.ask("watch", json!({ "key": "thumb:x", "what": "thumb", "id": w, "width": 160 })).unwrap();
    assert_eq!((c.pictures["slide"].0, c.pictures["slide"].1), (960, 540));
    assert_eq!(c.pictures["thumb:x"].0, 160);
    let before = c.pictures["slide"].2.clone();
    c.ask("press", json!({ "x": 200, "y": 160, "tol": 4, "count": 1 })).unwrap();
    assert_eq!(c.state["sel"]["one"]["kind"], "shape");
    c.ask("drag", json!({ "x": 300, "y": 260, "tol": 4 })).unwrap();
    c.ask("release", json!({ "x": 300, "y": 260, "tol": 4 })).unwrap();
    let x = c.state["sel"]["boxes"][0]["x"].as_f64().unwrap();
    assert!((x - 200.0).abs() < 12.0, "{x}");
    assert_ne!(before, c.pictures["slide"].2);
    c.ask("type", json!({ "text": "halo" })).unwrap();
    assert!(c.state["sel"]["caret"].is_array());
    c.ask("key", json!({ "key": "Home", "shift": true })).unwrap();
    assert_eq!(c.state["sel"]["marks"].as_array().unwrap().len(), 1);
    c.ask("key", json!({ "key": "Escape" })).unwrap();
    assert!(c.state["sel"]["text"].is_null());
    assert_eq!(c.state["objects"][0]["text"], "halo");
}

#[test]
fn the_show_plays_animations_and_transitions() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("shape.insert", json!({ "preset": "rect", "rect": [100, 100, 700, 300] })).unwrap();
    c.run("animation.set", json!({ "effect": "fade", "duration": 60 })).unwrap();
    c.run("transition.set", json!({ "kind": "push", "duration": 80 })).unwrap();
    c.ask("show", json!({ "do": "start", "from": 0 })).unwrap();
    c.ask("watch", json!({ "key": "show", "what": "show", "w": 480, "h": 270 })).unwrap();
    assert_eq!(c.state["show"]["slide"], 0);
    c.ask("show", json!({ "do": "next" })).unwrap();
    assert_eq!((&c.state["show"]["slide"], &c.state["show"]["moving"]), (&json!(1), &json!(true)));
    std::thread::sleep(std::time::Duration::from_millis(120));
    c.ask("show", json!({ "do": "tick" })).unwrap();
    assert_eq!(c.state["show"]["moving"], false);
    let dark = |c: &Client| c.pictures["show"].2.chunks(4).filter(|p| p[0] < 200).count();
    assert_eq!(dark(&c), 0, "the shape waits for its click");
    c.ask("show", json!({ "do": "next" })).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(100));
    c.ask("show", json!({ "do": "tick" })).unwrap();
    assert!(dark(&c) > 5000);
    c.ask("show", json!({ "do": "next" })).unwrap();
    assert_eq!(c.state["show"]["ended"], true);
    c.ask("show", json!({ "do": "next" })).unwrap();
    assert_eq!(c.state["show"]["on"], false);
}

#[test]
fn typing_with_an_object_selected() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("insert.chart", json!({ "type": "column" })).unwrap();
    c.ask("type", json!({ "text": "x" })).unwrap();
    assert!(c.state["sel"]["text"].is_null(), "a chart takes no text");
    c.run("insert.table", json!({ "rows": 2, "cols": 2 })).unwrap();
    c.ask("type", json!({ "text": "one" })).unwrap();
    c.ask("key", json!({ "key": "Tab" })).unwrap();
    c.ask("type", json!({ "text": "two" })).unwrap();
    assert_eq!(c.run("text.find", json!({ "text": "one" })).unwrap()[0]["cell"], json!([0, 0]));
    assert_eq!(c.run("text.find", json!({ "text": "two" })).unwrap()[0]["cell"], json!([0, 1]));
}

#[test]
fn says_how_the_chosen_text_looks() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("shape.insert", json!({ "preset": "rect", "rect": [100, 100, 300, 200] })).unwrap();
    c.ask("type", json!({ "text": "halo" })).unwrap();
    c.ask("key", json!({ "key": "Escape" })).unwrap();
    c.run("format.color", json!({ "color": "#e0483a" })).unwrap();
    c.run("format.anchor", json!({ "anchor": "bottom" })).unwrap();
    c.run("format.autofit", json!({ "mode": "shrink" })).unwrap();
    let f = &c.state["format"];
    assert_eq!((&f["color"], &f["anchor"], &f["autofit"]), (&json!("#e0483a"), &json!("bottom"), &json!("shrink")));
    let icons = c.ask("icons", json!({})).unwrap();
    assert!(icons.as_array().unwrap().iter().all(|i| i["path"].is_string()));
}

#[test]
fn every_effect_and_change_has_its_strip() {
    let mut c = Client::new::<Deck>();
    let effects = c.run("animation.list", json!({})).unwrap();
    let changes = c.run("transition.list", json!({})).unwrap();
    let before = c.state["slides"].clone();
    let mut keys = vec![];
    for e in effects.as_array().unwrap() {
        let class = match e["class"].as_str().unwrap() {
            "entr" => "entrance",
            "emph" => "emphasis",
            "path" => "path",
            "exit" => "exit",
            _ => continue,
        };
        keys.push((format!("{class}:{}", e["id"]), json!({ "what": "try", "strip": "effect", "class": class, "effect": e["id"], "width": 128 })));
    }
    for k in changes.as_array().unwrap() {
        keys.push((format!("change:{}", k["id"]), json!({ "what": "try", "strip": "change", "kind": k["id"], "width": 128 })));
    }
    let more = |k: &str, id: &str, p: shade_office_bridge::serde_json::Value| (k.to_string(), json!({ "what": "try", "close": true, "run": [[id, p]], "width": 128 }));
    keys.push(more("pyramid", "insert.smartArt", json!({ "kind": "pyramid" })));
    keys.push(more("table", "insert.table", json!({ "rows": 4, "cols": 4 })));
    keys.push(("theme".into(), json!({ "what": "try", "here": true, "run": [["design.theme", { "name": "Ember" }]], "width": 128 })));
    let t = std::time::Instant::now();
    for (k, a) in &keys {
        let mut a = a.clone();
        a["key"] = json!(k);
        c.ask("watch", a).unwrap();
    }
    c.ask("run", json!({ "id": "document.inspect" })).unwrap();
    println!("{} strips in {:?}", keys.len(), t.elapsed());
    for (k, _) in &keys {
        let p = c.pictures.get(k).unwrap_or_else(|| panic!("no picture of {k}"));
        if let Ok(to) = std::env::var("STRIPS") {
            std::fs::write(format!("{to}/{}.{}x{}", k.replace('"', ""), p.0, p.1), &p.2).unwrap();
        }
    }
    assert_eq!(before, c.state["slides"], "trying changes nothing");
    assert_eq!(c.state["doc"]["canUndo"], false);
}

#[test]
fn a_drag_on_a_slider_is_undone_at_once() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("shape.insert", json!({ "preset": "rect", "rect": [100, 100, 200, 100] })).unwrap();
    let w = |c: &Client| c.state["sel"]["boxes"][0]["w"].as_f64().unwrap();
    for (i, n) in [210, 260, 300].into_iter().enumerate() {
        c.ask("run", json!({ "id": "shape.sizePosition", "params": { "w": n, "lockAspect": false }, "again": i > 0 })).unwrap();
    }
    assert_eq!(w(&c), 300.0);
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(w(&c), 200.0);
    // a drag that begins where nothing was done yet takes nothing else back
    c.ask("run", json!({ "id": "shape.sizePosition", "params": { "w": 200, "lockAspect": false }, "again": true })).unwrap();
    assert_eq!(c.state["sel"]["boxes"].as_array().unwrap().len(), 1);
}

#[test]
fn finds_misspelled_words_and_says_what_a_click_does() {
    let mut c = Client::new::<Deck>();
    c.ask("new", json!({})).unwrap();
    let id = c.run("insert.textBox", json!({ "text": "Teh wrnog rain" })).unwrap()["id"].clone();
    let all = c.run("review.spelling", json!({ "known": ["teh"] })).unwrap();
    let hit = all.as_array().unwrap().iter().find(|w| w["shape"] == id).unwrap();
    assert_eq!((&hit["word"], &hit["start"], &hit["end"]), (&json!("wrnog"), &json!(4), &json!(9)));
    c.run("review.spellingChange", json!({ "shape": id, "word": "wrnog", "to": "wrong", "all": true })).unwrap();
    assert!(!c.run("review.spelling", json!({ "known": ["teh"] })).unwrap().as_array().unwrap().iter().any(|w| w["shape"] == id));
    c.run("edit.select", json!({ "ids": [id] })).unwrap();
    assert_eq!(c.state["sel"]["one"]["click"], json!(null));
    c.run("shape.action", json!({ "action": "previous" })).unwrap();
    assert_eq!(c.state["sel"]["one"]["click"]["kind"], "previousSlide");
}

#[test]
fn the_show_does_as_it_was_told() {
    let mut c = Client::new::<Deck>();
    c.ask("new", json!({})).unwrap();
    for _ in 0..3 {
        c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    }
    c.run("slide.go", json!({ "index": 1 })).unwrap();
    for (x, action) in [(100, json!({ "action": "slide", "slide": 3 })), (400, json!({ "action": "url", "url": "https://example.com" })), (700, json!({ "action": "endShow" }))] {
        let id = c.run("shape.insert", json!({ "preset": "rect", "rect": [x, 100, 100, 100] })).unwrap()["id"].clone();
        c.run("edit.select", json!({ "ids": [id] })).unwrap();
        c.run("shape.action", action).unwrap();
    }
    let at = |c: &Client| (c.state["show"]["on"] == true).then(|| (c.state["show"]["slide"].as_u64().unwrap(), c.state["show"]["ended"] == true));
    let show = |c: &mut Client, d: &str, x: i32| c.ask("show", json!({ "do": d, "x": x, "y": 150, "from": 1 })).unwrap();
    show(&mut c, "start", 0);
    assert_eq!((show(&mut c, "over", 150), show(&mut c, "over", 300)), (json!(true), json!(false)));
    assert_eq!(show(&mut c, "click", 450), "https://example.com");
    assert_eq!(at(&c), Some((1, false)));
    show(&mut c, "click", 150);
    assert_eq!(at(&c), Some((3, false)));
    show(&mut c, "back", 0);
    show(&mut c, "go", 0);
    c.ask("show", json!({ "do": "go", "slide": 1 })).unwrap();
    show(&mut c, "click", 300);
    assert_eq!(at(&c), Some((2, false)), "beside them a click goes on");
    c.ask("show", json!({ "do": "go", "slide": 1 })).unwrap();
    show(&mut c, "click", 750);
    assert_eq!(at(&c), None);

    // only slides 2 and 3, over and over
    c.run("show.setup", json!({ "from": 2, "to": 3, "loop": true })).unwrap();
    c.ask("show", json!({ "do": "start" })).unwrap();
    let mut seen = vec![at(&c).unwrap().0];
    for _ in 0..3 {
        show(&mut c, "next", 0);
        seen.push(at(&c).unwrap().0);
    }
    assert_eq!(seen, [1, 2, 1, 2]);
    show(&mut c, "end", 0);
    c.run("show.setup", json!({ "from": null, "to": null, "loop": false })).ok();
    c.run("show.customShow", json!({ "name": "Short", "slides": [0, 3] })).unwrap();
    c.run("show.setup", json!({ "custom": "Short" })).unwrap();
    c.ask("show", json!({ "do": "start" })).unwrap();
    show(&mut c, "next", 0);
    assert_eq!(at(&c), Some((3, false)));
    show(&mut c, "next", 0);
}

#[test]
fn says_what_a_cell_and_the_foot_of_a_slide_are_set_to() {
    let mut c = Client::new::<Deck>();
    c.run("insert.table", json!({ "rows": 2, "cols": 2 })).unwrap();
    c.run("table.cellFill", json!({ "color": "#336699" })).unwrap();
    c.run("table.cellAlign", json!({ "anchor": "middle", "align": "center" })).unwrap();
    let cell = c.state["sel"]["one"]["table"]["cell"].clone();
    assert_eq!((cell["anchor"].clone(), cell["align"].clone()), (json!("middle"), json!("center")), "{cell}");
    assert!(cell["fill"].to_string().contains("rgb"), "{cell}");
    c.run("design.headerFooter", json!({ "slideNumber": true })).unwrap();
    c.run("design.hideBackgroundGraphics", json!({ "hide": true })).unwrap();
    assert_eq!((c.state["footer"]["slideNumber"].clone(), c.state["slide"]["bare"].clone()), (json!(true), json!(true)), "{}", c.state["footer"]);
}

/// What a panel sets, it has to be told of again: a pick that isn't would look as if it had done nothing.
#[test]
fn what_is_picked_is_told() {
    let mut c = Client::new::<Deck>();
    c.run("slide.new", json!({ "layout": "blank" })).unwrap();
    c.run("insert.table", json!({ "rows": 3, "cols": 3 })).unwrap();
    for b in ["all", "none", "outside", "none", "inside", "none", "top", "none", "left"] {
        c.run("table.borders", json!({ "which": b })).unwrap();
        assert_eq!(c.state["sel"]["one"]["table"]["lines"], b);
    }
    c.run("shape.insert", json!({ "preset": "rect", "rect": [100, 100, 200, 100] })).unwrap();
    for i in [3, 10, 24] {
        c.run("shape.quickStyle", json!({ "index": i })).unwrap();
        assert_eq!(c.state["sel"]["one"]["worn"]["quick"], i);
    }
    c.run("insert.smartArt", json!({ "kind": "process" })).unwrap();
    assert!(c.state["sel"]["one"]["diagram"]["colors"].is_string(), "{}", c.state["sel"]["one"]["diagram"]);
    c.run("design.colors", json!({ "name": "Ocean" })).unwrap();
    assert_eq!((&c.state["deck"]["scheme"], &c.state["colors"][4]), (&json!("Ocean"), &json!("#006494")));
}
