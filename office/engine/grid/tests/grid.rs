use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_grid::Grid;

fn fill(c: &mut Client) {
    for (cell, v) in [("A1", "z"), ("B1", "mass"), ("A2", "0.1"), ("B2", "1200"), ("A3", "0.5"), ("B3", "900"), ("A4", "1"), ("B4", "=B2-B3")] {
        c.ask("commit", json!({ "cell": cell, "input": v })).unwrap();
    }
}
fn cell<'a>(c: &'a Client, r: u64, k: u64) -> &'a Value {
    c.state["window"]["cells"].as_array().unwrap().iter().find(|x| x["r"] == r && x["c"] == k).unwrap()
}

#[test]
fn editing_picking_and_filling() {
    let mut c = Client::new::<Grid>();
    fill(&mut c);
    c.ask("pick", json!({ "r": 1, "c": 2 })).unwrap();
    c.ask("editing", json!({ "text": "=SUM(B2:B4)" })).unwrap();
    assert_eq!(c.state["editing"]["result"], "2400");
    assert_eq!(c.state["editing"]["refs"][0]["range"], "B2:B4");
    c.ask("commit", json!({ "input": "=SUM(B2:B4)", "move": "Return" })).unwrap();
    assert_eq!(c.state["sel"]["cell"], "C3");
    assert_eq!(c.state["editing"]["on"], false);
    c.ask("pick", json!({ "r": 1, "c": 3 })).unwrap();
    c.ask("pick", json!({ "r": 3, "c": 4, "extend": true })).unwrap();
    assert_eq!(c.state["sel"]["range"], "D2:E4");
    c.ask("commit", json!({ "input": "7", "fill": true })).unwrap();
    assert_eq!(c.state["stats"]["sum"], "42");
    c.ask("pick", json!({ "what": "col", "c": 1 })).unwrap();
    assert_eq!(c.state["sel"]["range"], "B:B");
    c.ask("copy", json!({})).unwrap();
    assert_eq!(c.ask("find", json!({ "what": "mass" })).unwrap()["count"], 1);
    assert_eq!(c.state["sel"]["cell"], "B1");
    assert!(c.ask("find", json!({ "what": "nothing here" })).unwrap()["count"] == 0);
}

#[test]
fn draws_what_stands_on_the_sheet() {
    let mut c = Client::new::<Grid>();
    fill(&mut c);
    c.run("insert.chart", json!({ "range": "A1:B4", "type": "line", "title": "Kernels" })).unwrap();
    assert_eq!(c.state["charts"][0]["title"], "Kernels");
    assert!(c.state["charts"][0]["prims"].as_array().unwrap().len() > 5);
    c.run("home.conditionalFormat", json!({ "range": "B2:B4", "rule": { "type": "dataBar" } })).unwrap();
    assert!(cell(&c, 1, 1)["bar"][0].as_f64().unwrap() > 0.5);
    c.run("insert.sparkline", json!({ "range": "B2:B4", "location": "D2" })).unwrap();
    assert_eq!(cell(&c, 1, 3)["sp"], 0);
    c.run("view.freezePanes", json!({ "cell": "B2" })).unwrap();
    c.ask("view", json!({ "x": 0, "y": 40000, "w": 800, "h": 600 })).unwrap();
    assert_eq!(c.state["window"]["rows"][0][0], 0, "the frozen row is always there");
    assert_eq!(cell(&c, 0, 1)["t"], "mass");
}

#[test]
fn a_drag_on_a_slider_is_undone_at_once_and_styles_say_how_they_look() {
    let mut c = Client::new::<Grid>();
    c.run("cell.set", json!({ "cell": "A1", "input": "7" })).unwrap();
    for (i, n) in [14, 20, 31].into_iter().enumerate() {
        c.ask("run", json!({ "id": "home.fontSize", "params": { "size": n }, "again": i > 0 })).unwrap();
    }
    assert_eq!(c.state["look"]["size"], 31.0);
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(c.state["look"]["size"], 11.0);
    let l = c.ask("looks", json!({})).unwrap();
    assert!(l["table"]["TableStyleMedium2"]["head"].is_string() && l["cell"]["Good"]["fill"] == "#c6efce", "{l}");
}

#[test]
fn the_panels_are_told_what_is_set() {
    let mut c = Client::new::<Grid>();
    c.run("cell.set", json!({ "cell": "A1", "input": "0.0005" })).unwrap();
    c.run("view.freezeTopRow", json!({})).unwrap();
    c.run("pageLayout.orientation", json!({ "orientation": "landscape" })).unwrap();
    let s = &c.state["sel"];
    assert_eq!((&s["freeze"], &s["print"]["sideways"]), (&json!([1, 0]), &json!(true)));
    let of = |n: &str| c.state["look"]["samples"].as_array().unwrap().iter().find(|x| x[0] == n).unwrap().clone();
    assert_eq!(of("General")[1], "0.0005");
    // too small for a fraction or a date: an example of one, and marked so
    assert_eq!((of("Fraction")[2].clone(), of("Short Date")[1].clone(), of("Short Date")[2].clone()), (json!(true), json!("12/23/2026"), json!(true)));
}

#[test]
fn finds_misspelled_words() {
    let mut c = Client::new::<Grid>();
    c.ask("new", json!({})).unwrap();
    c.run("cell.set", json!({ "cell": "B2", "input": "definately Teh rain" })).unwrap();
    let all = c.run("review.spelling", json!({ "known": ["teh"] })).unwrap();
    assert_eq!(all.as_array().map(Vec::len), Some(1), "{all}");
    assert_eq!((&all[0]["cell"], &all[0]["word"]), (&json!("B2"), &json!("definately")));
    c.run("review.changeSpelling", json!({ "cell": "B2", "word": "definately", "to": "definitely" })).unwrap();
    assert_eq!(c.run("review.spelling", json!({ "known": ["teh"] })).unwrap(), json!([]));
}

#[test]
fn says_how_a_chart_is_stacked_and_what_a_cell_allows() {
    let mut c = Client::new::<Grid>();
    c.ask("new", json!({})).unwrap();
    for (k, v) in [("A1", "a"), ("B1", "b"), ("A2", "1"), ("B2", "2"), ("A3", "3"), ("B3", "5")] {
        c.ask("commit", json!({ "cell": k, "input": v })).unwrap();
    }
    c.run("insert.chart", json!({ "type": "column", "range": "A1:B3" })).unwrap();
    let chart = |c: &Client| c.state["charts"][0].clone();
    assert_eq!((chart(&c)["type"].clone(), chart(&c)["grouping"].clone()), (json!("Column"), json!("clustered")));
    let id = chart(&c)["id"].clone();
    c.run("chart.set", json!({ "chart": id, "type": "column", "subtype": "stacked100" })).unwrap();
    assert_eq!((chart(&c)["type"].clone(), chart(&c)["grouping"].clone()), (json!("Column"), json!("stacked100")));
    c.run("data.validation", json!({ "type": "list", "formula1": "yes,no" })).unwrap();
    assert_eq!(c.state["sel"]["allows"]["kind"], "List", "{}", c.state["sel"]["allows"]);
    c.run("data.validation", json!({ "type": "any", "clear": true })).unwrap();
    assert!(c.state["sel"]["allows"].is_null());
}

/// What a panel sets, it has to be told of again: a pick that isn't would look as if it had done nothing.
#[test]
fn what_is_picked_is_told() {
    let mut c = Client::new::<Grid>();
    fill(&mut c);
    c.run("insert.table", json!({ "range": "A1:B4", "header": true })).unwrap();
    c.ask("pick", json!({ "r": 1, "c": 1 })).unwrap();
    for s in ["Good", "Total", "Heading 1", "Normal"] {
        c.run("home.cellStyle", json!({ "name": s })).unwrap();
        assert_eq!(c.state["look"]["style"], s);
    }
    for p in ["A4", "A3", "Letter"] {
        c.run("pageLayout.size", json!({ "paper": p })).unwrap();
        assert_eq!(c.state["sel"]["print"]["paper"], p);
    }
    c.ask("pick", json!({ "r": 8, "c": 1 })).unwrap();
    c.ask("pick", json!({ "r": 9, "c": 2, "extend": true })).unwrap();
    for b in ["all", "none", "outside", "none", "bottom", "doubleBottom", "none", "top"] {
        c.run("home.borders", json!({ "preset": b })).unwrap();
        assert_eq!(c.state["look"]["lines"], b);
    }
    c.run("insert.chart", json!({ "range": "A1:B4", "type": "column" })).unwrap();
    assert_eq!(c.state["charts"][0]["palette"], "colorful");
}
