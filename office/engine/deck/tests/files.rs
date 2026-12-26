// on its own: it sets, for the whole process, where copies for after a crash go
use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::json;
use shade_office_deck::Deck;

#[test]
fn builds_saves_and_reads_back() {
    let dir = std::env::temp_dir().join(format!("shade-deck-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    unsafe { std::env::set_var("XDG_DATA_HOME", &dir) };
    let f = dir.join("talk.pptx").to_string_lossy().into_owned();
    let mut c = Client::new::<Deck>();
    c.ask("unwatch", json!({})).unwrap();
    assert_eq!(c.state["doc"]["dirty"], false);
    let id = c.state["objects"][1]["id"].clone();
    c.run("text.set", json!({ "id": id, "text": "The halo model" })).unwrap();
    c.run("slide.notes", json!({ "text": "one two three four five" })).unwrap();
    assert_eq!(c.state["slides"][0]["title"], "The halo model");
    assert_eq!(c.state["slides"][0]["seconds"], 2.0);
    c.run("slide.new", json!({})).unwrap();
    assert_eq!(c.state["slide"]["index"], 1);
    assert_eq!(std::fs::read_dir(dir.join("shade-office/slides")).unwrap().count(), 2, "kept for after a crash");
    c.ask("save", json!({ "path": f })).unwrap();
    assert_eq!(c.state["doc"]["dirty"], false);
    assert_eq!(std::fs::read_dir(dir.join("shade-office/slides")).unwrap().count(), 0);
    let mut d = Client::new::<Deck>();
    d.ask("open", json!({ "path": f })).unwrap();
    assert_eq!(d.state["slides"].as_array().unwrap().len(), 2);
    assert_eq!(d.state["slides"][0]["notes"], "one two three four five");
    assert_eq!(d.state["doc"]["title"], "talk");
    d.run("slide.delete", json!({ "index": 1 })).unwrap();
    d.ask("save", json!({})).unwrap();
    c.run("slide.new", json!({})).unwrap();
    assert_eq!(c.ask("save", json!({})).unwrap_err(), "changed-on-disk");
    std::fs::remove_dir_all(dir).unwrap();
}
