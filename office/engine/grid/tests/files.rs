// on its own: it sets, for the whole process, where copies for after a crash go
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
fn enters_saves_and_reads_back() {
    let dir = std::env::temp_dir().join(format!("shade-grid-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    unsafe { std::env::set_var("XDG_DATA_HOME", &dir) };
    let f = dir.join("a.xlsx").to_string_lossy().into_owned();
    let mut c = Client::new::<Grid>();
    fill(&mut c);
    assert_eq!(cell(&c, 3, 1)["t"], "300");
    c.ask("pick", json!({ "r": 3, "c": 1 })).unwrap();
    assert_eq!(c.state["editing"]["input"], "=B2-B3");
    assert_eq!(c.state["editing"]["refs"].as_array().unwrap().len(), 2);
    assert_eq!(c.state["editing"]["refs"][1]["a"], 4);
    assert_eq!(c.state["stats"]["maxAt"], "B2");
    assert_eq!(std::fs::read_dir(dir.join("shade-office/sheets")).unwrap().count(), 2, "kept for after a crash");
    c.ask("save", json!({ "path": f })).unwrap();
    assert_eq!(c.state["doc"]["dirty"], false);
    assert_eq!(std::fs::read_dir(dir.join("shade-office/sheets")).unwrap().count(), 0);
    let mut d = Client::new::<Grid>();
    d.ask("open", json!({ "path": f })).unwrap();
    assert_eq!(cell(&d, 3, 1)["t"], "300");
    assert_eq!(d.state["doc"]["title"], "a");
    d.ask("commit", json!({ "cell": "B3", "input": "1000" })).unwrap();
    assert_eq!(cell(&d, 3, 1)["t"], "200");
    d.ask("save", json!({})).unwrap();
    c.ask("commit", json!({ "cell": "C1", "input": "x" })).unwrap();
    assert_eq!(c.ask("save", json!({})).unwrap_err(), "changed-on-disk");
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(c.state["doc"]["dirty"], false);
    std::fs::remove_dir_all(dir).unwrap();
}
