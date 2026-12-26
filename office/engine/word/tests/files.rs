// on its own: it sets, for the whole process, where copies for after a crash go
use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::json;
use shade_office_word::Word;

fn place(name: &str) -> std::path::PathBuf {
    let d = std::env::temp_dir().join(format!("shade-word-{}-{name}", std::process::id()));
    std::fs::create_dir_all(&d).unwrap();
    d
}

#[test]
fn types_saves_and_reads_back() {
    let dir = place("save");
    unsafe { std::env::set_var("XDG_DATA_HOME", &dir) };
    let f = dir.join("letter.docx").to_string_lossy().into_owned();
    let mut c = Client::new::<Word>();
    c.ask("new", json!({ "template": "report" })).unwrap();
    assert!(c.state["outline"].as_array().unwrap().len() > 3);
    c.ask("new", json!({})).unwrap();
    c.ask("type", json!({ "text": "The halo model" })).unwrap();
    c.run("styles.apply", json!({ "style": "Heading1" })).unwrap();
    c.ask("key", json!({ "key": "Return" })).unwrap();
    c.ask("type", json!({ "text": "Bias and mass." })).unwrap();
    assert_eq!(c.state["outline"][0]["text"], "The halo model");
    assert_eq!(c.state["doc"]["dirty"], true);
    // a copy for after a crash is there at once, and goes when the document is saved
    let kept = || std::fs::read_dir(dir.join("shade-office/write")).map(|d| d.count()).unwrap_or(0);
    c.ask("find", json!({ "text": "" })).unwrap();
    assert_eq!(kept(), 2);
    assert!(c.ask("save", json!({})).is_err(), "no file yet");
    c.ask("save", json!({ "path": f })).unwrap();
    assert_eq!(c.state["doc"]["dirty"], false);
    assert_eq!(c.state["doc"]["title"], "letter");
    assert_eq!(kept(), 0);

    let mut d = Client::new::<Word>();
    d.ask("open", json!({ "path": f })).unwrap();
    assert_eq!(d.state["outline"][0]["text"], "The halo model");
    assert_eq!(d.state["words"], 6);
    d.ask("type", json!({ "text": "More " })).unwrap();
    d.ask("save", json!({})).unwrap();
    // the first window's file has changed under it
    c.ask("type", json!({ "text": "x" })).unwrap();
    assert_eq!(c.ask("save", json!({})).unwrap_err(), "changed-on-disk");
    c.ask("save", json!({ "force": true })).unwrap();
    std::fs::remove_dir_all(dir).unwrap();
}
